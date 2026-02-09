// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title SocialRecovery — Smart wallet with guardian-based recovery
contract SocialRecovery {
    address public owner;
    uint256 public threshold;
    uint256 public recoveryDelay;

    mapping(address => bool) public isGuardian;
    address[] public guardians;

    struct Recovery {
        address newOwner;
        uint256 approvals;
        uint256 initiatedAt;
        bool executed;
        mapping(address => bool) approved;
    }

    uint256 public recoveryNonce;
    mapping(uint256 => Recovery) internal recoveries;

    event GuardianAdded(address indexed guardian);
    event GuardianRemoved(address indexed guardian);
    event RecoveryInitiated(uint256 indexed nonce, address indexed newOwner, address indexed by);
    event RecoveryApproved(uint256 indexed nonce, address indexed guardian);
    event RecoveryExecuted(uint256 indexed nonce, address indexed newOwner);
    event RecoveryCancelled(uint256 indexed nonce);
    event Executed(address indexed target, uint256 value, bytes data);

    modifier onlyOwner() { require(msg.sender == owner, "not owner"); _; }
    modifier onlyGuardian() { require(isGuardian[msg.sender], "not guardian"); _; }

    constructor(address[] memory _guardians, uint256 _threshold, uint256 _delay) {
        require(_guardians.length >= _threshold, "threshold > guardians");
        require(_threshold > 0, "zero threshold");
        require(_delay >= 1 hours, "delay too short");
        owner = msg.sender;
        threshold = _threshold;
        recoveryDelay = _delay;
        for (uint256 i; i < _guardians.length; i++) {
            require(_guardians[i] != address(0), "zero guardian");
            require(!isGuardian[_guardians[i]], "duplicate guardian");
            isGuardian[_guardians[i]] = true;
            guardians.push(_guardians[i]);
            emit GuardianAdded(_guardians[i]);
        }
    }

    receive() external payable {}

    function execute(address _target, uint256 _value, bytes calldata _data) external onlyOwner returns (bytes memory) {
        require(_target != address(0), "zero target");
        (bool ok, bytes memory ret) = _target.call{value: _value}(_data);
        require(ok, "call failed");
        emit Executed(_target, _value, _data);
        return ret;
    }

    function initiateRecovery(address _newOwner) external onlyGuardian returns (uint256 nonce) {
        require(_newOwner != address(0), "zero owner");
        require(_newOwner != owner, "same owner");
        nonce = recoveryNonce++;
        Recovery storage r = recoveries[nonce];
        r.newOwner = _newOwner;
        r.initiatedAt = block.timestamp;
        r.approved[msg.sender] = true;
        r.approvals = 1;
        emit RecoveryInitiated(nonce, _newOwner, msg.sender);
        emit RecoveryApproved(nonce, msg.sender);
    }

    function approveRecovery(uint256 _nonce) external onlyGuardian {
        Recovery storage r = recoveries[_nonce];
        require(r.newOwner != address(0), "no recovery");
        require(!r.executed, "already executed");
        require(!r.approved[msg.sender], "already approved");
        r.approved[msg.sender] = true;
        r.approvals++;
        emit RecoveryApproved(_nonce, msg.sender);
    }

    function executeRecovery(uint256 _nonce) external {
        Recovery storage r = recoveries[_nonce];
        require(r.newOwner != address(0), "no recovery");
        require(!r.executed, "already executed");
        require(r.approvals >= threshold, "not enough approvals");
        require(block.timestamp >= r.initiatedAt + recoveryDelay, "delay not passed");
        r.executed = true;
        owner = r.newOwner;
        emit RecoveryExecuted(_nonce, r.newOwner);
    }

    function cancelRecovery(uint256 _nonce) external onlyOwner {
        Recovery storage r = recoveries[_nonce];
        require(r.newOwner != address(0), "no recovery");
        require(!r.executed, "already executed");
        r.executed = true; // mark as done to prevent further action
        emit RecoveryCancelled(_nonce);
    }

    function addGuardian(address _guardian) external onlyOwner {
        require(_guardian != address(0), "zero guardian");
        require(!isGuardian[_guardian], "already guardian");
        isGuardian[_guardian] = true;
        guardians.push(_guardian);
        emit GuardianAdded(_guardian);
    }

    function removeGuardian(address _guardian) external onlyOwner {
        require(isGuardian[_guardian], "not guardian");
        require(guardians.length - 1 >= threshold, "below threshold");
        isGuardian[_guardian] = false;
        for (uint256 i; i < guardians.length; i++) {
            if (guardians[i] == _guardian) {
                guardians[i] = guardians[guardians.length - 1];
                guardians.pop();
                break;
            }
        }
        emit GuardianRemoved(_guardian);
    }

    function guardianCount() external view returns (uint256) { return guardians.length; }

    function getRecovery(uint256 _nonce) external view returns (address newOwner, uint256 approvals, uint256 initiatedAt, bool executed) {
        Recovery storage r = recoveries[_nonce];
        return (r.newOwner, r.approvals, r.initiatedAt, r.executed);
    }
}
