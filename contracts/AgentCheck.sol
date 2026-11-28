// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal interface for the SPACE ID Agent ID registry on BNB Chain
///         (0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F).
///         Verified against the registry's verified source (see NOTES.md):
///         - balanceOf(address) is the documented holder check. The registry
///           is soulbound and allows one Agent ID per address, so the balance
///           is always 0 or 1.
///         - handleOf(address) is a public mapping getter returning the
///           caller's handle without the ".ai" suffix ("" if none).
interface IAgentIdRegistry {
    function balanceOf(address owner) external view returns (uint256);
    function handleOf(address owner) external view returns (string memory);
}

/// @title AgentCheck
/// @notice A daily check-in board for Agent ID holders on BNB Chain.
///
///         Only addresses that hold an Agent ID (a non-transferable ERC-721
///         issued by the SPACE ID Agent ID registry) can check in, at most
///         once per UTC day. The contract tracks each holder's total
///         check-ins, current streak and best streak, and exposes a public
///         reputation score that any other contract can read and compose on.
///
///         The contract has no owner and no admin keys, is not upgradeable,
///         holds no funds (every function is non-payable), and issues no
///         token. The Agent ID registry address is fixed at deployment time
///         as an immutable.
///
///         Owner permissions disclosure (hackathon requirement): there are
///         none. No function can mint, pause, freeze, tax, upgrade, or move
///         anyone's assets; user state can only change through the user's own
///         checkIn() call.
contract AgentCheck {
    /// @notice The Agent ID registry consulted for the holder check.
    IAgentIdRegistry public immutable agentIdRegistry;

    struct Stats {
        uint256 totalCheckIns; // lifetime number of check-ins
        uint256 currentStreak; // stored streak as of lastCheckInDay
        uint256 bestStreak; // longest streak ever reached
        uint256 lastCheckInDay; // UTC day number (block.timestamp / 1 days) of the last check-in, 0 = never
    }

    mapping(address => Stats) private _stats;

    /// @notice The handle captured at an address's most recent check-in
    ///         ("" if name resolution was unavailable at that time). Stored
    ///         only for the caller's own address, written by their own
    ///         check-in; this contract deliberately offers no way to look up
    ///         other people's wallets by name.
    mapping(address => string) private _handleAtCheckIn;

    /// @notice Emitted on every successful check-in.
    /// @param user The Agent ID holder who checked in.
    /// @param day UTC day number of the check-in (block.timestamp / 1 days).
    /// @param currentStreak The user's streak after this check-in.
    /// @param totalCheckIns The user's lifetime check-ins after this check-in.
    /// @param score The user's reputation score after this check-in (see scoreOf).
    event CheckedIn(
        address indexed user,
        uint256 day,
        uint256 currentStreak,
        uint256 totalCheckIns,
        uint256 score
    );

    error NotAgentIdHolder(address user);
    error AlreadyCheckedInToday(address user, uint256 day);

    /// @param registry Address of the SPACE ID Agent ID registry on BNB Chain
    ///        (0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F).
    constructor(address registry) {
        require(registry != address(0), "AgentCheck: zero registry");
        agentIdRegistry = IAgentIdRegistry(registry);
    }

    /// @notice Returns the current UTC day number used for all day logic.
    function currentDay() public view returns (uint256) {
        return block.timestamp / 1 days;
    }

    /// @notice True if `user` currently holds an Agent ID.
    function isAgentIdHolder(address user) public view returns (bool) {
        return agentIdRegistry.balanceOf(user) > 0;
    }

    /// @notice Check in for today. Caller must hold an Agent ID and must not
    ///         have checked in already today (UTC). Updates total check-ins,
    ///         streaks and the last check-in day, and best-effort records the
    ///         caller's own handle.
    function checkIn() external {
        if (!isAgentIdHolder(msg.sender)) {
            revert NotAgentIdHolder(msg.sender);
        }

        Stats storage s = _stats[msg.sender];
        uint256 today = currentDay();
        if (s.lastCheckInDay == today) {
            revert AlreadyCheckedInToday(msg.sender, today);
        }

        // Consecutive-day streak: continues only if the last check-in was
        // exactly yesterday; any gap (or the first ever check-in) restarts
        // the streak at 1.
        if (s.lastCheckInDay != 0 && s.lastCheckInDay == today - 1) {
            s.currentStreak += 1;
        } else {
            s.currentStreak = 1;
        }
        if (s.currentStreak > s.bestStreak) {
            s.bestStreak = s.currentStreak;
        }
        s.totalCheckIns += 1;
        s.lastCheckInDay = today;

        // Best-effort: remember the caller's own handle for display. The
        // check-in must succeed even if name resolution is unavailable, so
        // the call is wrapped in try/catch and any failure is ignored.
        try agentIdRegistry.handleOf(msg.sender) returns (string memory handle) {
            if (bytes(handle).length > 0) {
                _handleAtCheckIn[msg.sender] = handle;
            }
        } catch {
            // Name resolution unavailable: proceed without a stored handle.
        }

        emit CheckedIn(
            msg.sender,
            today,
            s.currentStreak,
            s.totalCheckIns,
            scoreOf(msg.sender)
        );
    }

    /// @notice The streak that is still alive for `user` right now: the stored
    ///         streak if the last check-in was today or yesterday, otherwise 0
    ///         (a missed day ends the streak even before the next check-in).
    function streakOf(address user) public view returns (uint256) {
        Stats storage s = _stats[user];
        uint256 today = currentDay();
        if (s.lastCheckInDay == today || (today > 0 && s.lastCheckInDay == today - 1)) {
            return s.currentStreak;
        }
        return 0;
    }

    /// @notice The longest streak `user` has ever reached.
    function bestStreakOf(address user) external view returns (uint256) {
        return _stats[user].bestStreak;
    }

    /// @notice Lifetime number of check-ins by `user`.
    function totalCheckInsOf(address user) external view returns (uint256) {
        return _stats[user].totalCheckIns;
    }

    /// @notice UTC day number of `user`'s last check-in (0 = never checked in).
    function lastCheckInDayOf(address user) external view returns (uint256) {
        return _stats[user].lastCheckInDay;
    }

    /// @notice Whether `user` has already checked in today (UTC).
    function hasCheckedInToday(address user) external view returns (bool) {
        return _stats[user].lastCheckInDay == currentDay();
    }

    /// @notice The handle recorded for `user` at their most recent check-in
    ///         ("" if none was recorded). Read-only convenience for the
    ///         user's own profile display; there is intentionally no reverse
    ///         (name -> address) lookup in this contract.
    function recordedHandleOf(address user) external view returns (string memory) {
        return _handleAtCheckIn[user];
    }

    /// @notice Public, composable reputation score for an Agent ID holder.
    ///
    ///         Formula (deterministic, computed from on-chain state only):
    ///
    ///             score = totalCheckIns * 10
    ///                   + streakOf(user) * 5     // live streak only (see streakOf)
    ///                   + bestStreak   * 2
    ///
    ///         - Every check-in day adds 10 points of permanent history.
    ///         - A live streak adds 5 points per day, rewarding showing up on
    ///           consecutive days; this part decays to 0 when a day is missed,
    ///           so the score reflects current engagement, not just history.
    ///         - The best-ever streak adds a 2-points-per-day consistency
    ///           bonus that never decays.
    ///
    ///         Any contract can call this (e.g. to gate features or weight
    ///         reputation) without permission.
    function scoreOf(address user) public view returns (uint256) {
        Stats storage s = _stats[user];
        return s.totalCheckIns * 10 + streakOf(user) * 5 + s.bestStreak * 2;
    }
}
