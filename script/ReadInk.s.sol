// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {QuotronsActivationAdapter} from "../src/QuotronsActivationAdapter.sol";

interface InkReadVM {
    function load(address target, bytes32 slot) external view returns (bytes32);
    function setEvmVersion(string calldata version) external;
}

/// @notice Foundry-only read on an Ink fork. Never broadcasts transactions.
/// @dev The slot read requires RPC access through Foundry. An onchain contract
/// cannot read another contract's storage with this cheatcode.
contract ReadInk {
    InkReadVM private constant vm = InkReadVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant TERMINALS = 0x69b56842c64bBEAa58A7B7659761059E34147Be1;
    bytes32 private constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
    address private constant INITIAL = 0x4F86b0ad3085F96DFF0AF5d180131598D7e096b6;
    address private constant WALLET_SUPPORT = 0xf75f1947F97683f92Ea1546a1A9424Da09aE07A9;

    function run(uint256 tokenId) external returns (uint8 state, address base, uint256 unit) {
        // Terminals uses TLOAD. Keep the adapter itself compilable with Solidity 0.8.20.
        vm.setEvmVersion("cancun");
        if (block.chainid != 57073 || !_knownImplementation()) return (255, address(0), 0);
        return new QuotronsActivationAdapter().readActivation(TERMINALS, tokenId);
    }

    function _knownImplementation() private view returns (bool) {
        bytes32 slot = vm.load(TERMINALS, IMPLEMENTATION_SLOT);
        if (slot == bytes32(uint256(uint160(WALLET_SUPPORT)))) {
            return WALLET_SUPPORT.codehash == 0xb79a690287c34a7b8e7a0e313e968ec82fafb5400bc5520d71e4c90cfb4eb0d8;
        }
        if (slot == bytes32(uint256(uint160(INITIAL)))) {
            return INITIAL.codehash == 0x6708165332467104891dfad98e3ccc02599cb8d7c291f853bc68dc76982abd60;
        }
        return false;
    }
}
