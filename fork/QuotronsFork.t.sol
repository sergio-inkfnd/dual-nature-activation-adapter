// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {
    QuotronsActivationAdapter,
    IQuotronsBase,
    IQuotronsMirror,
    IQuotronsPool
} from "../src/QuotronsActivationAdapter.sol";
import {IERC165} from "../src/IDualNatureActivationAdapter.sol";
import {ActivationReader} from "../src/ActivationReader.sol";

interface IQuotronsTotals is IQuotronsBase {
    function totalSupply() external view returns (uint256);
    function totalHardwired() external view returns (uint256);
}

interface IPausableQuotrons {
    function paused() external view returns (bool);
}

interface ForkVM {
    function createSelectFork(string calldata url, uint256 number) external returns (uint256);
    function envOr(string calldata key, string calldata defaultValue) external view returns (string memory);
    function chainId(uint256 id) external;
    function etch(address target, bytes calldata code) external;
}

/// @dev Opt-in archive reads. All contract creation and test mutations happen on local forks.
contract QuotronsForkTest {
    ForkVM private constant vm = ForkVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant ORIGINAL = 0x40686524e56AfF0F1446958725dCF6e6dA5381E6;
    address private constant MIRROR = 0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83;
    address private constant SUCCESSOR = 0x5a86828Efd322bfb16d93cFeD16EE9BC14940D7F;
    address private constant SECOND = 0x027ACa2794E44f24950D81227DcD516FfBB49d6e;
    uint256 private constant SNAPSHOT = 150815181;
    QuotronsActivationAdapter private adapter;

    function _at(uint256 number) private {
        vm.createSelectFork(vm.envOr("ROBINHOOD_RPC_URL", string("https://robinhood.drpc.org")), number);
        require(block.chainid == 4663 && block.number == number, "wrong archive");
        adapter = new QuotronsActivationAdapter();
    }

    function _check(address mirror, address expectedBase, uint256 id, uint8 expected) private view {
        require(ActivationReader.read(address(adapter), mirror, id, expectedBase, 1e18) == expected, "reader mismatch");
        (uint8 state, address base, uint256 unit) = adapter.readActivation(mirror, id);
        require(state == expected, "wrong observation");
        require(base == (expected >= 254 ? address(0) : expectedBase), "wrong base");
        require(unit == (expected >= 254 ? 0 : 1e18), "wrong unit");
    }

    function testSameIdDifferentPairs() public {
        _at(SNAPSHOT);
        _check(MIRROR, ORIGINAL, 1, 0);
        _check(SECOND, SUCCESSOR, 1, 2);
        _check(MIRROR, ORIGINAL, 3, 0);
        _check(SECOND, SUCCESSOR, 3, 254);
        _check(MIRROR, ORIGINAL, 19, 254);
        _check(SECOND, SUCCESSOR, 19, 0);
        _check(MIRROR, ORIGINAL, 3763, 2);
        _check(SECOND, SUCCESSOR, 3763, 2);
        require(ActivationReader.read(address(adapter), MIRROR, 1, SUCCESSOR, 1e18) == 255, "wrong pair accepted");
    }

    function testPausedPairStillDescribesAssociation() public {
        _at(SNAPSHOT);
        require(IPausableQuotrons(SUCCESSOR).paused(), "expected paused successor");
        _check(SECOND, SUCCESSOR, 19, 0);
        _check(SECOND, SUCCESSOR, 3763, 2);
    }

    function testFirstHardwire() public {
        IQuotronsTotals base = IQuotronsTotals(ORIGINAL);
        _at(34692411);
        _check(MIRROR, ORIGINAL, 3763, 0);
        address holder = IQuotronsMirror(MIRROR).ownerOf(3763);
        uint256 beforeBalance = base.balanceOf(holder);
        uint256 beforeSupply = base.totalSupply();
        require(base.totalHardwired() == 0, "already hardwired");
        _at(34692412);
        _check(MIRROR, ORIGINAL, 3763, 2);
        require(IQuotronsMirror(MIRROR).ownerOf(3763) == holder, "owner changed");
        require(base.balanceOf(holder) + 1e18 == beforeBalance, "balance delta");
        require(base.totalSupply() + 1e18 == beforeSupply, "supply delta");
        require(base.totalHardwired() == 1, "hardwire count");
    }

    function _at3837(uint256 number, uint8 state) private returns (address) {
        _at(number);
        _check(MIRROR, ORIGINAL, 3837, state);
        return IQuotronsBase(ORIGINAL).ownerOfId(3837);
    }

    function _matches3837(address seller, uint8 state) private view returns (bool) {
        return ActivationReader.matchesSellerAndState(address(adapter), MIRROR, 3837, ORIGINAL, 1e18, seller, state);
    }

    function testDissolutionRedrawAndHardwire() public {
        address first = _at3837(34691231, 0);
        require(_at3837(34691345, 254) == address(0), "not dissolved");
        require(!IQuotronsBase(ORIGINAL).isHardwired(3837), "unexpected flag");
        require(_at3837(34691528, 0) != first, "expected different holder");
        _at3837(34707325, 2);
    }

    function testReissuedLinkedIdRejectsOriginalSeller() public {
        address first = _at3837(34691231, 0);
        require(_matches3837(first, 0), "initial listing");
        _at3837(34691345, 254);
        require(!_matches3837(first, 0), "missing ID matched");

        // The ID and state match the old listing again, but the seller changed.
        address second = _at3837(34691528, 0);
        require(second != first && !_matches3837(first, 0), "stale seller matched");
        require(_matches3837(second, 0), "new seller rejected");

        require(_at3837(34707325, 2) == second, "seller changed during hardwire");
        require(!_matches3837(second, 0), "stale state matched");
        require(_matches3837(second, 2), "permanent state rejected");
    }

    function testFalseFlagIsInsufficient() public {
        _at(SNAPSHOT);
        IQuotronsBase base = IQuotronsBase(ORIGINAL);
        require(!base.isHardwired(1) && !base.isHardwired(19), "expected both flags false");
        require(base.ownerOfId(1) != address(0) && base.ownerOfId(19) == address(0), "liveness");
        _check(MIRROR, ORIGINAL, 1, 0);
        _check(MIRROR, ORIGINAL, 19, 254);
    }

    function testMissingNeedsARecognizedPairAndAnInRangeId() public {
        _at(SNAPSHOT);
        require(IQuotronsPool(SUCCESSOR).isIdAvailable(3));
        _check(SECOND, SUCCESSOR, 3, 254);
        _check(SECOND, SUCCESSOR, 0, 255);
        _check(MIRROR, ORIGINAL, 4445, 255);
        vm.etch(SECOND, hex"00");
        _check(SECOND, SUCCESSOR, 3, 255);
    }

    function testDiscoveryBelongsToAdapterOnly() public {
        _at(SNAPSHOT);
        require(!IERC165(MIRROR).supportsInterface(0xd6486fa7));
        require(!IERC165(SECOND).supportsInterface(0xd6486fa7));
        require(!IERC165(MIRROR).supportsInterface(0x357d460c));
        require(!IERC165(SECOND).supportsInterface(0x357d460c));
        require(adapter.supportsInterface(0x357d460c));
        require(!adapter.supportsInterface(0xd6486fa7));
    }

    function testWrongChainAndChangedCode() public {
        _at(SNAPSHOT);
        _check(MIRROR, ORIGINAL, 1, 0);
        vm.chainId(1);
        _check(MIRROR, ORIGINAL, 1, 255);
        vm.chainId(4663);
        vm.etch(MIRROR, hex"00");
        _check(MIRROR, ORIGINAL, 1, 255);
        vm.etch(SUCCESSOR, hex"00");
        _check(SECOND, SUCCESSOR, 1, 255);
    }
}
