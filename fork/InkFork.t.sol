// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {
    QuotronsActivationAdapter,
    IQuotronsBase,
    IQuotronsMirror,
    IInkQuotrons,
    IInkTerminals
} from "../src/QuotronsActivationAdapter.sol";
import {ActivationReader} from "../src/ActivationReader.sol";
import {IERC165} from "../src/IDualNatureActivationAdapter.sol";
import {ReadInk} from "../script/ReadInk.s.sol";

interface InkForkVM {
    function envOr(string calldata key, string calldata defaultValue) external view returns (string memory);
    function createSelectFork(string calldata url, uint256 number) external returns (uint256);
    function setEvmVersion(string calldata version) external;
    function chainId(uint256 id) external;
    function load(address target, bytes32 slot) external view returns (bytes32);
    function store(address target, bytes32 slot, bytes32 value) external;
    function etch(address target, bytes calldata code) external;
}

interface InkBase is IQuotronsBase, IInkQuotrons {
    function totalSupply() external view returns (uint256);
    function totalHardwired() external view returns (uint256);
}

interface InkNFT is IQuotronsMirror, IInkTerminals, IERC165 {}

/// @dev Each test reads a pinned block. All changes stay on the local Foundry fork.
contract InkForkTest {
    InkForkVM private constant vm = InkForkVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    InkBase private constant TOKEN = InkBase(0xfe858a0Dd13DB45Cc11E89902B44e139865e2012);
    InkNFT private constant NFT = InkNFT(0x69b56842c64bBEAa58A7B7659761059E34147Be1);
    address private constant INITIAL = 0x4F86b0ad3085F96DFF0AF5d180131598D7e096b6;
    address private constant UPGRADED = 0xf75f1947F97683f92Ea1546a1A9424Da09aE07A9;
    bytes32 private constant SLOT = bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1);
    uint256 private constant SNAPSHOT = 65263184;
    QuotronsActivationAdapter private adapter;
    ReadInk private reader;

    function _at(uint256 number) private {
        vm.createSelectFork(vm.envOr("INK_RPC_URL", string("https://rpc-gel.inkonchain.com")), number);
        vm.setEvmVersion("cancun");
        require(block.chainid == 57073 && block.number == number, "wrong archive");
        adapter = new QuotronsActivationAdapter();
        reader = new ReadInk();
    }

    function _check(uint256 id, uint8 expected) private {
        require(
            ActivationReader.read(address(adapter), address(NFT), id, address(TOKEN), 1e18) == expected,
            "bounded consumer"
        );
        (uint8 state, address base, uint256 unit) = adapter.readActivation(address(NFT), id);
        require(state == expected, "observation");
        require(base == (expected >= 254 ? address(0) : address(TOKEN)), "base");
        require(unit == (expected >= 254 ? 0 : 1e18), "unit");
        (uint8 checkedState, address checkedBase, uint256 checkedUnit) = reader.run(id);
        require(checkedState == state && checkedBase == base && checkedUnit == unit, "checked read");
    }

    function testLinkedPermanentAndPooled() public {
        _at(SNAPSHOT);
        require(adapter.supportsInterface(0x357d460c) && !adapter.supportsInterface(0xd6486fa7));
        require(!NFT.supportsInterface(0x357d460c) && !NFT.supportsInterface(0xd6486fa7));
        _check(3, 0);
        _check(3763, 2);
        _check(51, 254);
        require(TOKEN.terminals() == address(NFT) && NFT.base() == address(TOKEN));
        require(!TOKEN.isHardwired(3) && TOKEN.darkOwnerOf(3) == NFT.ownerOf(3));
        require(TOKEN.isHardwired(3763) && NFT.hardwiredOwnerOf(3763) == NFT.ownerOf(3763));
        require(!TOKEN.isHardwired(51) && TOKEN.isIdAvailable(51) && TOKEN.ownerOfId(51) == address(0));
        require(TOKEN.darkOwnerOf(51) == address(0) && NFT.hardwiredOwnerOf(51) == address(0));
        _check(0, 255);
        _check(4445, 255);
    }

    function testHardwireMovesTheOwnerRecordAndBurnsOneUnit() public {
        _at(65225661);
        _check(1343, 0);
        address holder = NFT.ownerOf(1343);
        require(TOKEN.darkOwnerOf(1343) == holder && NFT.hardwiredOwnerOf(1343) == address(0));
        uint256 balance = TOKEN.balanceOf(holder);
        uint256 supply = TOKEN.totalSupply();
        uint256 total = TOKEN.totalHardwired();
        _at(65225662);
        _check(1343, 2);
        require(NFT.ownerOf(1343) == holder && TOKEN.ownerOfId(1343) == holder);
        require(TOKEN.darkOwnerOf(1343) == address(0) && NFT.hardwiredOwnerOf(1343) == holder);
        require(TOKEN.balanceOf(holder) + 1e18 == balance && TOKEN.totalSupply() + 1e18 == supply);
        require(TOKEN.totalHardwired() == total + 1);
    }

    function testSameSellerCannotFillLinkedOrderAfterHardwire() public {
        _at(65225661);
        _check(1343, 0);
        address seller = NFT.ownerOf(1343);
        require(_matches1343(seller, 0), "initial listing");
        require(!_matches1343(address(0xBAD), 0), "wrong seller");
        _at(65225662);
        _check(1343, 2);
        require(NFT.ownerOf(1343) == seller, "owner changed");
        require(!_matches1343(seller, 0), "stale linked listing");
        require(_matches1343(seller, 2), "new permanent listing");
    }

    function _matches1343(address seller, uint8 state) private view returns (bool) {
        return ActivationReader.matchesSellerAndState(
            address(adapter), address(NFT), 1343, address(TOKEN), 1e18, seller, state
        );
    }

    function testBothReviewedImplementations() public {
        _at(61539959);
        require(vm.load(address(NFT), SLOT) == bytes32(uint256(uint160(INITIAL))));
        bytes32 shell = address(NFT).codehash;
        _check(3, 0);
        _check(3763, 2);
        _at(61539960);
        require(vm.load(address(NFT), SLOT) == bytes32(uint256(uint160(UPGRADED))));
        require(address(NFT).codehash == shell, "proxy code changed");
        _check(3, 0);
        _check(3763, 2);
    }

    function testWrongChainOrMirror() public {
        _at(SNAPSHOT);
        _check(3, 0);
        (uint8 state, address base, uint256 unit) =
            adapter.readActivation(0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83, 3);
        require(state == 255 && base == address(0) && unit == 0);
        vm.chainId(4663);
        _check(3, 255);
    }

    function testTokenOrProxyCodeChanged() public {
        _at(SNAPSHOT);
        bytes memory tokenCode = address(TOKEN).code;
        vm.etch(address(TOKEN), hex"00");
        _check(3, 255);
        vm.etch(address(TOKEN), tokenCode);
        _check(3, 0);
        vm.etch(address(NFT), hex"00");
        _check(3763, 255);
    }

    function testUnreviewedImplementationWithSameRuntimeIsUnknownToScript() public {
        _at(SNAPSHOT);
        _check(3, 0);
        // Same answers, different delegate. The proxy shell and callable ABI alone cannot tell.
        address unreviewed = address(0xC001);
        vm.etch(unreviewed, UPGRADED.code);
        vm.store(address(NFT), SLOT, bytes32(uint256(uint160(unreviewed))));
        (uint8 raw,,) = adapter.readActivation(address(NFT), 3);
        require(raw == 0, "view is not a slot check");
        (uint8 state, address base, uint256 unit) = reader.run(3);
        require(state == 255 && base == address(0) && unit == 0);
    }

    function testUnknownImplementationCannotConfirmMissingToScript() public {
        _at(SNAPSHOT);
        _check(51, 254);
        address unreviewed = address(0xC001);
        vm.etch(unreviewed, UPGRADED.code);
        vm.store(address(NFT), SLOT, bytes32(uint256(uint160(unreviewed))));
        (uint8 raw,,) = adapter.readActivation(address(NFT), 51);
        require(raw == 254, "expected compatible proxy response");
        (uint8 state, address base, uint256 unit) = reader.run(51);
        require(state == 255 && base == address(0) && unit == 0);
    }

    function testReviewedAddressWithChangedImplementationCodeIsUnknownToScript() public {
        _at(SNAPSHOT);
        _check(3763, 2);
        // The older code still answers correctly, but is bound to a different address.
        vm.etch(UPGRADED, INITIAL.code);
        (uint8 raw,,) = adapter.readActivation(address(NFT), 3763);
        require(raw == 2, "expected compatible code");
        (uint8 state, address base, uint256 unit) = reader.run(3763);
        require(state == 255 && base == address(0) && unit == 0);
    }
}
