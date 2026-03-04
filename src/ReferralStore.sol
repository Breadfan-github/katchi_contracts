// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

import "./interfaces/IReferralStore.sol";

contract ReferralStore is IReferralStore, AccessControl, ReentrancyGuard {
    using SafeERC20 for IERC20;

    bool public paused;
    uint256 public rewardsBps; // basis points (parts per 10,000)
    uint256 public totalPendingRewards;

    mapping(address => uint256) public referralRewards;
    address public paymentToken;

    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    constructor(address paymentToken_, uint256 rewardsBps_) {
        paused = false;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
        paymentToken = paymentToken_;
        rewardsBps = rewardsBps_;
    }

    modifier notPaused() {
        require(paused == false, "CONTRACT PAUSED");
        _;
    }

    function setRewardsBps(
        uint256 newRewardsBps
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newRewardsBps < 1000, "REWARDS_BPS_TOO_HIGH");
        rewardsBps = newRewardsBps;
        emit RewardsUpdated(newRewardsBps);
    }

    // H-2 fix: actually pause the contract instead of granting role to address(0)
    function pauseContract() external onlyRole(DEFAULT_ADMIN_ROLE) {
        paused = true;
        emit PausedSet(true);
    }

    function recordReferral(
        address referrer_,
        uint256 price
    ) public nonReentrant onlyRole(OPERATOR_ROLE) {
        referralRewards[referrer_] += price;
        totalPendingRewards += price;
        emit ReferralRecorded(referrer_, price);
    }

    function claimRewards() public nonReentrant notPaused {
        uint256 rewards = referralRewards[msg.sender];
        require(rewards > 0, "NO REWARDS");
        IERC20 token = IERC20(paymentToken);
        require(
            token.balanceOf(address(this)) >= rewards,
            "INSUFFICIENT BALANCE FOR REWARDS"
        );
        referralRewards[msg.sender] = 0;
        totalPendingRewards -= rewards;
        token.safeTransfer(msg.sender, rewards);
        emit RewardsClaimed(msg.sender, rewards);
    }

    function setPaused(bool paused_) external onlyRole(DEFAULT_ADMIN_ROLE) {
        paused = paused_;
        emit PausedSet(paused_);
    }

    // Emergency functions
    function rescueETH() external onlyRole(DEFAULT_ADMIN_ROLE) {
        (bool success, ) = msg.sender.call{value: address(this).balance}("");
        require(success, "ETH TRANSFER FAILED");
    }

    // M-2 fix: protect pending referral rewards from being drained
    function rescueERC20(
        address tokenAddress
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        IERC20 token = IERC20(tokenAddress);
        uint256 balance = token.balanceOf(address(this));
        if (tokenAddress == paymentToken) {
            require(balance > totalPendingRewards, "No excess to rescue");
            token.safeTransfer(msg.sender, balance - totalPendingRewards);
        } else {
            token.safeTransfer(msg.sender, balance);
        }
    }

    receive() external payable {}
}
