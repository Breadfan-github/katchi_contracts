# TCG Contracts

Solidity smart contracts for a Trading Card Game (TCG) NFT platform on Avalanche. The system supports minting, selling back, and referral rewards for both graded (ERC-721) and ungraded (ERC-1155) cards, with payments in ERC-20 (USDC).

## Architecture

```
                  ┌──────────────┐
                  │   Backend    │
                  │   Signer     │
                  └──────┬───────┘
                         │ signs mint/sellback requests
                         ▼
┌──────────┐     ┌──────────────┐     ┌───────────────┐
│  Graded  │◄────│    Minter    │────►│   Ungraded    │
│ (ERC-721)│     └──────┬───────┘     │  (ERC-1155)   │
└──────────┘            │             └───────────────┘
                        │ referral rewards
                        ▼
                ┌──────────────┐
                │ReferralStore │
                └──────────────┘

┌──────────┐     ┌──────────────┐     ┌───────────────┐
│  Graded  │────►│   Sellback   │◄────│   Ungraded    │
│ (ERC-721)│     └──────┬───────┘     │  (ERC-1155)   │
└──────────┘            │             └───────────────┘
                        │ ERC-20 payout
                        ▼
                    [ User ]
```

## Contracts

### Graded (`src/Graded.sol`)

ERC-721 NFT representing graded trading cards. Each token has a unique ID.

| Function | Access | Description |
|----------|--------|-------------|
| `mint(to, tokenId)` | `MINTER_ROLE` | Mint a single graded card |
| `mintBatch(to, tokenIds)` | `MINTER_ROLE` | Mint multiple graded cards |
| `batchBurn(tokenIds)` | Owner/Approved | Burn multiple cards (caller must own or be approved) |
| `pause()` / `unpause()` | `PAUSER_ROLE` | Pause/unpause all transfers |
| `setBaseURI(uri)` | `DEFAULT_ADMIN_ROLE` | Update metadata base URI |

**Inherited**: ERC721, ERC721Enumerable, ERC721Pausable, ERC721Burnable, AccessControl

---

### Ungraded (`src/Ungraded.sol`)

ERC-1155 multi-token representing ungraded trading cards. Supports multiple copies per token ID.

| Function | Access | Description |
|----------|--------|-------------|
| `mint(account, id, amount)` | `MINTER_ROLE` | Mint a single token type |
| `mintBatch(to, ids, amounts)` | `MINTER_ROLE` | Mint multiple token types |
| `batchBurn(tokenIds, amounts)` | Caller only | Burn from caller's own balance |
| `pause()` / `unpause()` | `PAUSER_ROLE` | Pause/unpause all transfers |
| `setURI(newuri)` | `DEFAULT_ADMIN_ROLE` | Update metadata URI |

**Inherited**: ERC1155, ERC1155Pausable, ERC1155Burnable, AccessControl

---

### Minter (`src/Minter.sol`)

Central minting contract. Users submit backend-signed requests to mint cards and pay with ERC-20 tokens. Supports referral rewards.

**Mint flow**:
1. Backend signer creates a signed `MintRequestVerification` (includes chain ID, contract address, user, nonce, deadline)
2. User calls `mintUngraded()` or `mintGraded()` with the signed request
3. Contract verifies signature, processes ERC-20 payment, splits referral rewards, mints tokens
4. User nonce increments (prevents replay)

| Function | Access | Description |
|----------|--------|-------------|
| `mintUngraded(request, referrer, vrf)` | Public (signed) | Mint ungraded cards with payment |
| `mintGraded(request, referrer, vrf)` | Public (signed) | Mint graded cards with payment |
| `setPaused(bool)` | `DEFAULT_ADMIN_ROLE` | Pause/unpause minting |
| `addMintSigner(addr)` | `DEFAULT_ADMIN_ROLE` | Add authorized signer |
| `removeMintSigner(addr)` | `DEFAULT_ADMIN_ROLE` | Remove signer |
| `setReferralStore(addr)` | `DEFAULT_ADMIN_ROLE` | Update referral store address |
| `setGradedContract(addr)` | `DEFAULT_ADMIN_ROLE` | Update Graded contract address |
| `setUngradedContract(addr)` | `DEFAULT_ADMIN_ROLE` | Update Ungraded contract address |
| `updatePaymentToken(addr)` | `DEFAULT_ADMIN_ROLE` | Change ERC-20 payment token |
| `updatePlatformPaymentReceiver(addr)` | `DEFAULT_ADMIN_ROLE` | Change platform wallet |
| `rescueETH()` / `rescueERC20(addr)` | `DEFAULT_ADMIN_ROLE` | Emergency fund recovery |

**Signature hash format** (graded):
```
keccak256("MINT_GRADED", chainId, contractAddr, user, to, keccak256(tokenIds), mintPrice, referrer, nonce, deadline)
```

**Signature hash format** (ungraded):
```
keccak256("MINT_UNGRADED", chainId, contractAddr, user, to, keccak256(tokenIds), keccak256(amounts), mintPrice, referrer, nonce, deadline)
```

**Payment split**: If a valid referrer is provided (non-zero, not the buyer), `rewardsBps` basis points go to the ReferralStore. The remainder goes to `platformPaymentReceiver`.

---

### Sellback (`src/SellBack.sol`)

Allows users to sell cards back to the platform for ERC-20 payment. Requires a backend-signed request with the payout amount.

**Sellback flow**:
1. Backend signer creates a signed `MintRequestVerification` for the sellback
2. User calls `sellbackGraded()` or `sellbackUngraded()`
3. Contract verifies signature, transfers NFTs from user to contract, burns them, pays user in ERC-20

