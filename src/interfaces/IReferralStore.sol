// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

interface IReferralStore {
    function recordReferral(address referrer, uint256 mintPrice) external;
    function rewardsBps() external view returns (uint256);
    function setRewardsBps(uint256 newRewardsBps) external;

    event PermittedCallerAdded(address indexed caller);
    event ReferralRecorded(address indexed user, uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    event RewardsUpdated(uint256 newRewards);
    event PausedSet(bool paused);
}
