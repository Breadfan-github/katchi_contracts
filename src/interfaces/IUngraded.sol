// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";

interface IUngraded is IERC1155 {
    function mintBatch(
        address to,
        uint256[] memory ids,
        uint256[] memory amounts
    ) external;

    function batchBurn(
        uint256[] memory tokenIds,
        uint256[] memory amounts
    ) external;

    event BatchMinted(address indexed to, uint256[] ids, uint256[] amounts);
}
