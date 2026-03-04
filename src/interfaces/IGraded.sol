// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "@openzeppelin/contracts/token/ERC721/IERC721.sol";

interface IGraded is IERC721 {
    function mintBatch(
        address to,
        uint256[] memory ids
    ) external returns (uint256[] memory);

    function burn(uint256 tokenId) external;
}
