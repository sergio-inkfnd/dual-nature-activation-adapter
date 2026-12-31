# Reading activation state on legacy dual nature pairs

**Companion interface for review** · Sergio ([@sergio-inkfnd](https://github.com/sergio-inkfnd)) · 31 December 2026

On the original Quotrons deployment, Terminal **#3837** disappeared from one wallet and later reappeared in another. While it was gone, `isHardwired(3837)` still returned `false`. A wallet that equates `false` with a linked token would have displayed backing for an NFT that did not exist.

This draft addresses [Zealynx’s question](https://ethereum-magicians.org/t/activation-for-dual-nature-token-pairs/31059/6) with a read-only adapter. Its single query takes an ERC-721 collection and an ID. It returns the observed state, the fungible contract and the size of one unit. If the evidence is insufficient, the answer is explicitly **Unknown**.

```solidity
function readActivation(address mirror, uint256 tokenId)
    external view returns (uint8 state, address base, uint256 unit);
```

| Code | Observation | What a wallet can display |
| ---: | --- | --- |
| 0 | Linked | One unit is associated with this NFT and already in the liquid balance. |
| 1 | Redeemable | The current owner has a right to burn this NFT for one unit. |
| 2 | Permanent | This NFT carries no right to recover the unit. |
| 255 | Unknown | Activation state unavailable. Suppress token amounts and redemption actions. |

For a known state, `unit` is the pair’s fixed conversion size. **A permanent NFT has zero redeemable tokens even when the unit is positive.** Quotrons supports permanent activation only. It never produces code 1.

### What the replay shows

The [archive tests](fork/QuotronsFork.t.sol) evaluate the adapter locally against historical Robinhood Chain state.

- **#3763** stayed with the same owner as the first hardwire reduced both the owner’s token balance and the total supply by one QUOTRON.
- **#3837** moved through `Linked → Unknown → Linked → Permanent`. It had a different owner after reissue.
- **#1** returned `Linked` on the original mirror and `Permanent` on its successor at the same block. The collection address belongs in every lookup.

[See the block numbers, contracts, transactions and expected results](QUOTRONS.md).

### Review questions

1. Is a single `Unknown` result enough for wallets, or do they need to distinguish a proven absent ID from unavailable evidence?
2. Does returning the base and unit alongside the state give integrators enough context to reject a mismatched collection configuration?
3. Is the distinction between current association and successful delivery clear enough for marketplaces? The original Quotrons contract can dissolve a linked Terminal when the recipient is exempt.

### Review guide

| File | What to inspect |
| --- | --- |
| [Companion specification](SPEC.md) | Required behavior, discovery, failure handling and limits |
| [Solidity interface](src/IDualNatureActivationAdapter.sol) · [JSON ABI](abi/IDualNatureActivationAdapter.json) | The external API and ERC-165 identifier |
| [Quotrons reference adapter](src/QuotronsActivationAdapter.sol) | Deployment selection, ownership and hardwire checks |
| [Example consumer](src/ActivationReader.sol) | Exact response validation against independently expected values |
| [Adapter tests](test/QuotronsActivationAdapter.t.sol) · [Reader tests](test/ActivationReader.t.sol) | Synthetic data, ID boundaries, malformed responses and fuzz tests |
| [Fork tests](fork/QuotronsFork.t.sol) | Two deployments and seven historical blocks |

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

The fork suite reads historical blocks from `https://robinhood.drpc.org` by default. Set `ROBINHOOD_RPC_URL` to another chain 4663 archive endpoint if needed. A pruned endpoint may serve current data but fail on these blocks. The tests run in a local EVM and broadcast nothing.

**Verified with Foundry 1.7.1** on Solidity 0.8.20 and 0.8.26. Each compiler passed 23 local tests and 7 fork tests. Each of the three fuzz tests ran 1,024 inputs. The default compiler is 0.8.26. Append `--use 0.8.20` to either test command for the other compiler.

This is an independent discussion draft alongside [ethereum/ERCs#2459](https://github.com/ethereum/ERCs/pull/2459). It introduces no registry or changes to the core proposal. The sample adapter is undeployed and unaudited.
