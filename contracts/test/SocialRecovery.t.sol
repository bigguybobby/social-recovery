// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/SocialRecovery.sol";

contract Target {
    uint256 public value;
    function set(uint256 v) external { value = v; }
}

contract SocialRecoveryTest is Test {
    SocialRecovery sr;
    Target target;
    address g1 = makeAddr("g1");
    address g2 = makeAddr("g2");
    address g3 = makeAddr("g3");
    address newOwner = makeAddr("newOwner");
    address admin;

    function setUp() public {
        vm.warp(10000);
        admin = address(this);
        address[] memory gs = new address[](3);
        gs[0] = g1; gs[1] = g2; gs[2] = g3;
        sr = new SocialRecovery(gs, 2, 1 days);
        vm.deal(address(sr), 10 ether);
        target = new Target();
    }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view {
        assertEq(sr.owner(), admin);
        assertEq(sr.threshold(), 2);
        assertEq(sr.guardianCount(), 3);
        assertTrue(sr.isGuardian(g1));
    }
    function test_constructor_thresholdGtGuardians() public {
        address[] memory gs = new address[](1); gs[0] = g1;
        vm.expectRevert("threshold > guardians"); new SocialRecovery(gs, 2, 1 days);
    }
    function test_constructor_zeroThreshold() public {
        address[] memory gs = new address[](1); gs[0] = g1;
        vm.expectRevert("zero threshold"); new SocialRecovery(gs, 0, 1 days);
    }
    function test_constructor_shortDelay() public {
        address[] memory gs = new address[](1); gs[0] = g1;
        vm.expectRevert("delay too short"); new SocialRecovery(gs, 1, 30 minutes);
    }

    // ─── Execute ─────────────────────────────────────────────────────
    function test_execute() public {
        sr.execute(address(target), 0, abi.encodeCall(Target.set, (42)));
        assertEq(target.value(), 42);
    }
    function test_execute_notOwner() public { vm.prank(g1); vm.expectRevert("not owner"); sr.execute(address(target), 0, ""); }
    function test_execute_zeroTarget() public { vm.expectRevert("zero target"); sr.execute(address(0), 0, ""); }

    // ─── Initiate Recovery ───────────────────────────────────────────
    function test_initiateRecovery() public {
        vm.prank(g1);
        uint256 nonce = sr.initiateRecovery(newOwner);
        (address no, uint256 approvals,,) = sr.getRecovery(nonce);
        assertEq(no, newOwner);
        assertEq(approvals, 1);
    }
    function test_initiate_notGuardian() public { vm.expectRevert("not guardian"); sr.initiateRecovery(newOwner); }
    function test_initiate_zeroOwner() public { vm.prank(g1); vm.expectRevert("zero owner"); sr.initiateRecovery(address(0)); }
    function test_initiate_sameOwner() public { vm.prank(g1); vm.expectRevert("same owner"); sr.initiateRecovery(admin); }

    // ─── Approve Recovery ────────────────────────────────────────────
    function test_approveRecovery() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        vm.prank(g2); sr.approveRecovery(n);
        (, uint256 approvals,,) = sr.getRecovery(n);
        assertEq(approvals, 2);
    }
    function test_approve_alreadyApproved() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        vm.prank(g1); vm.expectRevert("already approved"); sr.approveRecovery(n);
    }
    function test_approve_noRecovery() public {
        vm.prank(g1); vm.expectRevert("no recovery"); sr.approveRecovery(99);
    }

    // ─── Execute Recovery ────────────────────────────────────────────
    function test_executeRecovery() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        vm.prank(g2); sr.approveRecovery(n);
        vm.warp(block.timestamp + 1 days);
        sr.executeRecovery(n);
        assertEq(sr.owner(), newOwner);
    }
    function test_execute_notEnoughApprovals() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        vm.warp(block.timestamp + 1 days);
        vm.expectRevert("not enough approvals"); sr.executeRecovery(n);
    }
    function test_execute_delayNotPassed() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        vm.prank(g2); sr.approveRecovery(n);
        vm.expectRevert("delay not passed"); sr.executeRecovery(n);
    }

    // ─── Cancel ──────────────────────────────────────────────────────
    function test_cancelRecovery() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        sr.cancelRecovery(n);
        (,,, bool executed) = sr.getRecovery(n);
        assertTrue(executed);
    }
    function test_cancel_notOwner() public {
        vm.prank(g1); uint256 n = sr.initiateRecovery(newOwner);
        vm.prank(g1); vm.expectRevert("not owner"); sr.cancelRecovery(n);
    }

    // ─── Guardian Management ─────────────────────────────────────────
    function test_addGuardian() public {
        address g4 = makeAddr("g4");
        sr.addGuardian(g4);
        assertTrue(sr.isGuardian(g4));
        assertEq(sr.guardianCount(), 4);
    }
    function test_add_alreadyGuardian() public { vm.expectRevert("already guardian"); sr.addGuardian(g1); }

    function test_removeGuardian() public {
        sr.removeGuardian(g3);
        assertFalse(sr.isGuardian(g3));
        assertEq(sr.guardianCount(), 2);
    }
    function test_remove_belowThreshold() public {
        sr.removeGuardian(g3);
        vm.expectRevert("below threshold"); sr.removeGuardian(g2);
    }
    function test_remove_notGuardian() public { vm.expectRevert("not guardian"); sr.removeGuardian(makeAddr("x")); }

    receive() external payable {}
}
