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

`readActivation` MUST be read-only. It MUST use evidence from the state being queried and MUST establish a live ID, its specific relationship to a fungible contract and that pair’s fixed unit before returning a known observation. A known tuple MUST contain a nonzero base address and a positive unit in that base’s smallest denomination.

| State | Meaning at the queried block |
| --- | --- |
| `0` Linked | The NFT currently accounts for one liquid unit held by its owner. Counting the NFT again as an extra claim would double-count that unit. |
| `1` Redeemable | The NFT is outside liquid balance synchronization. Its owner holds the right to burn it to recover exactly one unit. |
| `2` Permanent | The NFT is outside liquid balance synchronization. No current or future owner can redeem it for the unit. |
| `255` Unknown | The adapter cannot establish a supported live state. The complete result MUST be `(255, address(0), 0)`. |

Values 3 through 254 are reserved. A pair with only permanent activation can still have linked NFTs. An adapter MUST NOT infer permanence from the absence of a redemption method alone. Variable or partial rights that cannot be represented exactly MUST return Unknown.

Missing, burned or dissolved IDs, unsupported collections, unverified pair identity, inconsistent evidence and failed or malformed required reads MUST produce Unknown. An adapter MUST NOT use metadata, cached events, owner balance alone or a default mapping value as sufficient evidence.

### Consumer behavior

1. Select a reviewed adapter and establish the expected chain, mirror, base and unit independently. Verify adapter support using ERC-165. An interface advertisement identifies the ABI. It cannot establish the truth of a response.
2. Call `readActivation` for the requested mirror and ID. Use one block for related reads. The canonical ABI result is exactly three 32-byte words.
3. Treat a failed call, unexpected length, noncanonical encoding, reserved code, zero or unexpected base, or zero or unexpected unit as Unknown. A client MUST NOT use a prefix of a malformed response. An all-zero tuple is invalid even though `0` is a valid state code.
4. For Unknown, a consumer MUST NOT infer backing, permanence, absence or redeemability. If an operation depends on a known state, it MUST stop when the result is unknown. A wallet MAY check NFT existence separately.
5. A consumer MUST keep the adapter result distinct from native mirror support. It MUST NOT silently substitute a legacy read after a failed native check in a transaction requiring native guarantees.

[ActivationReader.sol](src/ActivationReader.sol) demonstrates steps 2 and 3 after adapter selection and discovery. It copies at most 96 bytes and budgets 150,000 gas per read. That budget is a local choice. A caller must reserve gas to handle a failed read.

## Rationale

The three known codes match the [core draft](https://github.com/ethereum/ERCs/blob/68b160d30e8137c127cb7693fe4beeb0aede81f3/ERCS/erc-9999.md). The adapter uses a different selector and a raw `uint8` so it can represent 255 without extending the native enum. Consumers must validate before casting. A single response ties the classification to its denomination. One unknown code avoids claiming that a failed lookup proves nonexistence.

## Compatibility and security

A known observation describes the current association. It does not confer [ERC-7631](https://eips.ethereum.org/EIPS/eip-7631) compliance, certify solvency, authorize a transfer or promise that a given recipient will receive the NFT. Existing approval, pause, custody and migration rules still apply.

A marketplace that promises a state at delivery must enforce the buyer’s terms at the ownership change, atomically with payment. A displayed observation cannot do that. If the legacy transfer rules prevent verification, the marketplace must decline that protected fill. A matching state cannot identify a previous lifetime of a recycled ID.

Treat adapter choice as a trust decision. A dishonest adapter can return a valid-looking tuple. Pin the chain and reviewed source identities. For a proxy, a stable proxy code hash alone cannot establish the current implementation. Reassess changed dependencies before relying on a known state.

The [Quotrons example](src/QuotronsActivationAdapter.sol) recognizes two non-proxy pairs on Robinhood Chain and one pair on Ink. The Ink mirror has no getter for its proxy implementation slot. An Ink consumer must independently verify the implementation address and runtime code hash at the observation block or treat the result as Unknown. The [Foundry reader](script/ReadInk.s.sol) demonstrates this check offchain. The Solidity adapter alone cannot enforce it.

## Test cases

The [review guide](README.md) links the executable tests. A conforming adapter should exercise known observations for the modes it supports and unknown responses for absent IDs, unsupported deployments and insufficient evidence. This example exercises Redeemable in a synthetic reader test only. None of the three Quotrons pairs grants that right.
