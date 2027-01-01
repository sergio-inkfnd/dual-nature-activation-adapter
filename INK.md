# Quotrons on Ink

[Review guide](README.md) · [Solidity adapter](src/QuotronsActivationAdapter.sol) · [Checked reader](script/ReadInk.s.sol) · [Fork tests](fork/InkFork.t.sol) · [Robinhood Chain](QUOTRONS.md)

## Read a Terminal

Run this command from the repository root with Foundry 1.7.1 and an Ink archive endpoint. It runs locally without a wallet or a broadcast.

```sh
forge script script/ReadInk.s.sol:ReadInk --sig 'run(uint256)' 3 --fork-url https://rpc-gel.inkonchain.com --fork-block-number 65263184
```

Change the ID after `'run(uint256)'` to reproduce each row. The [snapshot block](https://explorer.inkonchain.com/block/65263184) on chain `57073` has hash `0x82004873eb0ab705ec89064624086f3322bfb3619d27d98516ea5fe4d13dde94`.

| Terminal | Evidence at block 65263184 | Result | Unit in base subunits |
| ---: | --- | --- | ---: |
| 3 | The token records a dark owner with a whole liquid unit. | Linked (0) | 1000000000000000000 |
| 3763 | Terminals records a hardwired owner. | Permanent (2) | 1000000000000000000 |
| 51 | The ID is available for reuse and has no owner. | Missing (254) | 0 |

Both live results include the token address below. The unit describes the pair’s conversion size. A permanent Terminal has no redemption right. Missing and Unknown both return a zero address and zero unit. If the RPC request fails, discard the result and treat the state as Unknown.

## How the adapter checks ownership

The Ink token calls a linked Terminal **dark**. Hardwiring burns one unit and moves the ownership record from the token to the Terminals contract.

1. Check the chain, exact collection address, token and proxy bytecode, reciprocal `token.terminals()` and `terminals.base()` links, `UNIT() == 1e18` and an ID from 1 through 4444.
2. For **Missing**, require a successful zero `token.ownerOfId(id)`, a true `token.isIdAvailable(id)`, a false `token.isHardwired(id)` and zero values for both `darkOwnerOf` and `hardwiredOwnerOf`. The proxy’s `ownerOf(id)` must also revert with the exact encoded `Error("unminted")`. For either live result below, require the same nonzero owner from both public getters and a false availability flag.
3. For **Linked**, require a false `token.isHardwired(id)`, a matching `token.darkOwnerOf(id)` and a zero `terminals.hardwiredOwnerOf(id)`. The owner must be nonexempt. The balance must be between 1 and 4,444 QUOTRON and `darkBalanceOf(owner)` must equal the whole units in that balance.
4. For **Permanent**, require a true `token.isHardwired(id)`, a zero dark owner and a matching hardwired owner. The owner may have no liquid balance.

Any conflict, unexpected failure or malformed required response yields Unknown. The [fixture tests](test/InkObservation.t.sol) vary both owner records independently. The [fork tests](fork/InkFork.t.sol) show that even when #51 appears absent, an unrecognized implementation makes the checked reader return Unknown.

## A hardwire on Ink

[Transaction `0xe30db26240b75cab0b3c187df4fc115bf20fb8db6f7049cbfd98b365df599a4f`](https://explorer.inkonchain.com/tx/0xe30db26240b75cab0b3c187df4fc115bf20fb8db6f7049cbfd98b365df599a4f) hardwired **Terminal #1343**. The owner stayed `0x3af2d30B7a7A993e411Bf16Ff343b5Ac5584A449`.

| End-of-block observation | 65225661 | 65225662 |
| --- | ---: | ---: |
| State | Linked | Permanent |
| Ownership record | Token | Terminals |
| Owner balance in QUOTRON | 6 | 5 |
| Total supply in QUOTRON | 899 | 898 |
| Total hardwired Terminals | 3,545 | 3,546 |

The [seller regression test](fork/InkFork.t.sol) checks the same owner's Linked order at both blocks. After the hardwire the seller still matches, but the Linked order fails the state check. A fresh order for Permanent matches. The test also runs the separate implementation check at each block.

## Verifying the Terminals implementation

The token is a fixed contract. Terminals is an upgradeable proxy. [Transaction `0xb039ef68da3fd9bc1c340db6929273f59d50f6d2a21c18cccf0d959cbd9d4cb3`](https://explorer.inkonchain.com/tx/0xb039ef68da3fd9bc1c340db6929273f59d50f6d2a21c18cccf0d959cbd9d4cb3) changed the implementation at block 61539960. The proxy address and bytecode stayed the same. The tests read #3 as Linked and #3763 as Permanent at both 61539959 and 61539960.

| Contract | Address | Runtime code hash |
| --- | --- | --- |
| Token | [`0xfe858a0Dd13DB45Cc11E89902B44e139865e2012`](https://explorer.inkonchain.com/address/0xfe858a0Dd13DB45Cc11E89902B44e139865e2012?tab=contract) | `0xefe0c247483a2d0f88ec86b430821ef0624b3ec6d6e4f4665f71e80eda7d3559` |
| Terminals proxy | [`0x69b56842c64bBEAa58A7B7659761059E34147Be1`](https://explorer.inkonchain.com/address/0x69b56842c64bBEAa58A7B7659761059E34147Be1?tab=contract) | `0x99e4d8f24764f120a6ffda5d647c83483981c798dc0957effc6bd7c3193ee0e1` |
| Initial implementation | [`0x4F86b0ad3085F96DFF0AF5d180131598D7e096b6`](https://explorer.inkonchain.com/address/0x4F86b0ad3085F96DFF0AF5d180131598D7e096b6?tab=contract) | `0x6708165332467104891dfad98e3ccc02599cb8d7c291f853bc68dc76982abd60` |
| Implementation after the upgrade | [`0xf75f1947F97683f92Ea1546a1A9424Da09aE07A9`](https://explorer.inkonchain.com/address/0xf75f1947F97683f92Ea1546a1A9424Da09aE07A9?tab=contract) | `0xb79a690287c34a7b8e7a0e313e968ec82fafb5400bc5520d71e4c90cfb4eb0d8` |

**Check the implementation at the same block as the observation.** The onchain adapter can check the token and proxy code, but this proxy exposes no implementation getter. A different implementation could return the same answers. The [Foundry script](script/ReadInk.s.sol) reads the [ERC-1967 implementation slot](https://eips.ethereum.org/EIPS/eip-1967) at `0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc` and checks the implementation address and runtime hash together. It runs the fork under Cancun rules because the upgraded implementation uses transient storage.

An RPC client can make the same checks using `eth_getStorageAt` and the runtime code from `eth_getCode` at one pinned block. Treat any unrecognized address or code hash as Unknown until reviewed. The fork tests simulate each mismatch separately while the raw ownership calls still succeed. This offchain check cannot guarantee the state at a later transfer.
