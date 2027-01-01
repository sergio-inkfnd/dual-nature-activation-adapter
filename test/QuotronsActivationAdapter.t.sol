// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {IDualNatureActivationAdapter} from "../src/IDualNatureActivationAdapter.sol";
import {
    IQuotronsBase,
    IQuotronsMirror,
    IQuotronsPool,
    QuotronsActivationAdapter
} from "../src/QuotronsActivationAdapter.sol";

interface MockVM {
    function mockCall(address callee, bytes calldata data, bytes calldata retdata) external;
    function mockCallRevert(address callee, bytes calldata data, bytes calldata retdata) external;
    function chainId(uint256 chain) external;
}

/// @dev Exposes only the interpretation step for synthetic calls. The fork suite
/// exercises readActivation on the unmodified adapter with real code identities.
contract ObservationHarness is QuotronsActivationAdapter {
    function observe(address base, address mirror, uint256 id) external view returns (uint8) {
        return _observe(base, mirror, id);
    }
}

contract QuotronsActivationTest {
    MockVM private constant vm = MockVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant BASE = address(0xB001);
    address private constant MIRROR = address(0xB002);
    address private constant HOLDER = address(0xB003);
    uint256 private constant ID = 3763;
    uint256 private constant UNIT = 1e18;
    ObservationHarness private immutable harness = new ObservationHarness();
    QuotronsActivationAdapter private immutable adapter = new QuotronsActivationAdapter();

    function setUp() public {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.mirror, ()), abi.encode(MIRROR));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.base, ()), abi.encode(BASE));
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.UNIT, ()), abi.encode(UNIT));
        _owner(HOLDER);
        _flag(0);
        _balances(false, UNIT);
    }

    function _owner(address holder) private {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.ownerOfId, (ID)), abi.encode(holder));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.ownerOf, (ID)), abi.encode(holder));
    }

    function _flag(uint256 raw) private {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.isHardwired, (ID)), abi.encode(raw));
    }

    function _absent() private {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.ownerOfId, (ID)), abi.encode(address(0)));
        vm.mockCallRevert(
            MIRROR, abi.encodeCall(IQuotronsMirror.ownerOf, (ID)), abi.encodeWithSignature("Error(string)", "unminted")
        );
    }

    function _balances(bool exempt, uint256 balance) private {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.erc721TransferExempt, (HOLDER)), abi.encode(exempt));
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.balanceOf, (HOLDER)), abi.encode(balance));
    }

    function _expect(uint8 expected) private view {
        require(harness.observe(BASE, MIRROR, ID) == expected, "unexpected state");
    }

    function _unknown(address collection) private view {
        (uint8 state, address base, uint256 unit) = adapter.readActivation(collection, ID);
        require(state == 255 && base == address(0) && unit == 0, "expected canonical unknown");
    }

    function testInterfaceIdentityAndDiscovery() public view {
        require(type(IDualNatureActivationAdapter).interfaceId == 0x357d460c);
        require(adapter.supportsInterface{gas: 30000}(0x01ffc9a7));
        require(adapter.supportsInterface{gas: 30000}(0x357d460c));
        require(!adapter.supportsInterface(0xffffffff));
        require(!adapter.supportsInterface(0xd6486fa7)); // Native activation mirror
        require(!adapter.supportsInterface(0x4e47559d)); // Checked transfer
        require(!adapter.supportsInterface(0x80ac58cd)); // ERC-721
    }

    function testLookalikeAndMissingDeploymentAreUnknown() public {
        vm.chainId(4663);
        _expect(0);
        _unknown(MIRROR);
        _unknown(address(0));
        _unknown(0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83);
        _unknown(0x027ACa2794E44f24950D81227DcD516FfBB49d6e);
    }

    function testHardwireRemovesBalanceRequirement() public {
        _expect(0);
        _flag(1);
        _balances(true, 0);
        _expect(2);
        _owner(address(0xABC));
        _expect(2);
    }

    function testTwoZeroOwnerResponsesDoNotProveAbsence() public {
        _owner(address(0));
        _expect(255);
        _flag(1);
        _expect(255);
    }

    function testDissolvedAndRedrawnIdIsReread() public {
        _expect(0);
        _absent();
        _expect(254);
        _owner(HOLDER);
        _expect(0);
    }

    function testMissingNeedsExactUnmintedRevert() public {
        _absent();
        _expect(254);
        bytes memory input = abi.encodeCall(IQuotronsMirror.ownerOf, (ID));
        bytes memory reason = abi.encodeWithSignature("Error(string)", "unminted");
        vm.mockCall(MIRROR, input, abi.encode(HOLDER));
        _expect(255);
        vm.mockCall(MIRROR, input, reason);
        _expect(255);
        vm.mockCallRevert(MIRROR, input, "");
        _expect(255);
        vm.mockCallRevert(MIRROR, input, abi.encodeWithSignature("Error(string)", "unusable"));
        _expect(255);
        vm.mockCallRevert(MIRROR, input, bytes.concat(reason, hex"00"));
        _expect(255);
    }

    function testUnmintedAloneDoesNotProveAbsence() public {
        _absent();
        bytes memory input = abi.encodeCall(IQuotronsBase.ownerOfId, (ID));
        vm.mockCall(BASE, input, abi.encode(HOLDER));
        _expect(255);
        vm.mockCall(BASE, input, new bytes(31));
        _expect(255);
        vm.mockCall(BASE, input, new bytes(33));
        _expect(255);
        vm.mockCallRevert(BASE, input, abi.encode(address(0)));
        _expect(255);
    }

    function testMissingNeedsFalseFlagAndVerifiedUnit() public {
        _absent();
        _flag(1);
        _expect(255);
        _flag(2);
        _expect(255);
        vm.mockCallRevert(BASE, abi.encodeCall(IQuotronsBase.isHardwired, (ID)), abi.encode(false));
        _expect(255);
        _flag(0);
        _expect(254);
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.UNIT, ()), abi.encode(42));
        _expect(255);
    }

    function testSuccessorRequiresPoolAgreementForBothAbsentAndLiveIds() public {
        address successor = 0x5a86828Efd322bfb16d93cFeD16EE9BC14940D7F;
        _absent();
        vm.mockCall(successor, abi.encodeCall(IQuotronsBase.mirror, ()), abi.encode(MIRROR));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.base, ()), abi.encode(successor));
        vm.mockCall(successor, abi.encodeCall(IQuotronsBase.UNIT, ()), abi.encode(UNIT));
        vm.mockCall(successor, abi.encodeCall(IQuotronsBase.ownerOfId, (ID)), abi.encode(address(0)));
        vm.mockCall(successor, abi.encodeCall(IQuotronsBase.isHardwired, (ID)), abi.encode(false));
        bytes memory pool = abi.encodeCall(IQuotronsPool.isIdAvailable, (ID));
        vm.mockCallRevert(successor, pool, abi.encode(true));
        require(harness.observe(successor, MIRROR, ID) == 255);
        vm.mockCall(successor, pool, abi.encode(false));
        require(harness.observe(successor, MIRROR, ID) == 255);
        vm.mockCall(successor, pool, abi.encode(true));
        require(harness.observe(successor, MIRROR, ID) == 254);
        vm.mockCall(successor, abi.encodeCall(IQuotronsBase.ownerOfId, (ID)), abi.encode(HOLDER));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.ownerOf, (ID)), abi.encode(HOLDER));
        vm.mockCall(successor, abi.encodeCall(IQuotronsBase.isHardwired, (ID)), abi.encode(true));
        require(harness.observe(successor, MIRROR, ID) == 255);
        vm.mockCall(successor, pool, abi.encode(false));
        require(harness.observe(successor, MIRROR, ID) == 2);
    }

    function testMissingAndDisagreeingMirrorOwners() public {
        bytes memory input = abi.encodeCall(IQuotronsMirror.ownerOf, (ID));
        vm.mockCall(MIRROR, input, abi.encode(address(0xABC)));
        _expect(255);
        _flag(1);
        vm.mockCallRevert(MIRROR, input, abi.encode(HOLDER));
        _expect(255);
    }

    function testDirtyOwnerIsNotTruncated() public {
        uint256 dirty = (uint256(1) << 160) | uint160(HOLDER);
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.ownerOfId, (ID)), abi.encode(dirty));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.ownerOf, (ID)), abi.encode(dirty));
        _flag(1);
        _expect(255);
    }

    function testBothLinksRequired() public {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.mirror, ()), abi.encode(address(0xABC)));
        _expect(255);
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.mirror, ()), abi.encode(MIRROR));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.base, ()), abi.encode(address(0xABC)));
        _expect(255);
    }

    function testUnexpectedUnitInvalidatesBothStates() public {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.UNIT, ()), abi.encode(1));
        _expect(255);
        _flag(1);
        _expect(255);
    }

    function testInsufficientOrInconsistentBalance() public {
        _balances(false, UNIT - 1);
        _expect(255);
        _balances(false, 4444 * UNIT + 1);
        _expect(255);
        _balances(true, UNIT);
        _expect(255);
        _balances(false, UNIT + 1);
        _expect(0);
    }

    function testMalformedOrRevertingFlagIsNeverLinked() public {
        bytes memory input = abi.encodeCall(IQuotronsBase.isHardwired, (ID));
        vm.mockCall(BASE, input, "");
        _expect(255);
        vm.mockCall(BASE, input, new bytes(31));
        _expect(255);
        vm.mockCall(BASE, input, bytes.concat(abi.encode(true), hex"00"));
        _expect(255);
        vm.mockCallRevert(BASE, input, abi.encode(false));
        _expect(255);
    }

    function testInvalidBalanceAndExemptionReads() public {
        vm.mockCallRevert(BASE, abi.encodeCall(IQuotronsBase.balanceOf, (HOLDER)), abi.encode(UNIT));
        _expect(255);
        _balances(false, UNIT);
        _expect(0);
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.erc721TransferExempt, (HOLDER)), abi.encode(2));
        _expect(255);
    }

    function testFuzzOnlyCanonicalFlags(uint256 word) public {
        _flag(word);
        _expect(word == 0 ? 0 : word == 1 ? 2 : 255);
    }

    function testFuzzIdBounds(uint256 raw) public {
        uint256 id = raw % 4446;
        _checkId(id);
    }

    function testBoundaryIds() public {
        _checkId(0);
        _checkId(1);
        _checkId(4444);
        _checkId(4445);
        _checkId(type(uint256).max);
    }

    function _checkId(uint256 id) private {
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.ownerOfId, (id)), abi.encode(HOLDER));
        vm.mockCall(MIRROR, abi.encodeCall(IQuotronsMirror.ownerOf, (id)), abi.encode(HOLDER));
        vm.mockCall(BASE, abi.encodeCall(IQuotronsBase.isHardwired, (id)), abi.encode(1));
        require(harness.observe(BASE, MIRROR, id) == (id == 0 || id > 4444 ? 255 : 2));
    }
}
