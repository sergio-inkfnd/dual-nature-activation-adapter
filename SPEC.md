# Companion interface for legacy activation reads

**Discussion draft** · [Review guide](README.md) · [Ink evidence](INK.md) · [Robinhood Chain evidence](QUOTRONS.md)

## Abstract

An application can read the current relationship between a legacy NFT and a fixed amount of fungible tokens through a separate adapter. The original contracts stay unchanged. An adapter can distinguish a known permanent NFT from one whose rights it cannot establish.

## Motivation

Some dual nature pairs predate the [activation proposal](https://github.com/ethereum/ERCs/pull/2459). A mirror can lack the native `activationState(uint256)` method even though its paired token exposes enough information to classify a live NFT. Conversely, an empty mapping can return the same value as a live linked NFT. The caller needs a way to represent uncertainty without inventing a token claim.

## Specification

The key words MUST, MUST NOT, SHOULD and MAY have the meanings in [RFC 2119](https://www.rfc-editor.org/rfc/rfc2119) and [RFC 8174](https://www.rfc-editor.org/rfc/rfc8174).

### Interface and discovery

```solidity
interface IDualNatureActivationAdapter is IERC165 {
    function readActivation(address mirror, uint256 tokenId)
        external view returns (uint8 state, address base, uint256 unit);
}
```

The [standalone interface](src/IDualNatureActivationAdapter.sol) includes `IERC165`. An adapter MUST implement [ERC-165](https://eips.ethereum.org/EIPS/eip-165) and report support for `0x357d460c`, the selector of `readActivation(address,uint256)`. The inherited detection function is excluded from this interface ID. A consumer MUST check interface support on the selected adapter before relying on it. A failed discovery check leaves the observation unknown.

The caller supplies the exact ERC-721 collection address and token ID on the current chain. The adapter MUST bind the interpretation to that deployment. It MUST NOT search another collection or chain for the same number. There is no required registry or collection upgrade.

### Observations

`readActivation` MUST be read-only. For codes 0, 1 and 2, the adapter MUST establish a live ID, its relationship to the fungible contract and the pair’s fixed unit at the queried block. These results MUST include a nonzero base address and a positive unit in that base’s smallest denomination.

| State | Meaning at the queried block |
| --- | --- |
| `0` Linked | The NFT currently accounts for one liquid unit held by its owner. Counting the NFT again as an extra claim would double-count that unit. |
| `1` Redeemable | The NFT is outside liquid balance synchronization. Its owner holds the right to burn it to recover exactly one unit. |
| `2` Permanent | The NFT is outside liquid balance synchronization. No current or future owner can redeem it for the unit. |
| `254` Missing | The adapter establishes that this collection has no live NFT at this ID at this block. The complete result MUST be `(254, address(0), 0)`. |
| `255` Unknown | The adapter cannot reliably classify the ID. The complete result MUST be `(255, address(0), 0)`. |

Values 3 through 253 are reserved. A pair with only permanent activation can still have linked NFTs. An adapter MUST NOT infer permanence from the absence of a redemption method alone. Variable or partial rights that cannot be represented exactly MUST return Unknown.

An adapter MUST return Missing only when the verified deployment provides affirmative evidence of current absence for a supported ID. A generic revert, empty response or default mapping value alone cannot establish absence. Missing makes no claim about whether the ID was previously minted, burned or dissolved, or whether it can be issued again.

Unsupported deployments or IDs, unverified pair identity, contradictory evidence and unexpected failures or malformed responses to required reads MUST produce Unknown. A documented, deployment-specific absence signal MAY corroborate a successful absence read. An adapter MUST NOT rely on metadata, cached events or owner balance alone.

### Consumer behavior

1. Select a reviewed adapter and establish the expected chain, mirror, base and unit independently. Verify adapter support using ERC-165. An interface advertisement identifies the ABI. It cannot establish the truth of a response.
2. Call `readActivation` for the requested mirror and ID. Use one block for related reads. The canonical ABI result is exactly three 32-byte words.
3. Require a successful, canonical response of exactly 96 bytes. For 0 through 2, require the independently expected nonzero base and unit. Accept Missing only for `(254, address(0), 0)`. Treat everything else as Unknown, including reserved codes, reverted calls and an all-zero tuple. A client MUST NOT use a prefix of a malformed response.
4. Both Missing and Unknown MUST block any trade or other operation that depends on a live activation state, even if the requested code equals the returned code. For Missing, a wallet MAY show absence at the queried block and MUST NOT assume permanent retirement. For Unknown, a consumer MUST NOT infer backing, permanence, absence or redeemability.
5. A consumer MUST keep the adapter result distinct from native mirror support. It MUST NOT silently substitute a legacy read after a failed native check in a transaction requiring native guarantees.

[ActivationReader.sol](src/ActivationReader.sol) demonstrates steps 2 through 4 after adapter selection and discovery. Its `matches` helper checks only the live state. It cannot validate a listing by itself.

### Checking the seller at settlement

For a sale tied to a specific seller and activation state, the marketplace MUST bind the expected seller, chain, mirror, token ID and state to the authorized order terms. Here the seller is the address the NFT must transfer from. The operator executing the transfer may be different. Reading the current owner and substituting it as the expected seller would defeat this check.

1. Verify the order and its authorization. Resolve the reviewed adapter, base and unit for the specified chain and mirror independently.
2. At settlement, require both the expected live state and a successful [ERC-721](https://eips.ethereum.org/EIPS/eip-721) `ownerOf(tokenId)` response equal to the expected nonzero seller. The response MUST be one canonical address word. A failed or malformed response, an owner mismatch, a state mismatch, Missing or Unknown MUST stop the fill.
3. Use the same expected seller as `from`. Enforce the conditions at the ownership change and settle payment atomically. If any intervening action can invalidate either check, the marketplace MUST revalidate at the ownership change or decline the fill. A failed transfer or payment MUST revert the entire fill. Never retry with a substituted seller or without the checks.

The example reader's `matchesSellerAndState` checks the live state and seller for the same mirror and ID. It bounds each response, allowing up to 96 bytes and 150,000 gas for the adapter and 32 bytes and 50,000 gas for the owner lookup. These limits are local choices. The caller must reserve enough gas to handle failure. The helper does not authenticate orders, authorize transfers or prove delivery.

The [settlement fixture](test/SellerSettlement.t.sol) uses fixed terms to isolate the check. It covers a replacement holder who also approves the marketplace, a state change with the same holder, revoked approval and payment failure.

## Rationale

The three live codes match the [core draft](https://github.com/ethereum/ERCs/blob/68b160d30e8137c127cb7693fe4beeb0aede81f3/ERCS/erc-9999.md). The companion interface uses `uint8` so it can distinguish current absence from insufficient evidence without extending the native enum. Consumers must validate before casting. As [Zealynx suggested](https://ethereum-magicians.org/t/activation-for-dual-nature-token-pairs/31059/8), a wallet can now explain why a trade is unavailable. [Terminal #3837](QUOTRONS.md) returned after dissolution, so a new lookup is necessary at a later block.

The ABI and ERC-165 identifier are unchanged. Earlier consumers that treated reserved codes as Unknown continue to block a trade on code 254. An earlier adapter returning 255 conveys no evidence of absence.

## Compatibility and security

A known observation describes the current association. It does not confer [ERC-7631](https://eips.ethereum.org/EIPS/eip-7631) compliance, certify solvency, authorize a transfer or promise that a given recipient will receive the NFT. Existing approval, pause, custody and migration rules still apply.

An ID may be reissued to the same seller in the same state. When the order requires a particular issuance, the marketplace MUST also verify an authenticated identifier for that issuance and decline the fill if it cannot do so. A marketplace MUST also decline a protected sale if the legacy transfer rules can dissolve the NFT instead of delivering it and delivery cannot be guaranteed.

Treat adapter choice as a trust decision. A dishonest adapter can return a valid-looking tuple. Pin the chain and reviewed source identities. For a proxy, a stable proxy code hash alone cannot establish the current implementation. Reassess changed dependencies before relying on a known state.

The [Quotrons example](src/QuotronsActivationAdapter.sol) recognizes two non-proxy pairs on Robinhood Chain and one pair on Ink. The Ink mirror has no getter for its proxy implementation slot. An Ink consumer must independently verify the implementation address and runtime code hash at the observation block or treat the result as Unknown. The [Foundry reader](script/ReadInk.s.sol) demonstrates this check offchain. The Solidity adapter alone cannot enforce it.

## Test cases

The [review guide](README.md) links the executable tests. Cases include a dissolved and reissued ID, contradictory owner records, unavailable reads, unsupported deployments, malformed Missing results and rejection of both 254 and 255 by a state check. This example exercises Redeemable in a synthetic reader test only. None of the three Quotrons pairs grants that right.
