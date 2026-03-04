// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "./IVerification.sol";

interface IMinter is IVerification {
    struct UngradedMintRequest {
        address to;
        uint256[] tokenIds;
        uint256[] amounts;
        uint256 mintPrice;
    }

    struct GradedMintRequest {
        address to;
        uint256[] tokenIds;
        uint256 mintPrice;
    }

    event PlatformPaymentReceiverSet(address indexed platformPaymentReceiver);
    event PaymentTokenSet(address indexed paymentToken);
    event MintSignerAdded(address indexed signer);
    event PausedSet(bool paused);
    event ReferralStoreSet(address indexed referralStore);
    event GradedContractSet(address indexed graded);
    event UngradedContractSet(address indexed ungraded);
    event UngradedMinted(
        address indexed to,
        uint256[] tokenIds,
        uint256[] amounts,
        uint256 mintPrice
    );
    event GradedMinted(
        address indexed to,
        uint256[] tokenIds,
        uint256 mintPrice
    );
}
