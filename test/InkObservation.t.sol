// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {QuotronsActivationAdapter} from "../src/QuotronsActivationAdapter.sol";

interface InkMockVM {
    function mockCall(address callee, bytes calldata data, bytes calldata retdata) external;
    function mockCallRevert(address callee, bytes calldata data, bytes calldata retdata) external;
}

/// @dev Only the fork suite checks deployment identity. These fixtures isolate the Ink reads.
contract InkObservationHarness is QuotronsActivationAdapter {
    function observe(address token, address terminals, uint256 id) external view returns (uint8) {
        return _observeInk(token, terminals, id);
    }
}

contract InkObservationTest {
    InkMockVM private constant vm = InkMockVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant TOKEN = address(0xA001);
    address private constant TERMINALS = address(0xA002);
    address private constant HOLDER = address(0xA003);
    address private constant OTHER = address(0xA004);
    uint256 private constant ID = 3;
    uint256 private constant UNIT = 1e18;
    InkObservationHarness private immutable harness = new InkObservationHarness();

    function setUp() public {
        vm.mockCall(TOKEN, abi.encodeWithSignature("terminals()"), abi.encode(TERMINALS));
        vm.mockCall(TERMINALS, abi.encodeWithSignature("base()"), abi.encode(TOKEN));
        vm.mockCall(TOKEN, abi.encodeWithSignature("UNIT()"), abi.encode(UNIT));
        vm.mockCall(TOKEN, abi.encodeWithSignature("ownerOfId(uint256)", ID), abi.encode(HOLDER));
        vm.mockCall(TERMINALS, abi.encodeWithSignature("ownerOf(uint256)", ID), abi.encode(HOLDER));
        vm.mockCall(TOKEN, abi.encodeWithSignature("isIdAvailable(uint256)", ID), abi.encode(false));
        vm.mockCall(TOKEN, abi.encodeWithSignature("erc721TransferExempt(address)", HOLDER), abi.encode(false));
        _records(false, HOLDER, address(0));
        _balances(2 * UNIT + UNIT / 2, 2);
    }

    function _records(bool flag, address dark, address hardwired) private {
        vm.mockCall(TOKEN, abi.encodeWithSignature("isHardwired(uint256)", ID), abi.encode(flag));
        vm.mockCall(TOKEN, abi.encodeWithSignature("darkOwnerOf(uint256)", ID), abi.encode(dark));
        vm.mockCall(TERMINALS, abi.encodeWithSignature("hardwiredOwnerOf(uint256)", ID), abi.encode(hardwired));
    }

    function _balances(uint256 liquid, uint256 darkCount) private {
        vm.mockCall(TOKEN, abi.encodeWithSignature("balanceOf(address)", HOLDER), abi.encode(liquid));
        vm.mockCall(TOKEN, abi.encodeWithSignature("darkBalanceOf(address)", HOLDER), abi.encode(darkCount));
    }

    function _expect(uint8 state) private view {
        require(harness.observe(TOKEN, TERMINALS, ID) == state, "wrong Ink observation");
    }

    function _pooled() private {
        vm.mockCall(TOKEN, abi.encodeWithSignature("ownerOfId(uint256)", ID), abi.encode(address(0)));
        vm.mockCallRevert(
            TERMINALS,
            abi.encodeWithSignature("ownerOf(uint256)", ID),
            abi.encodeWithSignature("Error(string)", "unminted")
        );
        vm.mockCall(TOKEN, abi.encodeWithSignature("isIdAvailable(uint256)", ID), abi.encode(true));
        _records(false, address(0), address(0));
    }

    function testMissingRequiresBothRecordsEmptyAndFalseFlag() public {
        _pooled();
        _expect(254);
        _records(false, HOLDER, address(0));
        _expect(255);
        _records(false, address(0), HOLDER);
        _expect(255);
        _records(true, address(0), address(0));
        _expect(255);
    }

    function testMissingRequiresSuccessfulPoolRead() public {
        _pooled();
        bytes memory input = abi.encodeWithSignature("isIdAvailable(uint256)", ID);
        vm.mockCall(TOKEN, input, abi.encode(false));
        _expect(255);
        vm.mockCall(TOKEN, input, abi.encode(2));
        _expect(255);
        vm.mockCallRevert(TOKEN, input, abi.encode(true));
        _expect(255);
    }

    function testUnavailableOwnerEvidenceIsUnknownEvenWhenPooled() public {
        _pooled();
        vm.mockCallRevert(TERMINALS, abi.encodeWithSignature("hardwiredOwnerOf(uint256)", ID), abi.encode(address(0)));
        _expect(255);
        _pooled();
        vm.mockCall(TOKEN, abi.encodeWithSignature("darkOwnerOf(uint256)", ID), "");
        _expect(255);
        _pooled();
        vm.mockCallRevert(TERMINALS, abi.encodeWithSignature("ownerOf(uint256)", ID), "");
        _expect(255);
    }

    function testOnlyTheFlaggedRecordMayOwnTheTerminal() public {
        // Both public owner getters agree throughout. Only two of these 18 combinations are valid.
        address[3] memory owners = [address(0), HOLDER, OTHER];
        for (uint256 i; i < owners.length; ++i) {
            for (uint256 j; j < owners.length; ++j) {
                _records(false, owners[i], owners[j]);
                _expect(i == 1 && j == 0 ? 0 : 255);
                _records(true, owners[i], owners[j]);
                _expect(i == 0 && j == 1 ? 2 : 255);
            }
        }
    }

    function testDarkCountTracksWholeUnitsOnly() public {
        _expect(0);
        _balances(2 * UNIT - 1, 2);
        _expect(255);
        _balances(2 * UNIT, 1);
        _expect(255);
        _balances(UNIT - 1, 0);
        _expect(255);
        _balances(UNIT, 1);
        _expect(0);
    }

    function testExemptionAndZeroBalanceAfterHardwire() public {
        vm.mockCall(TOKEN, abi.encodeWithSignature("erc721TransferExempt(address)", HOLDER), abi.encode(true));
        _expect(255);
        _records(true, address(0), HOLDER);
        _balances(0, 0);
        _expect(2);
    }

    function testPooledIdOverridesBothOwnerRecords() public {
        vm.mockCall(TOKEN, abi.encodeWithSignature("isIdAvailable(uint256)", ID), abi.encode(true));
        _expect(255);
        _records(true, address(0), HOLDER);
        _expect(255);
    }

    function testInvalidAvailabilityIsUnknown() public {
        bytes memory input = abi.encodeWithSignature("isIdAvailable(uint256)", ID);
        vm.mockCall(TOKEN, input, abi.encode(2));
        _expect(255);
        vm.mockCallRevert(TOKEN, input, abi.encode(false));
        _expect(255);
    }

    function testNoFallbackToMirrorWhenTerminalsLinkFails() public {
        vm.mockCall(TOKEN, abi.encodeWithSignature("mirror()"), abi.encode(TERMINALS));
        vm.mockCall(TOKEN, abi.encodeWithSignature("terminals()"), abi.encode(OTHER));
        _expect(255);
        vm.mockCallRevert(TOKEN, abi.encodeWithSignature("terminals()"), abi.encode(TERMINALS));
        _expect(255);
    }

    function testTerminalProxyMustReportMatchingBaseAndOwner() public {
        _records(true, address(0), HOLDER);
        vm.mockCall(TERMINALS, abi.encodeWithSignature("base()"), abi.encode(OTHER));
        _expect(255);
        vm.mockCall(TERMINALS, abi.encodeWithSignature("base()"), abi.encode(TOKEN));
        vm.mockCall(TERMINALS, abi.encodeWithSignature("ownerOf(uint256)", ID), abi.encode(OTHER));
        _expect(255);
    }

    function testMissingHardwiredRecordCannotProveLinked() public {
        bytes memory input = abi.encodeWithSignature("hardwiredOwnerOf(uint256)", ID);
        vm.mockCall(TERMINALS, input, "");
        _expect(255);
        vm.mockCallRevert(TERMINALS, input, abi.encode(address(0)));
        _expect(255);
    }

    function testMalformedDarkRecordCannotProvePermanent() public {
        _records(true, address(0), HOLDER);
        bytes memory input = abi.encodeWithSignature("darkOwnerOf(uint256)", ID);
        vm.mockCall(TOKEN, input, new bytes(31));
        _expect(255);
        vm.mockCall(TOKEN, input, new bytes(33));
        _expect(255);
    }

    function testRevertingDarkCountIsUnknown() public {
        vm.mockCallRevert(TOKEN, abi.encodeWithSignature("darkBalanceOf(address)", HOLDER), abi.encode(2));
        _expect(255);
    }
}
