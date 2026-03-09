// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MerkleProofLib} from "./access/MerkleProofLib.sol";
import {IEvictionVault} from "./interfaces/IEvictionVault.sol";
import {AccessControl} from "./access/AccessControl.sol";
import {TimelockController} from "./timelock/TimelockController.sol";

contract EvictionVault is IEvictionVault {
    AccessControl public accessControl;
    TimelockController public timelockController;

    // Multisig transaction structure
    struct MultiSigTransaction {
        address to;
        uint256 value;
        bytes data;
        bool executed;
        uint256 confirmations;
        uint256 submissionTime;
        uint256 executionTime;
        bytes32 timelockOperationId;
    }

    // Owner list for multisig
    address[] public owners;
    mapping(address => bool) public isOwner;
    uint256 public ownerCount;

    // Multisig settings
    uint256 public threshold;
    mapping(uint256 => mapping(address => bool)) public confirmed;
    mapping(uint256 => MultiSigTransaction) public transactions;
    uint256 public txCount;

    // User balances
    mapping(address => uint256) public balances;
    uint256 public totalVaultValue;

    // Merkle root for claims
    bytes32 public merkleRoot;
    mapping(address => bool) public claimed;

    // Pause mechanism
    bool public paused;

    constructor(
        address initialOwner,
        address[] memory _owners,
        uint256 _threshold
    ) payable {
        require(initialOwner != address(0), "Invalid owner");
        require(_owners.length > 0, "No owners");
        require(_threshold > 0 && _threshold <= _owners.length, "Invalid threshold");

        // Initialize access control
        accessControl = new AccessControl(initialOwner);
        timelockController = new TimelockController(address(accessControl), address(this));

        // Initialize multisig
        ownerCount = _owners.length;
        threshold = _threshold;

        for (uint256 i = 0; i < _owners.length; i++) {
            address owner = _owners[i];
            require(owner != address(0), "Invalid owner");
            require(!isOwner[owner], "Duplicate owner");
            isOwner[owner] = true;
            owners.push(owner);
        }

        totalVaultValue = msg.value;
    }

    // Modifiers for access control
    modifier onlyOwner() {
        require(
            accessControl.hasRole(keccak256("OWNER_ROLE"), msg.sender),
            "Only owner"
        );
        _;
    }

    modifier whenNotPaused() {
        require(!paused, "Vault is paused");
        _;
    }

    modifier onlyMultisigOwner() {
        require(isOwner[msg.sender], "Not a multisig owner");
        _;
    }

    modifier onlyTimelockController() {
        require(msg.sender == address(timelockController), "Only timelock controller");
        _;
    }

    // Deposit functions
    receive() external payable {
        balances[msg.sender] += msg.value;
        totalVaultValue += msg.value;
        emit Deposit(msg.sender, msg.value);
    }

    function deposit() external payable override {
        balances[msg.sender] += msg.value;
        totalVaultValue += msg.value;
        emit Deposit(msg.sender, msg.value);
    }

    
    function withdraw(uint256 amount) external override whenNotPaused {
        require(balances[msg.sender] >= amount, "Insufficient balance");

        balances[msg.sender] -= amount;
        totalVaultValue -= amount;

        // Low-level call for better compatibility
        (bool success,) = payable(msg.sender).call{value: amount}("");
        require(success, "Withdrawal failed");

        emit Withdrawal(msg.sender, amount);
    }

    // Claim functions
    function setMerkleRoot(bytes32 root) external override onlyOwner {
        merkleRoot = root;
        emit MerkleRootSet(root, msg.sender);
    }

    function claim(bytes32[] calldata proof, uint256 amount)
        external  override whenNotPaused 
    {
        require(!claimed[msg.sender], "Already claimed");
        require(merkleRoot != bytes32(0), "Merkle root not set");

        bytes32 leaf = keccak256(abi.encodePacked(msg.sender, amount));
        bytes32 computed = MerkleProofLib.processProof(proof, leaf);

        require(computed == merkleRoot, "Invalid proof");

        claimed[msg.sender] = true;
        totalVaultValue -= amount;

        // Low-level call for better compatibility
        (bool success,) = payable(msg.sender).call{value: amount}("");
        require(success, "Claim transfer failed");

        emit Claim(msg.sender, amount);
    }

    // Multisig Operations 
    function _scheduleMultisigOperation(uint256 txId, MultiSigTransaction storage txn) internal 
    {
        require(txn.timelockOperationId == bytes32(0), "Timelock already scheduled");

        bytes memory timelockData =
            abi.encodeWithSelector(this.executeScheduledTransaction.selector, txId);
        bytes32 operationId = timelockController.schedule(address(this), 0, timelockData);
        txn.timelockOperationId = operationId;
        txn.executionTime = block.timestamp + timelockController.TIMELOCK_DURATION();
    }


    function submitTransaction(address to, uint256 value, bytes calldata data)
        external  override onlyMultisigOwner whenNotPaused 
    {
        require(to != address(0), "Invalid target");

        uint256 txId = txCount++;
        transactions[txId] = MultiSigTransaction({
            to: to,
            value: value,
            data: data,
            executed: false,
            confirmations: 1,
            submissionTime: block.timestamp,
            executionTime: 0,
            timelockOperationId: bytes32(0)
        });

        MultiSigTransaction storage txn = transactions[txId];
        confirmed[txId][msg.sender] = true;

        // Supports threshold == 1 while preserving timelock guarantees.
        if (txn.confirmations >= threshold) {
            _scheduleMultisigOperation(txId, txn);
        }

        emit MultisigTransactionSubmitted(txId, msg.sender);
    }

    function confirmTransaction(uint256 txId)
        external  override onlyMultisigOwner whenNotPaused 
    {
        MultiSigTransaction storage txn = transactions[txId];

        require(txn.to != address(0), "Transaction does not exist");
        require(!txn.executed, "Transaction already executed");
        require(!confirmed[txId][msg.sender], "Already confirmed");

        confirmed[txId][msg.sender] = true;
        txn.confirmations++;

        // When threshold is reached, schedule timelock
        if (txn.confirmations == threshold) {
            _scheduleMultisigOperation(txId, txn);
        }

        emit MultisigTransactionConfirmed(txId, msg.sender);
    }

    /**
     * @dev Execute a confirmed multisig transaction (after timelock)
     */
    function executeTransaction(uint256 txId) external override {
        MultiSigTransaction storage txn = transactions[txId];

        require(txn.to != address(0), "Transaction does not exist");
        require(txn.confirmations >= threshold, "Not enough confirmations");
        require(!txn.executed, "Already executed");
        require(txn.timelockOperationId != bytes32(0), "Timelock not scheduled");
        require(block.timestamp >= txn.executionTime, "Timelock not met");

        timelockController.execute(txn.timelockOperationId);

        emit MultisigTransactionExecuted(txId);
    }

    /**
     * @dev Executes a scheduled multisig transaction. Can only be called by timelock.
     */
    function executeScheduledTransaction(uint256 txId) external onlyTimelockController {
        MultiSigTransaction storage txn = transactions[txId];

        require(txn.to != address(0), "Transaction does not exist");
        require(txn.confirmations >= threshold, "Not enough confirmations");
        require(!txn.executed, "Already executed");

        // Update state before external call to reduce reentrancy surface.
        txn.executed = true;

        (bool success,) = txn.to.call{value: txn.value}(txn.data);
        require(success, "Execution failed");
    }


    // ==================== Pause Control ====================

    /**
     * @dev Pause vault (only owner) - prevents deposits/withdrawals/claims
     */
    function pause() external override onlyOwner {
        paused = true;
        emit PauseToggled(true, msg.sender);
    }

    /**
     * @dev Unpause vault (only owner)
     */
    function unpause() external override onlyOwner {
        paused = false;
        emit PauseToggled(false, msg.sender);
    }

    // ==================== View Functions ====================

    /**
     * @dev Get user balance
     */
    function getBalance(address user) external view override returns (uint256) {
        return balances[user];
    }

    /**
     * @dev Check if vault is paused
     */
    function isPaused() external view override returns (bool) {
        return paused;
    }

    /**
     * @dev Get transaction details
     */
    function getTransaction(uint256 txId)
        external
        view
        returns (MultiSigTransaction memory)
    {
        return transactions[txId];
    }

    /**
     * @dev Get all multisig owners
     */
    function getOwners() external view returns (address[] memory) {
        return owners;
    }

    /**
     * @dev Get owner count
     */
    function getOwnerCount() external view returns (uint256) {
        return ownerCount;
    }

    /**
     * @dev Check if address is multisig owner
     */
    function isMultisigOwner(address account) external view returns (bool) {
        return isOwner[account];
    }
}
