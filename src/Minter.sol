// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./interfaces/IUngraded.sol";
import "./interfaces/IGraded.sol";

import "./interfaces/IMinter.sol";

import "./interfaces/IReferralStore.sol";

contract Minter is IMinter, ReentrancyGuard, AccessControl {
    using ECDSA for bytes32;
    using SafeERC20 for IERC20;

    bool public paused;

    address public paymentToken;
    address public platformPaymentReceiver;

    bytes32 public constant MINT_SIGNER_ROLE = keccak256("MINT_SIGNER_ROLE");

    IReferralStore public referralStore;
    IGraded public graded;
    IUngraded public ungraded;

    // Nonce mapping to prevent replay attacks
    mapping(address => uint256) public nonces;

    constructor(
        address paymentToken_,
        address platformPaymentReceiver_,
        address referralStore_,
        address graded_,
        address ungraded_,
        address mintSigner_
    ) {
        paused = false;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINT_SIGNER_ROLE, mintSigner_);

        graded = IGraded(graded_);
        ungraded = IUngraded(ungraded_);

        paymentToken = paymentToken_;
        platformPaymentReceiver = platformPaymentReceiver_;
        referralStore = IReferralStore(referralStore_);
    }

    modifier notPaused() {
        require(paused == false, "CONTRACT PAUSED");
        _;
    }

    function setPaused(bool paused_) external onlyRole(DEFAULT_ADMIN_ROLE) {
        paused = paused_;
        emit PausedSet(paused_);
    }

    /**
     * @dev Generate message hash for ungraded minting
     */
    function generateUngradedMessageHash(
        address user,
        uint256 nonce,
        UngradedMintRequest memory request,
        address referrer,
        uint256 deadline
    ) public view returns (bytes32) {
        return
            keccak256(
                abi.encodePacked(
                    "\x19Ethereum Signed Message:\n32",
                    keccak256(
                        abi.encodePacked(
                            "MINT_UNGRADED",
                            block.chainid,
                            address(this),
                            user,
                            request.to,
                            keccak256(abi.encodePacked(request.tokenIds)),
                            keccak256(abi.encodePacked(request.amounts)),
                            request.mintPrice,
                            referrer,
                            nonce,
                            deadline
                        )
                    )
                )
            );
    }

    /**
     * @dev Generate message hash for graded minting
     */
    function generateGradedMessageHash(
        address user,
        uint256 nonce,
        GradedMintRequest memory request,
        address referrer,
        uint256 deadline
    ) public view returns (bytes32) {
        return
            keccak256(
                abi.encodePacked(
                    "\x19Ethereum Signed Message:\n32",
                    keccak256(
                        abi.encodePacked(
                            "MINT_GRADED",
                            block.chainid,
                            address(this),
                            user,
                            request.to,
                            keccak256(abi.encodePacked(request.tokenIds)),
                            request.mintPrice,
                            referrer,
                            nonce,
                            deadline
                        )
                    )
                )
            );
    }

    modifier canMintUngraded(
        UngradedMintRequest memory request,
        address referrer,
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
            referrer,
            vrf.deadline
        );

        // Verify the provided hash matches expected
        require(vrf.messageHash == expectedHash, "Invalid message hash");

        // Verify signature
        address recovered = vrf.messageHash.recover(vrf.signature);
        require(hasRole(MINT_SIGNER_ROLE, recovered), "Invalid mint signature");

        _;
    }

    modifier canMintGraded(
        GradedMintRequest memory request,
        address referrer,
        MintRequestVerification memory vrf
    ) {
        // Validate basic parameters
        require(request.to != address(0), "Invalid recipient");
        require(
            request.tokenIds.length > 0 && request.tokenIds.length <= 50,
            "Invalid amount"
        );
        require(block.timestamp <= vrf.deadline, "Signature expired");
        require(vrf.deadline <= block.timestamp + 1 hours, "Deadline too far");

        // Generate expected message hash
        bytes32 expectedHash = generateGradedMessageHash(
            msg.sender,
            nonces[msg.sender],
            request,
            referrer,
            vrf.deadline
        );

        // Verify the provided hash matches expected
        require(vrf.messageHash == expectedHash, "Invalid message hash");

        // Verify signature
        address recovered = vrf.messageHash.recover(vrf.signature);
        require(hasRole(MINT_SIGNER_ROLE, recovered), "Invalid mint signature");

        _;
    }

    function setReferralStore(
        address _referralStore
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_referralStore != address(0), "Invalid address");
        referralStore = IReferralStore(_referralStore);
        emit ReferralStoreSet(_referralStore);
    }

    function setGradedContract(
        address _graded
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_graded != address(0), "Invalid address");
        graded = IGraded(_graded);
        emit GradedContractSet(_graded);
    }

    function setUngradedContract(
        address _ungraded
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_ungraded != address(0), "Invalid address");
        ungraded = IUngraded(_ungraded);
        emit UngradedContractSet(_ungraded);
    }

    function updatePaymentToken(
        address _paymentToken
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_paymentToken != address(0), "Invalid address");
        paymentToken = _paymentToken;
        emit PaymentTokenSet(_paymentToken);
    }

    function updatePlatformPaymentReceiver(
        address _platformPaymentReceiver
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_platformPaymentReceiver != address(0), "Invalid address");
        platformPaymentReceiver = _platformPaymentReceiver;
        emit PlatformPaymentReceiverSet(_platformPaymentReceiver);
    }

    function _processPayment(uint256 mintPrice, address referrer) private {
        if (mintPrice == 0) {
            return;
        }

        // Transfer full payment to this contract first
        IERC20(paymentToken).safeTransferFrom(
            msg.sender,
            address(this),
            mintPrice
        );

        uint256 platformPayment = mintPrice;

        uint256 referralRewards = (mintPrice * referralStore.rewardsBps()) /
            10000;

        if (
            referralRewards > 0 &&
            referrer != address(0) &&
            referrer != msg.sender
        ) {
            // Transfer to referral store
            IERC20(paymentToken).safeTransfer(
                address(referralStore),
                referralRewards
            );

            // Record the referral (external call after state changes)
            referralStore.recordReferral(referrer, referralRewards);
            platformPayment -= referralRewards;
        }

        // Transfer remaining amount to platform
        if (platformPayment > 0) {
            IERC20(paymentToken).safeTransfer(
                platformPaymentReceiver,
                platformPayment
            );
        }
    }

    function mintUngraded(
        UngradedMintRequest memory request,
        address referrer,
        MintRequestVerification memory vrf
    ) public notPaused nonReentrant canMintUngraded(request, referrer, vrf) {
        // Process payment
        _processPayment(request.mintPrice, referrer);

        // Mint tokens
        ungraded.mintBatch(request.to, request.tokenIds, request.amounts);
        nonces[msg.sender]++;

        emit UngradedMinted(
            request.to,
            request.tokenIds,
            request.amounts,
            request.mintPrice
        );
    }

    function mintGraded(
        GradedMintRequest memory request,
        address referrer,
        MintRequestVerification memory vrf
    ) public notPaused nonReentrant canMintGraded(request, referrer, vrf) {
        // Process payment
        _processPayment(request.mintPrice, referrer);

        // Mint tokens
        graded.mintBatch(request.to, request.tokenIds);

        nonces[msg.sender]++;

        emit GradedMinted(request.to, request.tokenIds, request.mintPrice);
    }

    /**
     * @dev Add a new mint signer
     */
    function addMintSigner(
        address signer
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(signer != address(0), "Invalid signer address");
        _grantRole(MINT_SIGNER_ROLE, signer);
        emit MintSignerAdded(signer);
    }

    /**
     * @dev Remove a mint signer
     */
    function removeMintSigner(
        address signer
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _revokeRole(MINT_SIGNER_ROLE, signer);
    }

    /**
     * @dev Check if an address has mint signer role
     */
    function isMintSigner(address account) external view returns (bool) {
        return hasRole(MINT_SIGNER_ROLE, account);
    }

    /**
     * @dev Get current nonce for a user
     */
    function getNonce(address user) external view returns (uint256) {
        return nonces[user];
    }

    // Emergency functions
    function rescueETH() external onlyRole(DEFAULT_ADMIN_ROLE) {
        (bool success, ) = msg.sender.call{value: address(this).balance}("");
        require(success, "ETH_TRANSFER_FAILED");
    }

    function rescueERC20(
        address tokenAddress
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        IERC20 token = IERC20(tokenAddress);
        token.safeTransfer(msg.sender, token.balanceOf(address(this)));
    }

    receive() external payable {}
}
