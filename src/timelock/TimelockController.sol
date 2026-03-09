// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ITimelockController} from "../interfaces/ITimelockController.sol";
import {AccessControl} from "../access/AccessControl.sol";

/**
 * Security:
 *  - Mandatory delay before execution (default 1 hour)
 *  - Only authorized accounts can schedule operations
 *  - Only authorized accounts can execute operations
 *  - Operations can be cancelled before execution
 */
contract TimelockController is ITimelockController {
    AccessControl public accessControl;
    address public immutable VAULT;
    uint256 public constant TIMELOCK_DURATION = 1 hours;
    bytes32 private constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    mapping(bytes32 => TimelockOperation) public operations;
    mapping(bytes32 => bool) public executedOperations;

    error Unauthorized();

    constructor(address _accessControl, address _vault) {
        require(_accessControl != address(0), "Invalid access control");
        require(_vault != address(0), "Invalid vault");
        accessControl = AccessControl(_accessControl);
        VAULT = _vault;
    }

    modifier onlyAdminOrVault() {
        _checkAuthorizedCaller();
        _;
    }

    function _checkAuthorizedCaller() internal view {
        if (msg.sender != VAULT && !accessControl.hasRole(ADMIN_ROLE, msg.sender)) {
            revert Unauthorized();
        }
    }

    modifier operationExists(bytes32 operationId) {
        require(operations[operationId].scheduledTime > 0, "Operation does not exist");
        _;
    }

    /**
     * @dev Schedule an operation with timelock
     * Returns the operation ID
     */
    function schedule(address target, uint256 value, bytes calldata data)
        external
        override
        onlyAdminOrVault
        returns (bytes32)
    {
        require(target != address(0), "Invalid target");

        //bytes32 id = keccak256(abi.encode(target, value, data, block.timestamp));
        bytes32 id = keccak256(abi.encodePacked(target, value, data, block.timestamp));

        operations[id] = TimelockOperation({
            target: target,
            value: value,
            data: data,
            executed: false,
            scheduledTime: block.timestamp + TIMELOCK_DURATION
        });

        emit OperationScheduled(id, target, value, data, operations[id].scheduledTime);
        return id;
    }

    /**
     * @dev Execute a scheduled operation (must wait for timelock)
     */
    function execute(bytes32 operationId)
        external
        override
        onlyAdminOrVault
        operationExists(operationId)
    {
        TimelockOperation storage op = operations[operationId];

        require(!op.executed, "Already executed");
        require(block.timestamp >= op.scheduledTime, "Timelock not met");

        op.executed = true;
        executedOperations[operationId] = true;

        (bool success,) = op.target.call{value: op.value}(op.data);
        require(success, "Execution failed");

        emit OperationExecuted(operationId);
    }

    /**
     * @dev Cancel a scheduled operation (only before execution)
     */
    function cancel(bytes32 operationId)
        external
        override
        onlyAdminOrVault
        operationExists(operationId)
    {
        TimelockOperation storage op = operations[operationId];
        require(!op.executed, "Cannot cancel executed operation");

        delete operations[operationId];
        emit OperationCancelled(operationId);
    }

    /**
     * @dev Check if operation is ready for execution
     */
    function isOperationReady(bytes32 operationId) external view override returns (bool) {
        if (operations[operationId].scheduledTime == 0) return false;
        return block.timestamp >= operations[operationId].scheduledTime;
    }

    /**
     * @dev Check if operation has been executed
     */
    function isOperationDone(bytes32 operationId) external view override returns (bool) {
        return executedOperations[operationId];
    }

    /**
     * @dev Get operation details
     */
    function getOperation(bytes32 operationId)
        external
        view
        returns (TimelockOperation memory)
    {
        return operations[operationId];
    }
}
