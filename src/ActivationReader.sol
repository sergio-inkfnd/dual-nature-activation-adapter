// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {IDualNatureActivationAdapter} from "./IDualNatureActivationAdapter.sol";

interface IActivationOwner {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @notice Example consumer for an adapter already vetted for this chain and mirror.
/// @dev Check ERC-165 separately. Source the expected base and unit independently.
library ActivationReader {
    uint8 internal constant MISSING = 254;
    uint8 internal constant UNKNOWN = 255;

    /// @notice Only a live state can match a requested activation state.
    /// @dev A match alone cannot guarantee delivery or authorize settlement.
    function matches(uint8 observed, uint8 expected) internal pure returns (bool) {
        return observed <= 2 && observed == expected;
    }

    /// @notice Compare the seller and live state with independently authorized order terms.
    /// @dev Check immediately before transfer and use expectedSeller as the transfer source.
    ///      This cannot identify a later issuance to the same owner or guarantee delivery.
    function matchesSellerAndState(
        address adapter,
        address mirror,
        uint256 tokenId,
        address expectedBase,
        uint256 expectedUnit,
        address expectedSeller,
        uint8 expectedState
    ) internal view returns (bool) {
        if (expectedSeller == address(0) || expectedState > 2) return false;
        uint8 observed = read(adapter, mirror, tokenId, expectedBase, expectedUnit);
        if (!matches(observed, expectedState)) return false;

        bytes memory input = abi.encodeCall(IActivationOwner.ownerOf, (tokenId));
        uint256 owner;
        bool ok;
        assembly ("memory-safe") {
            ok := staticcall(50000, mirror, add(input, 32), mload(input), 0, 32)
            ok := and(ok, eq(returndatasize(), 32))
            owner := mload(0)
        }
        // Compare the entire return word so nonzero padding cannot impersonate the seller.
        return ok && owner == uint160(expectedSeller);
    }

    /// @dev This example budgets 150,000 gas for the adapter. Leave enough gas
    ///      in the caller to handle failure. This limit is local integration policy.
    function read(address adapter, address mirror, uint256 tokenId, address expectedBase, uint256 expectedUnit)
        internal
        view
        returns (uint8)
    {
        if (adapter == address(0) || mirror == address(0) || expectedBase == address(0) || expectedUnit == 0) {
            return UNKNOWN;
        }

        bytes memory input = abi.encodeCall(IDualNatureActivationAdapter.readActivation, (mirror, tokenId));
        uint256[3] memory words;
        bool ok;
        assembly ("memory-safe") {
            // Copy at most three words, even for oversized return or revert data.
            ok := staticcall(150000, adapter, add(input, 32), mload(input), words, 96)
            ok := and(ok, eq(returndatasize(), 96))
        }
        if (!ok) return UNKNOWN;
        // Missing carries no denomination. Compare full words before narrowing.
        if (words[0] == MISSING) return words[1] == 0 && words[2] == 0 ? MISSING : UNKNOWN;
        if (words[0] > 2 || words[1] != uint160(expectedBase) || words[2] != expectedUnit) {
            return UNKNOWN;
        }
        return uint8(words[0]);
    }
}
