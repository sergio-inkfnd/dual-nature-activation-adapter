# Quotrons on Robinhood Chain

[Review guide](README.md) · [Companion specification](SPEC.md) · [Source](src/QuotronsActivationAdapter.sol) · [Archive tests](fork/QuotronsFork.t.sol) · [Ink deployment](INK.md)

## The check that matters

On Robinhood Chain at block **150815181**, the original Quotrons base answered `false` for both `isHardwired(1)` and `isHardwired(19)`. Terminal #1 had an owner. Terminal #19 had none. Interpreting both as linked would have created an apparent claim for a missing NFT.

| Terminal | Original mirror | Successor mirror |
| ---: | --- | --- |
| 1 | Linked | Permanent |
| 3 | Linked | Missing |
| 19 | Missing | Linked |
| 3763 | Permanent | Permanent |

Both contracts use one QUOTRON per Terminal, expressed as `1000000000000000000` base subunits. The successor was paused at this block. A linked observation still describes its recorded association. An application must check transfer restrictions separately.

## How the adapter decides

1. Match chain ID `4663`, the requested mirror, and the runtime code hashes of that mirror and its corresponding base. Unsupported deployments return Unknown. These constants select the code whose semantics were reviewed.
2. Require an ID from 1 through 4444, reciprocal `base.mirror()` and `mirror.base()` links, and `base.UNIT() == 1e18`.
3. For **Missing**, require a successful zero `base.ownerOfId(id)`, a false `base.isHardwired(id)` and the exact `Error("unminted")` revert from `mirror.ownerOf(id)`. For live IDs the owner getters must agree on a nonzero address. The successor also requires `isIdAvailable(id)` to be true for Missing and false for live IDs. The original has no per-ID pool getter.
4. If `base.isHardwired(id)` is exactly true, return Permanent. A hardwired Terminal remains permanent when transferred or when the owner has no liquid tokens.
5. Only for a canonical false flag, require a nonexempt owner and a liquid balance between one unit and the original supply bound of 4,444 units. Return Linked. These checks corroborate the per-ID flag under the verified accounting rules. They cannot establish a link in an arbitrary collection.

The reference uses `STATICCALL` with a 30,000 gas limit per getter. A successful getter must return exactly 32 bytes. The mirror absence check compares the full 100-byte revert and rejects extra or missing bytes. Unexpected failures, conflicts and malformed replies yield `(255, address(0), 0)`. The contract performs no writes and has no administrator.

## Historical evidence

### Terminal #3763 retained through the first hardwire

The [first hardwire transaction](https://robinhoodchain.blockscout.com/tx/0x33c7153fb7d2d5cf6cbf145510a113ae86ff16720ca68ac575cdad9d9e4f47c0) is `0x33c7153fb7d2d5cf6cbf145510a113ae86ff16720ca68ac575cdad9d9e4f47c0`. The original mirror reported the same owner at both blocks, `0x4aC4a33101aBB2AA21167De2b881429B915818a3`.

| Original pair | Block 34692411 | Block 34692412 |
| --- | ---: | ---: |
| Owner balance in QUOTRON | 201.212447535031751415 | 200.212447535031751415 |
| Total supply in QUOTRON | 4,444 | 4,443 |
| Total hardwired Terminals | 0 | 1 |
| Observed state | Linked | Permanent |

The fork test checks the ID, ownership, state and exact changes in balance, supply and hardwire count. It queries each block’s end state.

### Terminal #3837 dissolved, reissued and hardwired

| Block | Event | Observation |
| ---: | --- | --- |
| 34691231 | [TerminalMaterialized](https://robinhoodchain.blockscout.com/tx/0x0ce44383bd2b337856c27f148576fd0f514bb69f741be508e030454c082fe6e2) | Linked |
| 34691345 | [TerminalDissolved](https://robinhoodchain.blockscout.com/tx/0x691ed7bc39971b333ff07dec6a8390bc0493f7ffbb2f058ab20c63ec5e91b1c5) | Missing (254) |
| 34691528 | [TerminalMaterialized](https://robinhoodchain.blockscout.com/tx/0xa17d138b97f9dab1003cca03dc6e0db15a81092d4ed1aa2cd51a44fd0a84ff8d) | Linked, different owner |
| 34707325 | [Hardwired](https://robinhoodchain.blockscout.com/tx/0xe05c4b7cec6ec1407b38ef848bdff35ab74adb7618b29e571f9265025c0f3767) | Permanent |

The [seller regression test](fork/QuotronsFork.t.sol) fixes the seller at block 34691231. At 34691528 the ID is Linked again, but the original seller fails the ownership check. The new owner matches a fresh Linked order until the hardwire at 34707325. A match on both fields still cannot identify a specific issuance if the same owner gets the ID back.

## Deployment identities

[Snapshot block 150815181](https://robinhoodchain.blockscout.com/block/150815181) has hash `0x415355426c5e2ebc80b2590fceb5e785efd356182920f2092f78d3ee13987a3d`. The four runtime hashes below match the contracts’ verified deployed bytecode on Blockscout.

| Contract | Verified address | Runtime code hash |
| --- | --- | --- |
| Original base | [`0x40686524e56AfF0F1446958725dCF6e6dA5381E6`](https://robinhoodchain.blockscout.com/address/0x40686524e56AfF0F1446958725dCF6e6dA5381E6?tab=contract_code) | `0xa521957290986a5b75c3115f2972c5966d17e04d2b71c917cbc4fe9d9eb3d017` |
| Original mirror | [`0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83`](https://robinhoodchain.blockscout.com/address/0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83?tab=contract_code) | `0xe94b31500e5671a5e8723a1f1c3163d6a5e5b31d09c54c5c44f21833c40a3b80` |
| Successor base | [`0x5a86828Efd322bfb16d93cFeD16EE9BC14940D7F`](https://robinhoodchain.blockscout.com/address/0x5a86828Efd322bfb16d93cFeD16EE9BC14940D7F?tab=contract_code) | `0x81f13d24f247932bc4a79b13bcc72d8d69e9bc898ce4ac2c8e95a1e524fa3d63` |
| Successor mirror | [`0x027ACa2794E44f24950D81227DcD516FfBB49d6e`](https://robinhoodchain.blockscout.com/address/0x027ACa2794E44f24950D81227DcD516FfBB49d6e?tab=contract_code) | `0xcf5d07f8521a35b82f16f04feda5801fbfe35e4e9b977394bc6e0a6cf7b7276f` |

## What integrators should avoid assuming

- **Delivery.** In the original base, sending a linked Terminal to an exempt recipient moves the liquid unit and dissolves the Terminal. The successor rejects that transfer. Both can report Linked before the attempt.
- **Approval safety.** The original mirror can retain a per-ID approval across hardwiring or dissolution. A read-only adapter cannot change that behavior.
- **Migration.** An ID can exist on two mirrors at once. This adapter makes no decision about which deployment a community recognizes. Do not combine observations into a cross-chain supply figure, infer beneficial ownership or treat a record on an old mirror as a claim on a new one.
- **Coverage.** [Quotrons on Ink](INK.md) uses separate ownership records and an upgradeable mirror. Only the three documented pairs are supported. The adapter does not trade NFTs or perform redemption.
