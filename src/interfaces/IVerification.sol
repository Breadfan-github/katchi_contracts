// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

interface IVerification {
    struct MintRequestVerification {
        bytes32 messageHash;
        bytes signature;
        uint256 deadline;
    }
}
