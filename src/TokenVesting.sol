// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @notice Minimal ERC20 interface
interface IERC20 {
    function balanceOf(address) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
}

/// @title TokenVesting
/// @author Dragon Bot Z
/// @notice Linear token vesting with cliff for a single beneficiary
/// @dev Deploy one instance per beneficiary. Optionally revocable by owner.
contract TokenVesting {
    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event TokensReleased(address indexed token, uint256 amount);
    event VestingRevoked(address indexed token, uint256 refunded);

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error NotBeneficiary();
    error NotOwner();
    error NotRevocable();
    error AlreadyRevoked();
    error CliffNotReached();
    error NothingToRelease();
    error InvalidSchedule();
    error TransferFailed();

    /*//////////////////////////////////////////////////////////////
                                 STATE
    //////////////////////////////////////////////////////////////*/

    /// @notice Address that will receive vested tokens
    address public immutable beneficiary;

    /// @notice Address that can revoke vesting (if revocable)
    address public immutable owner;

    /// @notice Whether the vesting can be revoked
    bool public immutable revocable;

    /// @notice Start time of vesting schedule (unix timestamp)
    uint64 public immutable start;

    /// @notice Duration of cliff period in seconds
    uint64 public immutable cliffDuration;

    /// @notice Total duration of vesting in seconds (including cliff)
    uint64 public immutable duration;

    /// @notice Mapping of token => amount already released
    mapping(address => uint256) public released;

    /// @notice Mapping of token => whether vesting was revoked
    mapping(address => bool) public revoked;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Creates a vesting contract for a beneficiary
    /// @param _beneficiary Address that will receive tokens
    /// @param _start Unix timestamp when vesting starts
    /// @param _cliffDuration Seconds until cliff ends (can be 0)
    /// @param _duration Total vesting duration in seconds
    /// @param _revocable Whether owner can revoke unvested tokens
    constructor(
        address _beneficiary,
        uint64 _start,
        uint64 _cliffDuration,
        uint64 _duration,
        bool _revocable
    ) {
        if (_beneficiary == address(0)) revert InvalidSchedule();
        if (_duration == 0) revert InvalidSchedule();
        if (_cliffDuration > _duration) revert InvalidSchedule();

        beneficiary = _beneficiary;
        owner = msg.sender;
        start = _start;
        cliffDuration = _cliffDuration;
        duration = _duration;
        revocable = _revocable;
    }

    /*//////////////////////////////////////////////////////////////
                            RELEASE LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @notice Releases vested tokens to beneficiary
    /// @param token Address of ERC20 token to release
    function release(address token) external {
        uint256 amount = releasable(token);
        if (amount == 0) revert NothingToRelease();

        released[token] += amount;
        
        bool success = IERC20(token).transfer(beneficiary, amount);
        if (!success) revert TransferFailed();

        emit TokensReleased(token, amount);
    }

    /// @notice Revokes vesting for a token, returning unvested to owner
    /// @param token Address of ERC20 token to revoke
    function revoke(address token) external {
        if (msg.sender != owner) revert NotOwner();
        if (!revocable) revert NotRevocable();
        if (revoked[token]) revert AlreadyRevoked();

        uint256 vested = vestedAmount(token, uint64(block.timestamp));
        uint256 balance = IERC20(token).balanceOf(address(this));
        uint256 refund = balance - (vested - released[token]);

        revoked[token] = true;
        
        if (refund > 0) {
            bool success = IERC20(token).transfer(owner, refund);
            if (!success) revert TransferFailed();
        }

        emit VestingRevoked(token, refund);
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Returns the amount that can be released now
    /// @param token Address of ERC20 token
    function releasable(address token) public view returns (uint256) {
        return vestedAmount(token, uint64(block.timestamp)) - released[token];
    }

    /// @notice Returns total vested amount at a given timestamp
    /// @param token Address of ERC20 token
    /// @param timestamp Unix timestamp to check
    function vestedAmount(address token, uint64 timestamp) public view returns (uint256) {
        uint256 totalAllocation = IERC20(token).balanceOf(address(this)) + released[token];
        
        if (revoked[token]) {
            // If revoked, allocation is whatever was vested at revocation time
            // We use current balance + released as the final vested amount
            return IERC20(token).balanceOf(address(this)) + released[token];
        }

        return _vestingSchedule(totalAllocation, timestamp);
    }

    /// @notice Calculates vested amount based on linear schedule
    /// @param totalAllocation Total tokens allocated for vesting
    /// @param timestamp Unix timestamp to calculate for
    function _vestingSchedule(uint256 totalAllocation, uint64 timestamp) internal view returns (uint256) {
        if (timestamp < start + cliffDuration) {
            return 0;
        } else if (timestamp >= start + duration) {
            return totalAllocation;
        } else {
            return (totalAllocation * (timestamp - start)) / duration;
        }
    }

    /// @notice Returns the cliff end timestamp
    function cliffEnd() external view returns (uint64) {
        return start + cliffDuration;
    }

    /// @notice Returns the vesting end timestamp
    function end() external view returns (uint64) {
        return start + duration;
    }
}
