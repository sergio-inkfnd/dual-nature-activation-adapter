// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {ActivationReader} from "../src/ActivationReader.sol";
import {IDualNatureActivationAdapter} from "../src/IDualNatureActivationAdapter.sol";

interface SellerCheckVM {
    function mockCall(address target, bytes calldata input, bytes calldata output) external;
    function mockCallRevert(address target, bytes calldata input, bytes calldata output) external;
}

contract SellerCheckTest {
    SellerCheckVM private constant vm = SellerCheckVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant ADAPTER = address(0xA001);
    address private constant MIRROR = address(0xA002);
    address private constant BASE = address(0xA003);
    address private constant SELLER = address(0xA100);
    uint256 private constant ID = 3837;
    uint256 private constant UNIT = 1e18;

    function _ownerQuery() private pure returns (bytes memory) {
        return abi.encodeWithSignature("ownerOf(uint256)", ID);
    }

    function _observation(uint8 state, address base, uint256 unit) private {
        bytes memory query = abi.encodeCall(IDualNatureActivationAdapter.readActivation, (MIRROR, ID));
        vm.mockCall(ADAPTER, query, abi.encode(state, base, unit));
    }

    function _matches(address seller, uint8 state) private view returns (bool) {
        return ActivationReader.matchesSellerAndState(ADAPTER, MIRROR, ID, BASE, UNIT, seller, state);
    }

    function setUp() public {
        vm.mockCall(MIRROR, _ownerQuery(), abi.encode(SELLER));
        _observation(0, BASE, UNIT);
    }

    function testSellerAndLiveStateMustBothMatch() public {
        for (uint8 state = 0; state <= 2; ++state) {
            _observation(state, BASE, UNIT);
            require(_matches(SELLER, state));
            require(!_matches(address(0xBEEF), state));
            require(!_matches(SELLER, (state + 1) % 3));
        }
    }

    function testZeroSellerOrZeroOwnerNeverMatches() public {
        require(!_matches(address(0), 0));
        vm.mockCall(MIRROR, _ownerQuery(), abi.encode(address(0)));
        require(!_matches(SELLER, 0));
        require(!_matches(address(0), 0));
    }

    function testOwnerRevertCannotSupplySeller() public {
        vm.mockCallRevert(MIRROR, _ownerQuery(), abi.encode(SELLER));
        require(!_matches(SELLER, 0));
    }

    function testOwnerRequiresExactlyOneCanonicalWord() public {
        bytes memory query = _ownerQuery();
        vm.mockCall(MIRROR, query, "");
        require(!_matches(SELLER, 0));
        // Omitting the seller's trailing zero would pass a zero-padded comparison.
        vm.mockCall(MIRROR, query, abi.encodePacked(bytes30(0), hex"a1"));
        require(!_matches(SELLER, 0));
        vm.mockCall(MIRROR, query, bytes.concat(abi.encode(SELLER), hex"00"));
        require(!_matches(SELLER, 0));
        vm.mockCall(MIRROR, query, abi.encode((uint256(1) << 160) | uint160(SELLER)));
        require(!_matches(SELLER, 0));
    }

    function testMatchingSellerCannotOverrideMissingUnknownOrReservedState() public {
        _observation(254, address(0), 0);
        require(!_matches(SELLER, 0) && !_matches(SELLER, 254));
        _observation(255, address(0), 0);
        require(!_matches(SELLER, 0) && !_matches(SELLER, 255));
        _observation(3, BASE, UNIT);
        require(!_matches(SELLER, 0) && !_matches(SELLER, 3));
    }

    function testMatchingSellerCannotOverrideInvalidPairTerms() public view {
        require(!ActivationReader.matchesSellerAndState(ADAPTER, MIRROR, ID, address(0), UNIT, SELLER, 0));
        require(!ActivationReader.matchesSellerAndState(ADAPTER, MIRROR, ID, BASE, 0, SELLER, 0));
        require(!ActivationReader.matchesSellerAndState(ADAPTER, MIRROR, ID, address(1), UNIT, SELLER, 0));
        require(!ActivationReader.matchesSellerAndState(ADAPTER, MIRROR, ID, BASE, UNIT + 1, SELLER, 0));
    }
}
