# Reading activation state on legacy dual nature pairs

**Companion interface for review** · Sergio ([@sergio-inkfnd](https://github.com/sergio-inkfnd)) · Updated 1 January 2027

On the original Quotrons deployment, Terminal **#3837** disappeared from one wallet and later reappeared in another. While it was gone, `isHardwired(3837)` still returned `false`. A wallet that equates `false` with a linked token would have displayed backing for an NFT that did not exist.

This read-only adapter takes an ERC-721 collection and an ID. For a live NFT it reports the activation state, fungible contract and size of one unit. Following [Zealynx’s suggestion](https://ethereum-magicians.org/t/activation-for-dual-nature-token-pairs/31059/8), it distinguishes a confirmed missing ID from a lookup that could not establish the state.

```solidity
function readActivation(address mirror, uint256 tokenId)
    external view returns (uint8 state, address base, uint256 unit);
```

| Code | Observation | What a wallet can display |
| ---: | --- | --- |
| 0 | Linked | One unit is associated with this NFT and already in the liquid balance. |
| 1 | Redeemable | The current owner has a right to burn this NFT for one unit. |
| 2 | Permanent | This NFT carries no right to recover the unit. |
| 254 | Missing | No NFT exists at this ID at the queried block. It may be issued again. |
| 255 | Unknown | Activation state unavailable. |

**Both 254 and 255 block state-dependent trades.** Both carry a zero base address and zero unit. Hide token amounts and redemption actions for either result. The [example reader](src/ActivationReader.sol) accepts a state match only for codes 0 through 2.

For a live state, `unit` is the pair’s fixed conversion size. **A permanent NFT has zero redeemable tokens even when the unit is positive.** Quotrons supports permanent activation only. It never produces code 1.

### Checking a listing

As [Zealynx pointed out](https://ethereum-magicians.org/t/activation-for-dual-nature-token-pairs/31059/10), #3837 was Linked both before and after reissue. A marketplace checking only the ID and state would miss the change of owner.

The [example reader](src/ActivationReader.sol) now checks the expected seller and state together. Take both from the authorized order. Use the same seller as the transfer source, with no intervening action that could change either condition.

```solidity
require(ActivationReader.matchesSellerAndState(
    adapter, mirror, tokenId, expectedBase, expectedUnit, expectedSeller, expectedState
));
```

This check cannot distinguish a reissue to the same owner in the same state. If the buyer requires a specific issuance, verify that separately or reject the sale. See the [settlement rules](SPEC.md#checking-the-seller-at-settlement) and [local payment and transfer tests](test/SellerSettlement.t.sol). The public adapter interface is unchanged.

### Quotrons on Ink

On Ink, the token records linked Terminals and the upgradeable Terminals contract records permanent ones. The [Ink fork tests](fork/InkFork.t.sol) follow **#1343** through a hardwire. The owner kept the same NFT, its ownership record moved to Terminals and one QUOTRON burned.

**Use the [checked Ink reader](script/ReadInk.s.sol) for an Ink lookup.** The adapter checks the token and proxy bytecode. The reader also verifies the active implementation address and bytecode at the same block. A new implementation needs review even if the proxy address stays the same.

```sh
forge script script/ReadInk.s.sol:ReadInk --sig 'run(uint256)' 3 --fork-url https://rpc-gel.inkonchain.com --fork-block-number 65263184
```

At this block, #3 is Linked, #3763 is Permanent and #51 is Missing. Set the ID in the command to `51` to reproduce `(254, address(0), 0)`. [See the deployment addresses, upgrade and hardwire evidence](INK.md).

### Quotrons on Robinhood Chain

The [archive tests](fork/QuotronsFork.t.sol) evaluate the adapter locally against historical Robinhood Chain state.

- **#3763** stayed with the same owner as the first hardwire reduced both the owner’s token balance and the total supply by one QUOTRON.
- **#3837** moved through `Linked → Missing → Linked → Permanent`. It had a different owner after reissue.
- **#1** returned `Linked` on the original mirror and `Permanent` on its successor at the same block. The collection address belongs in every lookup.

[See the block numbers, contracts, transactions and expected results](QUOTRONS.md).

### Review questions

1. What evidence can other legacy pairs provide to prove that an ID is currently missing?
2. Does returning the base and unit alongside the state give integrators enough context to reject a mismatched collection configuration?
3. Is the distinction between current association and successful delivery clear enough for marketplaces? The original Quotrons contract can dissolve a linked Terminal when the recipient is exempt.

### Review guide

| File | What to inspect |
| --- | --- |
| [Companion specification](SPEC.md) | Required behavior, discovery, failure handling and limits |
| [Solidity interface](src/IDualNatureActivationAdapter.sol) · [JSON ABI](abi/IDualNatureActivationAdapter.json) | The external API and ERC-165 identifier |
| [Quotrons reference adapter](src/QuotronsActivationAdapter.sol) | Deployment selection, ownership and hardwire checks |
| [Example consumer](src/ActivationReader.sol) | Verify the seller, state and denomination against the expected terms |
| [Seller checks](test/SellerCheck.t.sol) · [Settlement tests](test/SellerSettlement.t.sol) | Malformed owner responses, stale listings and atomic payment and delivery |
| [Adapter tests](test/QuotronsActivationAdapter.t.sol) · [Reader tests](test/ActivationReader.t.sol) | Synthetic data, ID boundaries, malformed responses and fuzz tests |
| [Ink fixtures](test/InkObservation.t.sol) · [Ink forks](fork/InkFork.t.sol) | Split ownership, pooled IDs, hardwiring and proxy upgrades across five historical blocks |
| [Robinhood Chain forks](fork/QuotronsFork.t.sol) | Two deployments and seven historical blocks |

### Reproduce the results

Run these commands in this directory with [Foundry](https://getfoundry.sh/) installed. No packages, wallet or signing key are required. The default suite uses local fixtures. Foundry may download the Solidity compiler on first use.

```sh
forge test --isolate --fuzz-runs 1024
```

For the separate archive suite, use this command in Bash or Zsh.

```sh
FOUNDRY_PROFILE=fork forge test --threads 1 --isolate -vv
```

In PowerShell, use the following commands.

```powershell
$previousProfile = $env:FOUNDRY_PROFILE
try {
    $env:FOUNDRY_PROFILE = "fork"
    forge test --threads 1 --isolate -vv
} finally {
    $env:FOUNDRY_PROFILE = $previousProfile
}
```

The fork tests run in a local EVM and broadcast nothing. Each network needs an archive endpoint. To test just one network, append its filter to the fork command.

| Network | Default archive | Environment override | Filter |
| --- | --- | --- | --- |
| Ink (57073) | `https://rpc-gel.inkonchain.com` | `INK_RPC_URL` | `--match-contract InkForkTest` |
| Robinhood Chain (4663) | `https://robinhood.drpc.org` | `ROBINHOOD_RPC_URL` | `--match-contract QuotronsForkTest` |

**Verified with Foundry 1.7.1** on Solidity 0.8.20 and 0.8.26. Each compiler passed 56 local tests, 9 Ink fork tests and 9 Robinhood Chain fork tests. Each of the three fuzz tests ran 1,024 inputs. The default compiler is 0.8.26. Append `--use 0.8.20` to either test command for the other compiler.

This is an independent discussion draft alongside [ethereum/ERCs#2459](https://github.com/ethereum/ERCs/pull/2459). It introduces no registry or changes to the core proposal. The sample adapter is undeployed and unaudited.
