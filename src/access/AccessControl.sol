// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IAccessControl} from "../interfaces/IAccessControl.sol";

contract AccessControl is IAccessControl {
    address private _owner;

    mapping(bytes32 => mapping(address => bool)) private _roles;
    mapping(bytes32 => address[]) private _roleMembers;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OWNER_ROLE = keccak256("OWNER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    constructor(address initialOwner) {
        require(initialOwner != address(0), "Invalid owner");
        _owner = initialOwner;
        _roles[OWNER_ROLE][initialOwner] = true;
        _roles[ADMIN_ROLE][initialOwner] = true;
        _roleMembers[OWNER_ROLE].push(initialOwner);
        _roleMembers[ADMIN_ROLE].push(initialOwner);
    }

    modifier onlyOwner() {
        require(msg.sender == _owner, "Only owner");
        _;
    }

    modifier onlyRole(bytes32 role) {
        require(_roles[role][msg.sender], "Access denied");
        _;
    }

    function hasRole(bytes32 role, address account) external view override returns (bool) {
        return _roles[role][account];
    }

    function grantRole(bytes32 role, address account) external override onlyOwner {
        require(account != address(0), "Invalid account");
        if (!_roles[role][account]) {
            _roles[role][account] = true;
            _roleMembers[role].push(account);
            emit RoleGranted(role, account, msg.sender);
        }
    }

    function revokeRole(bytes32 role, address account) external override onlyOwner {
        if (_roles[role][account]) {
            _roles[role][account] = false;
            emit RoleRevoked(role, account, msg.sender);
        }
    }

    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Invalid new owner");
        address previousOwner = _owner;
        _owner = newOwner;

        // Update role memberships
        _roles[OWNER_ROLE][previousOwner] = false;
        _roles[ADMIN_ROLE][previousOwner] = false;
        _roles[OWNER_ROLE][newOwner] = true;
        _roles[ADMIN_ROLE][newOwner] = true;

        emit OwnershipTransferred(previousOwner, newOwner);
    }

    function owner() external view override returns (address) {
        return _owner;
    }

    function getRoleMembers(bytes32 role) external view returns (address[] memory) {
        return _roleMembers[role];
    }
}
