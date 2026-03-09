// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/EvictionVault.sol";
import "../src/access/AccessControl.sol";
import "../src/timelock/TimelockController.sol";

contract PaymentReceiver {
    uint256 public totalReceived;

    receive() external payable {
        totalReceived += msg.value;
    }
}

contract EvictionVaultTest is Test {
    EvictionVault public vault;
    AccessControl public accessControl;
    TimelockController public timelockController;
    PaymentReceiver public receiver;

    address public owner = makeAddr("owner");
    address public taiwo = makeAddr("taiwo");
    address public bob = makeAddr("bob");
    address public charlie = makeAddr("charlie");

    uint256 constant INITIAL_BALANCE = 10 ether;

    function setUp() public {
        vm.deal(owner, 100 ether);
        vm.deal(taiwo, 50 ether);
        vm.deal(bob, 50 ether);
        vm.deal(charlie, 50 ether);

        // Create vault with 3 owners and threshold of 2
        address[] memory owners = new address[](3);
        owners[0] = owner;
        owners[1] = taiwo;
        owners[2] = bob;

        vm.prank(owner);
        vault = new EvictionVault{value: INITIAL_BALANCE}(owner, owners, 2);
        accessControl = vault.accessControl();
        timelockController = vault.timelockController();
        receiver = new PaymentReceiver();
    }

    

    

    // Merkle claim tests 
    function test_MerkleClaim() public {
        // Create merkle tree for claim
        bytes32[] memory data = new bytes32[](2);
        data[0] = keccak256(abi.encodePacked(taiwo, uint256(2 ether)));
        data[1] = keccak256(abi.encodePacked(bob, uint256(3 ether)));

        // Simple merkle root (in real scenario, use Merkle tree library)
        bytes32 merkleRoot = keccak256(abi.encodePacked(data[0], data[1]));

        // Set merkle root as owner
        vm.prank(owner);
        vault.setMerkleRoot(merkleRoot);

        assertEq(vault.merkleRoot(), merkleRoot);
    }

    // pause/unpause tests
    function test_PauseUnpauseByOwner() public {
        assertFalse(vault.isPaused());

        // Only owner can pause
        vm.prank(owner);
        vault.pause();
        assertTrue(vault.isPaused());

        // Only owner can unpause
        vm.prank(owner);
        vault.unpause();
        assertFalse(vault.isPaused());
    }

    // Access Control - Only Owner Can Pause 

    function test_OnlyOwnerCanPause() public {
        // Non-owner cannot pause
        vm.prank(taiwo);
        vm.expectRevert("Only owner");
        vault.pause();

        // Owner can pause
        vm.prank(owner);
        vault.pause();
        assertTrue(vault.isPaused());
    }

    // ==================== Test 7: Multisig Transaction Submission ====================

    function test_MultisigTransactionSubmission() public {
        address target = address(0x1234);
        uint256 value = 1 ether;
        bytes memory data = "";

        // Owner (multisig owner) submits transaction
        vm.prank(owner);
        vault.submitTransaction(target, value, data);

        // Verify transaction created
        EvictionVault.MultiSigTransaction memory txn = vault.getTransaction(0);
        assertEq(txn.to, target);
        assertEq(txn.value, value);
        assertEq(txn.confirmations, 1);
        assertFalse(txn.executed);
    }

    

    // ==================== Test 9: Pause Prevents Withdrawals ====================

    function test_PausePreventsWithdrawals() public {
        // Deposit first
        vm.prank(taiwo);
        vault.deposit{value: 5 ether}();

        // Pause vault
        vm.prank(owner);
        vault.pause();

        // Withdrawal should fail
        vm.prank(taiwo);
        vm.expectRevert("Vault is paused");
        vault.withdraw(1 ether);
    }

    //  Test 10: Owner Only Can Set Merkle Root ====================

    function test_OnlyOwnerCanSetMerkleRoot() public {
        bytes32 newRoot = keccak256("newRoot");

        // Non-owner cannot set merkle root
        vm.prank(taiwo);
        vm.expectRevert("Only owner");
        vault.setMerkleRoot(newRoot);

        // Owner can set merkle root
        vm.prank(owner);
        vault.setMerkleRoot(newRoot);
        assertEq(vault.merkleRoot(), newRoot);
    }

    // ==================== Test 11: Timelock Enforced Execution ====================

    function test_MultisigExecutionViaTimelockController() public {
        uint256 value = 1 ether;

        vm.prank(owner);
        vault.submitTransaction(address(receiver), value, "");

        vm.prank(taiwo);
        vault.confirmTransaction(0);

        vm.expectRevert("Timelock not met");
        vault.executeTransaction(0);

        vm.warp(block.timestamp + 1 hours);

        vm.prank(charlie);
        vault.executeTransaction(0);

        EvictionVault.MultiSigTransaction memory txn = vault.getTransaction(0);
        assertTrue(txn.executed);
        assertEq(receiver.totalReceived(), value);
        assertTrue(timelockController.isOperationDone(txn.timelockOperationId));
    }

    // ==================== Test 12: Threshold One Still Uses Timelock ====================

    function test_ThresholdOneStillRequiresTimelock() public {
        address[] memory singleOwner = new address[](1);
        singleOwner[0] = owner;

        vm.prank(owner);
        EvictionVault singleSigVault =
            new EvictionVault{value: INITIAL_BALANCE}(owner, singleOwner, 1);

        vm.prank(owner);
        singleSigVault.submitTransaction(address(receiver), 1 ether, "");

        EvictionVault.MultiSigTransaction memory txn = singleSigVault.getTransaction(0);
        assertEq(txn.confirmations, 1);
        assertNotEq(txn.timelockOperationId, bytes32(0));
        assertGt(txn.executionTime, block.timestamp);

        vm.expectRevert("Timelock not met");
        singleSigVault.executeTransaction(0);

        vm.warp(block.timestamp + 1 hours);
        singleSigVault.executeTransaction(0);

        txn = singleSigVault.getTransaction(0);
        assertTrue(txn.executed);
        assertEq(receiver.totalReceived(), 1 ether);
    }
}
