// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IEvictionVault
 * @dev Interface for the EvictionVault contract
 */
interface IEvictionVault {
    event Deposit(address indexed depositor, uint256 amount);
    event Withdrawal(address indexed withdrawer, uint256 amount);
    event MerkleRootSet(bytes32 indexed newRoot, address indexed by);
    event Claim(address indexed claimant, uint256 amount);
    event MultisigTransactionSubmitted(uint256 indexed txId, address indexed submitter);
    event MultisigTransactionConfirmed(uint256 indexed txId, address indexed confirmer);
    event MultisigTransactionExecuted(uint256 indexed txId);
    event PauseToggled(bool isPaused, address indexed by);

    function deposit() external payable;
    function withdraw(uint256 amount) external;
    function claim(bytes32[] calldata proof, uint256 amount) external;
    function setMerkleRoot(bytes32 root) external;
    function submitTransaction(address to, uint256 value, bytes calldata data) external;
    function confirmTransaction(uint256 txId) external;
    function executeTransaction(uint256 txId) external;
    function pause() external;
    function unpause() external;
    function getBalance(address user) external view returns (uint256);
    function isPaused() external view returns (bool);
}
