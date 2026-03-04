// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import "./interfaces/IUngraded.sol";
import "./interfaces/IGraded.sol";
import "./interfaces/ISellback.sol";

contract Sellback is
    ISellback,
    ReentrancyGuard,
    AccessControl,
    IERC1155Receiver,
    IERC721Receiver
{
    using ECDSA for bytes32;
    using SafeERC20 for IERC20;

    bool public paused;
    address public paymentToken;
    IGraded public graded;
    IUngraded public ungraded;

    bytes32 public constant SELLBACK_SIGNER_ROLE =
        keccak256("SELLBACK_SIGNER_ROLE");

    // Nonce mapping to prevent replay attacks
    mapping(address => uint256) public nonces;

    constructor(
        address paymentToken_,
        address graded_,
        address ungraded_,
        address sellbackSigner_
    ) {
        paused = false;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(SELLBACK_SIGNER_ROLE, sellbackSigner_);

        graded = IGraded(graded_);
        ungraded = IUngraded(ungraded_);

        paymentToken = paymentToken_;
    }

    modifier notPaused() {
        require(paused == false, "CONTRACT PAUSED");
        _;
    }

    modifier canSellbackUngraded(
        UngradedSellbackRequest memory request,
        MintRequestVerification memory vrf
    ) {
        // Validate basic parameters
        require(request.to != address(0), "Invalid recipient");
        require(request.tokenIds.length > 0, "Empty token IDs");
        require(
            request.tokenIds.length == request.amounts.length,
            "Array length mismatch"
        );
        require(request.tokenIds.length <= 50, "Too many tokens"); // Gas limit protection
        require(block.timestamp <= vrf.deadline, "Signature expired");
        require(vrf.deadline <= block.timestamp + 1 hours, "Deadline too far");

        // Generate expected message hash
        bytes32 expectedHash = generateUngradedMessageHash(
            msg.sender,
            nonces[msg.sender],
            request,
            vrf.deadline
        );

        // Verify the provided hash matches expected
        require(vrf.messageHash == expectedHash, "Invalid message hash");

        // Verify signature
        address recovered = vrf.messageHash.recover(vrf.signature);
        require(
            hasRole(SELLBACK_SIGNER_ROLE, recovered),
            "Invalid sellback signature"
        );

        _;
    }

    modifier canSellbackGraded(
        GradedSellbackRequest memory request,
        MintRequestVerification memory vrf
    ) {
        // Validate basic parameters
        require(request.to != address(0), "Invalid recipient");
        // H-3 fix: add length validation
        require(
            request.tokenIds.length > 0 && request.tokenIds.length <= 50,
            "Invalid token count"
        );
        require(block.timestamp <= vrf.deadline, "Signature expired");
        require(vrf.deadline <= block.timestamp + 1 hours, "Deadline too far");

        // Generate expected message hash
        bytes32 expectedHash = generateGradedMessageHash(
            msg.sender,
            nonces[msg.sender],
            request,
            vrf.deadline
        );

        // Verify the provided hash matches expected
        require(vrf.messageHash == expectedHash, "Invalid message hash");

        // Verify signature
        address recovered = vrf.messageHash.recover(vrf.signature);
        require(
            hasRole(SELLBACK_SIGNER_ROLE, recovered),
            "Invalid sellback signature"
        );

        _;
    }

    function setPaused(bool paused_) external onlyRole(DEFAULT_ADMIN_ROLE) {
        paused = paused_;
        emit PausedSet(paused_);
    }

    /**
     * @dev Generate message hash for multiple graded sellback
     */
    function generateGradedMessageHash(
        address user,
        uint256 nonce,
        GradedSellbackRequest memory request,
        uint256 deadline
    ) public view returns (bytes32) {
        return
            keccak256(
                abi.encodePacked(
                    "\x19Ethereum Signed Message:\n32",
                    keccak256(
                        abi.encodePacked(
                            "SELLBACK_GRADED",
                            block.chainid,
                            address(this),
                            user,
                            request.to,
                            request.tokenIds,
                            request.totalSellbackAmount,
                            nonce,
                            deadline
                        )
                    )
                )
            );
    }

    /**
     * @dev Generate message hash for ungraded sellback
     */
    function generateUngradedMessageHash(
        address user,
        uint256 nonce,
        UngradedSellbackRequest memory request,
        uint256 deadline
    ) public view returns (bytes32) {
        return
            keccak256(
                abi.encodePacked(
                    "\x19Ethereum Signed Message:\n32",
                    keccak256(
                        abi.encodePacked(
                            "SELLBACK_UNGRADED",
                            block.chainid,
                            address(this),
                            user,
                            request.to,
                            keccak256(abi.encodePacked(request.tokenIds)),
                            keccak256(abi.encodePacked(request.amounts)),
                            request.totalSellbackAmount,
                            nonce,
                            deadline
                        )
                    )
                )
            );
    }

    function sellbackGraded(
        GradedSellbackRequest memory request,
        MintRequestVerification memory vrf
    ) public notPaused nonReentrant canSellbackGraded(request, vrf) {
        require(
            IERC20(paymentToken).balanceOf(address(this)) >=
                request.totalSellbackAmount,
            "Insufficient contract balance"
        );

        for (uint256 i = 0; i < request.tokenIds.length; i++) {
            graded.safeTransferFrom(
                msg.sender,
                address(this),
                request.tokenIds[i]
            );
            graded.burn(request.tokenIds[i]);
        }

        // H-1 fix: use safeTransfer instead of transfer
        IERC20(paymentToken).safeTransfer(request.to, request.totalSellbackAmount);
        nonces[msg.sender]++;

        emit SellbackGraded(
            msg.sender,
            request.tokenIds,
            request.totalSellbackAmount
        );
    }

    function sellbackUngraded(
        UngradedSellbackRequest memory request,
        MintRequestVerification memory vrf
    ) public notPaused nonReentrant canSellbackUngraded(request, vrf) {
        require(
            IERC20(paymentToken).balanceOf(address(this)) >=
                request.totalSellbackAmount,
            "Insufficient contract balance"
        );
        ungraded.safeBatchTransferFrom(
            msg.sender,
            address(this),
            request.tokenIds,
            request.amounts,
            ""
        );

        ungraded.batchBurn(request.tokenIds, request.amounts);
        // H-1 fix: use safeTransfer instead of transfer
        IERC20(paymentToken).safeTransfer(request.to, request.totalSellbackAmount);
        nonces[msg.sender]++;

        emit SellbackUngraded(
            msg.sender,
            request.tokenIds,
            request.amounts,
            request.totalSellbackAmount
        );
    }

    /**
     * @dev Get current nonce for a user
     */
    function getNonce(address user) external view returns (uint256) {
        return nonces[user];
    }

    /**
     * @dev Add a new sellback signer
     */
    function addSellbackSigner(
        address signer
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(signer != address(0), "Invalid signer address");
        _grantRole(SELLBACK_SIGNER_ROLE, signer);
        emit SellbackSignerAdded(signer);
    }

    /**
     * @dev Remove a sellback signer
     */
    function removeSellbackSigner(
        address signer
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _revokeRole(SELLBACK_SIGNER_ROLE, signer);
    }

    /**
     * @dev Check if an address has sellback signer role
     */
    function isSellbackSigner(address account) external view returns (bool) {
        return hasRole(SELLBACK_SIGNER_ROLE, account);
    }

    function onERC1155Received(
        address operator,
        address from,
        uint256 id,
        uint256 value,
        bytes calldata data
    ) external returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    // C-2 fix: return correct selector for batch receive
    function onERC1155BatchReceived(
        address operator,
        address from,
        uint256[] calldata ids,
        uint256[] calldata values,
        bytes calldata data
    ) external returns (bytes4) {
        return this.onERC1155BatchReceived.selector;
    }

    function onERC721Received(
        address operator,
        address from,
        uint256 tokenId,
        bytes calldata data
    ) external returns (bytes4) {
        return this.onERC721Received.selector;
    }

    function rescueETH() external onlyRole(DEFAULT_ADMIN_ROLE) {
        (bool success, ) = msg.sender.call{value: address(this).balance}("");
        require(success, "ETH TRANSFER FAILED");
    }

    function rescueERC20(
        address tokenAddress
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        IERC20 token = IERC20(tokenAddress);
        token.safeTransfer(msg.sender, token.balanceOf(address(this)));
    }

    receive() external payable {}
}
