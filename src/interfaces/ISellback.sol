// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "./IVerification.sol";

interface ISellback is IVerification {
    struct GradedSellbackRequest {
        address to;
        uint256[] tokenIds;
        uint256 totalSellbackAmount;
    }

    struct UngradedSellbackRequest {
        address to;
        uint256[] tokenIds;
        uint256[] amounts;
        uint256 totalSellbackAmount;
    }

    event SellbackSignerAdded(address indexed signer);
    event PausedSet(bool paused);
    event SellbackUngraded(
        address indexed user,
        uint256[] tokenIds,
        uint256[] amounts,
        uint256 totalSellbackAmount
    );

    event SellbackGraded(
        address indexed user,
        uint256[] tokenIds,
        uint256 totalSellbackAmount
    );
}
