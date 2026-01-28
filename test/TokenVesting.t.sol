// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {TokenVesting} from "../src/TokenVesting.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TokenVestingTest is Test {
    TokenVesting public vesting;
    MockERC20 public token;

    address public owner = makeAddr("owner");
    address public beneficiary = makeAddr("beneficiary");
    address public attacker = makeAddr("attacker");

    uint256 public constant TOTAL_ALLOCATION = 1_000_000e18;
    uint64 public constant START = 1000;
    uint64 public constant CLIFF_DURATION = 365 days; // 1 year cliff
    uint64 public constant DURATION = 4 * 365 days;   // 4 year vesting

    function setUp() public {
        token = new MockERC20("Test Token", "TEST", 18);
        
        vm.prank(owner);
        vesting = new TokenVesting(
            beneficiary,
            START,
            CLIFF_DURATION,
            DURATION,
            true // revocable
        );

        token.mint(address(vesting), TOTAL_ALLOCATION);
    }

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR TESTS
    //////////////////////////////////////////////////////////////*/

    function test_constructor_setsImmutables() public view {
        assertEq(vesting.beneficiary(), beneficiary);
        assertEq(vesting.owner(), owner);
        assertEq(vesting.start(), START);
        assertEq(vesting.cliffDuration(), CLIFF_DURATION);
        assertEq(vesting.duration(), DURATION);
        assertTrue(vesting.revocable());
    }

    function test_constructor_revertsOnZeroBeneficiary() public {
        vm.expectRevert(TokenVesting.InvalidSchedule.selector);
        new TokenVesting(address(0), START, CLIFF_DURATION, DURATION, true);
    }

    function test_constructor_revertsOnZeroDuration() public {
        vm.expectRevert(TokenVesting.InvalidSchedule.selector);
        new TokenVesting(beneficiary, START, 0, 0, true);
    }

    function test_constructor_revertsOnCliffExceedsDuration() public {
        vm.expectRevert(TokenVesting.InvalidSchedule.selector);
        new TokenVesting(beneficiary, START, 5 * 365 days, 4 * 365 days, true);
    }

    function test_constructor_allowsZeroCliff() public {
        TokenVesting v = new TokenVesting(beneficiary, START, 0, DURATION, true);
        assertEq(v.cliffDuration(), 0);
    }

    /*//////////////////////////////////////////////////////////////
                              CLIFF TESTS
    //////////////////////////////////////////////////////////////*/

    function test_releasable_returnsZeroBeforeCliff() public {
        vm.warp(START + CLIFF_DURATION - 1);
        assertEq(vesting.releasable(address(token)), 0);
    }

    function test_releasable_returnsNonZeroAtCliff() public {
        vm.warp(START + CLIFF_DURATION);
        uint256 expected = (TOTAL_ALLOCATION * CLIFF_DURATION) / DURATION;
        assertEq(vesting.releasable(address(token)), expected);
    }

    function test_release_revertsBeforeCliff() public {
        vm.warp(START + CLIFF_DURATION - 1);
        vm.expectRevert(TokenVesting.NothingToRelease.selector);
        vesting.release(address(token));
    }

    /*//////////////////////////////////////////////////////////////
                          LINEAR VESTING TESTS
    //////////////////////////////////////////////////////////////*/

    function test_vestedAmount_linearAfterCliff() public {
        // At 50% of duration
        uint64 halfwayTimestamp = START + uint64(DURATION / 2);
        vm.warp(halfwayTimestamp);
        
        uint256 vested = vesting.vestedAmount(address(token), halfwayTimestamp);
        assertEq(vested, TOTAL_ALLOCATION / 2);
    }

    function test_vestedAmount_fullAfterDuration() public {
        vm.warp(START + DURATION);
        uint256 vested = vesting.vestedAmount(address(token), uint64(block.timestamp));
        assertEq(vested, TOTAL_ALLOCATION);
    }

    function test_vestedAmount_fullAfterDurationPlus() public {
        vm.warp(START + DURATION + 365 days);
        uint256 vested = vesting.vestedAmount(address(token), uint64(block.timestamp));
        assertEq(vested, TOTAL_ALLOCATION);
    }

    /*//////////////////////////////////////////////////////////////
                             RELEASE TESTS
    //////////////////////////////////////////////////////////////*/

    function test_release_transfersTokensToBeneficiary() public {
        vm.warp(START + DURATION);
        
        uint256 balanceBefore = token.balanceOf(beneficiary);
        vesting.release(address(token));
        uint256 balanceAfter = token.balanceOf(beneficiary);

        assertEq(balanceAfter - balanceBefore, TOTAL_ALLOCATION);
    }

    function test_release_updatesReleasedMapping() public {
        vm.warp(START + DURATION);
        vesting.release(address(token));
        assertEq(vesting.released(address(token)), TOTAL_ALLOCATION);
    }

    function test_release_emitsEvent() public {
        vm.warp(START + DURATION);
        
        vm.expectEmit(true, false, false, true);
        emit TokenVesting.TokensReleased(address(token), TOTAL_ALLOCATION);
        
        vesting.release(address(token));
    }

    function test_release_canBeCalledMultipleTimes() public {
        // Release at cliff
        vm.warp(START + CLIFF_DURATION);
        uint256 firstRelease = vesting.releasable(address(token));
        vesting.release(address(token));

        // Release at end
        vm.warp(START + DURATION);
        uint256 secondRelease = vesting.releasable(address(token));
        vesting.release(address(token));

        assertEq(token.balanceOf(beneficiary), firstRelease + secondRelease);
        assertEq(token.balanceOf(beneficiary), TOTAL_ALLOCATION);
    }

    function test_release_anyoneCanCallIt() public {
        vm.warp(START + DURATION);
        
        vm.prank(attacker);
        vesting.release(address(token));

        // Tokens still go to beneficiary
        assertEq(token.balanceOf(beneficiary), TOTAL_ALLOCATION);
        assertEq(token.balanceOf(attacker), 0);
    }

    /*//////////////////////////////////////////////////////////////
                              REVOKE TESTS
    //////////////////////////////////////////////////////////////*/

    function test_revoke_onlyOwner() public {
        vm.prank(attacker);
        vm.expectRevert(TokenVesting.NotOwner.selector);
        vesting.revoke(address(token));
    }

    function test_revoke_returnsUnvestedToOwner() public {
        // Revoke at cliff (25% vested)
        vm.warp(START + CLIFF_DURATION);
        
        uint256 vested = vesting.vestedAmount(address(token), uint64(block.timestamp));
        uint256 expectedRefund = TOTAL_ALLOCATION - vested;

        vm.prank(owner);
        vesting.revoke(address(token));

        assertEq(token.balanceOf(owner), expectedRefund);
    }

    function test_revoke_emitsEvent() public {
        vm.warp(START + CLIFF_DURATION);
        
        uint256 vested = vesting.vestedAmount(address(token), uint64(block.timestamp));
        uint256 expectedRefund = TOTAL_ALLOCATION - vested;

        vm.expectEmit(true, false, false, true);
        emit TokenVesting.VestingRevoked(address(token), expectedRefund);

        vm.prank(owner);
        vesting.revoke(address(token));
    }

    function test_revoke_setsRevokedFlag() public {
        vm.warp(START + CLIFF_DURATION);
        
        vm.prank(owner);
        vesting.revoke(address(token));

        assertTrue(vesting.revoked(address(token)));
    }

    function test_revoke_cannotRevokeNonRevocable() public {
        vm.prank(owner);
        TokenVesting nonRevocable = new TokenVesting(
            beneficiary,
            START,
            CLIFF_DURATION,
            DURATION,
            false
        );

        vm.prank(owner);
        vm.expectRevert(TokenVesting.NotRevocable.selector);
        nonRevocable.revoke(address(token));
    }

    function test_revoke_cannotRevokeTwice() public {
        vm.warp(START + CLIFF_DURATION);
        
        vm.prank(owner);
        vesting.revoke(address(token));

        vm.prank(owner);
        vm.expectRevert(TokenVesting.AlreadyRevoked.selector);
        vesting.revoke(address(token));
    }

    function test_release_worksAfterRevoke() public {
        // Revoke at cliff
        vm.warp(START + CLIFF_DURATION);
        uint256 vestedAtRevoke = vesting.vestedAmount(address(token), uint64(block.timestamp));
        
        vm.prank(owner);
        vesting.revoke(address(token));

        // Beneficiary can still release vested amount
        vesting.release(address(token));
        assertEq(token.balanceOf(beneficiary), vestedAtRevoke);
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function test_cliffEnd() public view {
        assertEq(vesting.cliffEnd(), START + CLIFF_DURATION);
    }

    function test_end() public view {
        assertEq(vesting.end(), START + DURATION);
    }

    /*//////////////////////////////////////////////////////////////
                             FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_vestedAmountNeverExceedsTotal(uint64 timestamp) public view {
        uint256 vested = vesting.vestedAmount(address(token), timestamp);
        assertLe(vested, TOTAL_ALLOCATION);
    }

    function testFuzz_linearVesting(uint64 elapsed) public {
        elapsed = uint64(bound(elapsed, CLIFF_DURATION, DURATION));
        uint64 timestamp = START + elapsed;
        vm.warp(timestamp);

        uint256 expected = (TOTAL_ALLOCATION * elapsed) / DURATION;
        uint256 actual = vesting.vestedAmount(address(token), timestamp);
        
        assertEq(actual, expected);
    }

    function testFuzz_releaseNeverSendsMoreThanBalance(uint64 timestamp) public {
        timestamp = uint64(bound(timestamp, START, START + DURATION * 2));
        vm.warp(timestamp);

        uint256 balanceBefore = token.balanceOf(beneficiary);
        uint256 contractBalance = token.balanceOf(address(vesting));

        try vesting.release(address(token)) {
            uint256 received = token.balanceOf(beneficiary) - balanceBefore;
            assertLe(received, contractBalance);
        } catch {
            // NothingToRelease is fine
        }
    }
}