| Function | Access | Description |
|----------|--------|-------------|
| `sellbackGraded(request, vrf)` | Public (signed) | Sell graded cards back |
| `sellbackUngraded(request, vrf)` | Public (signed) | Sell ungraded cards back |
| `setPaused(bool)` | `DEFAULT_ADMIN_ROLE` | Pause/unpause sellback |
| `addSellbackSigner(addr)` | `DEFAULT_ADMIN_ROLE` | Add authorized signer |
| `removeSellbackSigner(addr)` | `DEFAULT_ADMIN_ROLE` | Remove signer |
| `rescueETH()` / `rescueERC20(addr)` | `DEFAULT_ADMIN_ROLE` | Emergency fund recovery |

**Signature hash format** (graded):
```
keccak256("SELLBACK_GRADED", chainId, contractAddr, user, to, tokenIds, totalSellbackAmount, nonce, deadline)
```

**Signature hash format** (ungraded):
```
keccak256("SELLBACK_UNGRADED", chainId, contractAddr, user, to, keccak256(tokenIds), keccak256(amounts), totalSellbackAmount, nonce, deadline)
```

---

### ReferralStore (`src/ReferralStore.sol`)

Tracks and distributes referral rewards. The Minter sends ERC-20 tokens here when a referred mint occurs. Referrers can claim accumulated rewards.

| Function | Access | Description |
|----------|--------|-------------|
| `recordReferral(referrer, amount)` | `OPERATOR_ROLE` | Record a referral reward (called by Minter) |
| `claimRewards()` | Public | Claim accumulated referral rewards |
| `setRewardsBps(bps)` | `DEFAULT_ADMIN_ROLE` | Set reward rate (max 999 bps / 9.99%) |
| `pauseContract()` | `DEFAULT_ADMIN_ROLE` | Pause the contract |
| `setPaused(bool)` | `DEFAULT_ADMIN_ROLE` | Set pause state |
| `rescueETH()` / `rescueERC20(addr)` | `DEFAULT_ADMIN_ROLE` | Emergency recovery (protects pending rewards) |

---

## Interfaces

| Interface | Location | Description |
|-----------|----------|-------------|
| `IVerification` | `src/interfaces/IVerification.sol` | Shared `MintRequestVerification` struct |
| `IGraded` | `src/interfaces/IGraded.sol` | Graded contract interface |
| `IUngraded` | `src/interfaces/IUngraded.sol` | Ungraded contract interface |
| `IMinter` | `src/interfaces/IMinter.sol` | Minter structs and events |
| `ISellback` | `src/interfaces/ISellback.sol` | Sellback structs and events |
| `IReferralStore` | `src/interfaces/IReferralStore.sol` | ReferralStore interface |

## Access Control Roles

| Role | Contract | Purpose |
|------|----------|---------|
| `DEFAULT_ADMIN_ROLE` | All | Full admin (config, pause, rescue, role management) |
| `MINTER_ROLE` | Graded, Ungraded | Can mint tokens (granted to Minter contract) |
| `PAUSER_ROLE` | Graded, Ungraded | Can pause/unpause transfers |
| `MINT_SIGNER_ROLE` | Minter | Backend signer for mint requests |
| `SELLBACK_SIGNER_ROLE` | Sellback | Backend signer for sellback requests |
| `OPERATOR_ROLE` | ReferralStore | Can record referrals (granted to Minter contract) |

## Security Features

- **Replay protection**: Per-user nonce incremented on each mint/sellback
- **Signature expiry**: Deadline checked against block timestamp (max 1 hour)
- **Cross-chain replay protection**: `block.chainid` and `address(this)` included in all signed hashes
- **Reentrancy guard**: All state-changing public functions use `nonReentrant`
- **Safe ERC-20 transfers**: Uses OpenZeppelin `SafeERC20` throughout
- **Referral reward protection**: `rescueERC20` cannot drain pending referral rewards
- **Pausable**: All contracts can be paused by admin
- **Batch limits**: Maximum 50 tokens per batch operation

## Deployment

**Chain**: Avalanche C-Chain (43114)

### Prerequisites

```shell
cp .env.example .env
# Set AVALANCHE_RPC_URL, SNOWTRACE_API_KEY, and deployer private key
```

### Build

```shell
forge build
```

### Deploy

```shell
# Full deployment (all contracts)
forge script script/Deploy.s.sol --rpc-url avalanche --broadcast --verify

# Individual contracts
forge script script/DeployGraded.s.sol --rpc-url avalanche --broadcast --verify
forge script script/DeploySellback.s.sol --rpc-url avalanche --broadcast --verify
forge script script/DeployReferralstore.s.sol --rpc-url avalanche --broadcast --verify
```

### Post-deployment Setup

1. Grant `MINTER_ROLE` on Graded and Ungraded to the Minter contract
2. Grant `OPERATOR_ROLE` on ReferralStore to the Minter contract
3. Fund the Sellback contract with ERC-20 for buybacks
4. Configure `MINT_SIGNER_ROLE` and `SELLBACK_SIGNER_ROLE` with backend signer addresses

## Dependencies

- [OpenZeppelin Contracts v5.x](https://github.com/OpenZeppelin/openzeppelin-contracts) - ERC-721, ERC-1155, AccessControl, ReentrancyGuard, SafeERC20
- [OpenZeppelin Contracts Upgradeable](https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable)
- [Forge Std](https://github.com/foundry-rs/forge-std) - Foundry testing and scripting
