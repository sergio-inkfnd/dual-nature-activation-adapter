// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {IDualNatureActivationAdapter, IERC165} from "./IDualNatureActivationAdapter.sol";

interface IQuotronsBase {
    function mirror() external view returns (address);
    function UNIT() external view returns (uint256);
    function ownerOfId(uint256 id) external view returns (address);
    function isHardwired(uint256 id) external view returns (bool);
    function balanceOf(address owner) external view returns (uint256);
    function erc721TransferExempt(address owner) external view returns (bool);
}

interface IQuotronsMirror {
    function base() external view returns (address);
    function ownerOf(uint256 id) external view returns (address);
}

/// @notice Current activation state of the two original Robinhood Chain Quotrons pairs.
/// @dev The fixed identities below are part of the interpretation of isHardwired.
///      No registry, owner, cached state, transfer authority or fallback to a different pair.
contract QuotronsActivationAdapter is IDualNatureActivationAdapter {
    uint8 internal constant LINKED = 0;
    uint8 internal constant PERMANENT = 2;
    uint8 internal constant UNKNOWN = 255;
    uint256 internal constant UNIT = 1e18;
    uint256 internal constant MAX_ID = 4444;

    address private constant ORIGINAL = 0x40686524e56AfF0F1446958725dCF6e6dA5381E6;
    address private constant ORIGINAL_MIRROR = 0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83;
    address private constant SUCCESSOR = 0x5a86828Efd322bfb16d93cFeD16EE9BC14940D7F;
    address private constant SUCCESSOR_MIRROR = 0x027ACa2794E44f24950D81227DcD516FfBB49d6e;

    function supportsInterface(bytes4 id) external pure override returns (bool) {
        return id == type(IERC165).interfaceId || id == type(IDualNatureActivationAdapter).interfaceId;
    }

    /// @inheritdoc IDualNatureActivationAdapter
    function readActivation(address mirror, uint256 tokenId)
        external
        view
        override
        returns (uint8 state, address base, uint256 unit)
    {
        base = _resolve(mirror);
        if (base == address(0)) return (UNKNOWN, address(0), 0);
        state = _observe(base, mirror, tokenId);
        if (state == UNKNOWN) return (UNKNOWN, address(0), 0);
        return (state, base, UNIT);
    }

    // Pinned non-proxy runtime code on chain 4663. A matching ABI alone is insufficient.
    function _resolve(address mirror) private view returns (address) {
        if (block.chainid != 4663) return address(0);
        if (
            mirror == ORIGINAL_MIRROR
                && mirror.codehash == 0xe94b31500e5671a5e8723a1f1c3163d6a5e5b31d09c54c5c44f21833c40a3b80
                && ORIGINAL.codehash == 0xa521957290986a5b75c3115f2972c5966d17e04d2b71c917cbc4fe9d9eb3d017
        ) return ORIGINAL;
        if (
            mirror == SUCCESSOR_MIRROR
                && mirror.codehash == 0xcf5d07f8521a35b82f16f04feda5801fbfe35e4e9b977394bc6e0a6cf7b7276f
                && SUCCESSOR.codehash == 0x81f13d24f247932bc4a79b13bcc72d8d69e9bc898ce4ac2c8e95a1e524fa3d63
        ) return SUCCESSOR;
        return address(0);
    }

    function _observe(address base, address mirror, uint256 id) internal view returns (uint8) {
        if (id == 0 || id > MAX_ID) return UNKNOWN;
        if (_word(base, abi.encodeCall(IQuotronsBase.mirror, ())) != uint160(mirror)) return UNKNOWN;
        if (_word(mirror, abi.encodeCall(IQuotronsMirror.base, ())) != uint160(base)) return UNKNOWN;
        if (_word(base, abi.encodeCall(IQuotronsBase.UNIT, ())) != UNIT) return UNKNOWN;

        // An unused or dissolved ID has the same false mapping default as a dark Terminal.
        uint256 owner = _word(base, abi.encodeCall(IQuotronsBase.ownerOfId, (id)));
        if (owner == 0 || owner > type(uint160).max) return UNKNOWN;
        if (_word(mirror, abi.encodeCall(IQuotronsMirror.ownerOf, (id))) != owner) return UNKNOWN;

        uint256 flag = _word(base, abi.encodeCall(IQuotronsBase.isHardwired, (id)));
        if (flag == 1) return PERMANENT;
        if (flag != 0) return UNKNOWN;

        // On these deployments a dark Terminal belongs to a participating holder.
        // Check consistency only after the per-ID evidence. Balance alone proves no link.
        // The owner word passed the uint160 upper bound above.
        // forge-lint: disable-next-line(unsafe-typecast)
        address holder = address(uint160(owner));
        if (_word(base, abi.encodeCall(IQuotronsBase.erc721TransferExempt, (holder))) != 0) return UNKNOWN;
        uint256 balance = _word(base, abi.encodeCall(IQuotronsBase.balanceOf, (holder)));
        if (balance < UNIT || balance > MAX_ID * UNIT) return UNKNOWN;
        return LINKED;
    }

    // Every accepted field has a strict upper bound below uint256.max.
    // Copy at most one word and reject even a valid prefix followed by extra bytes.
    function _word(address target, bytes memory data) private view returns (uint256 word) {
        assembly ("memory-safe") {
            let ok := staticcall(30000, target, add(data, 32), mload(data), 0, 32)
            word := mload(0)
            if iszero(and(ok, eq(returndatasize(), 32))) { word := not(0) }
        }
    }
}
