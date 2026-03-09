// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title ITimelockController
 * @dev Interface for timelock-protected operations
 */
interface ITimelockController {
    struct TimelockOperation {
        address target;
        uint256 value;
        bytes data;
        bool executed;
        uint256 scheduledTime;
    }

    event OperationScheduled(
        bytes32 indexed id,
        address indexed target,
        uint256 value,
        bytes data,
        uint256 scheduledFor
    );
    event OperationExecuted(bytes32 indexed id);
    event OperationCancelled(bytes32 indexed id);

    function schedule(address target, uint256 value, bytes calldata data) external returns (bytes32);
    function execute(bytes32 operationId) external;
    function cancel(bytes32 operationId) external;
    function isOperationReady(bytes32 operationId) external view returns (bool);
    function isOperationDone(bytes32 operationId) external view returns (bool);
}
