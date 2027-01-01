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

interface IQuotronsPool {
    function isIdAvailable(uint256 id) external view returns (bool);
}

interface IInkQuotrons is IQuotronsPool {
    function terminals() external view returns (address);
    function darkOwnerOf(uint256 id) external view returns (address);
    function darkBalanceOf(address account) external view returns (uint256);
}

interface IInkTerminals {
    function hardwiredOwnerOf(uint256 id) external view returns (address);
}

/// @notice Current activation state for Quotrons on Robinhood Chain and Ink.
/// @dev Ink's immutable token determines the activation flag. Its Terminals proxy can
///      change implementation. Check the active implementation separately at the same
///      block (see script/ReadInk.s.sol) before relying on an Ink observation.
contract QuotronsActivationAdapter is IDualNatureActivationAdapter {
    uint8 internal constant LINKED = 0;
    uint8 internal constant PERMANENT = 2;
    uint8 internal constant MISSING = 254;
    uint8 internal constant UNKNOWN = 255;
    uint256 internal constant UNIT = 1e18;
    uint256 internal constant MAX_ID = 4444;

    address private constant ORIGINAL = 0x40686524e56AfF0F1446958725dCF6e6dA5381E6;
    address private constant ORIGINAL_MIRROR = 0xbde7BEc47cbFc689e5E952B6cdD113A500abcd83;
    address private constant SUCCESSOR = 0x5a86828Efd322bfb16d93cFeD16EE9BC14940D7F;
    address private constant SUCCESSOR_MIRROR = 0x027ACa2794E44f24950D81227DcD516FfBB49d6e;
    address private constant INK = 0xfe858a0Dd13DB45Cc11E89902B44e139865e2012;
    address private constant INK_TERMINALS = 0x69b56842c64bBEAa58A7B7659761059E34147Be1;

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
        state = base == INK ? _observeInk(base, mirror, tokenId) : _observe(base, mirror, tokenId);
        if (state == MISSING || state == UNKNOWN) return (state, address(0), 0);
        return (state, base, UNIT);
    }

    // Select by chain, contract addresses and runtime hashes. On Ink the mirror
    // hash authenticates only the proxy shell, never its current delegate.
    function _resolve(address mirror) private view returns (address) {
        if (block.chainid == 57073) {
            if (
                mirror == INK_TERMINALS
                    && mirror.codehash == 0x99e4d8f24764f120a6ffda5d647c83483981c798dc0957effc6bd7c3193ee0e1
                    && INK.codehash == 0xefe0c247483a2d0f88ec86b430821ef0624b3ec6d6e4f4665f71e80eda7d3559
            ) return INK;
            return address(0);
        }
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
        if (_word(base, abi.encodeCall(IQuotronsBase.mirror, ())) != uint160(mirror)) return UNKNOWN;
        (bool valid, address holder) = _ownerRecord(base, mirror, id, base == SUCCESSOR);
        if (!valid) return UNKNOWN;
        uint256 flag = _word(base, abi.encodeCall(IQuotronsBase.isHardwired, (id)));
        if (holder == address(0)) return flag == 0 ? MISSING : UNKNOWN;
        if (flag == 1) return PERMANENT;
        if (flag != 0 || _liquidUnits(base, holder) == 0) return UNKNOWN;
        return LINKED;
    }

    // Ink stores dark owners on the token and hardwired owners on Terminals.
    // Exactly one record must match the live owner, even across a hardwire.
    function _observeInk(address base, address mirror, uint256 id) internal view returns (uint8) {
        if (_word(base, abi.encodeCall(IInkQuotrons.terminals, ())) != uint160(mirror)) return UNKNOWN;
        (bool valid, address holder) = _ownerRecord(base, mirror, id, true);
        if (!valid) return UNKNOWN;

        uint256 flag = _word(base, abi.encodeCall(IQuotronsBase.isHardwired, (id)));
        uint256 dark = _word(base, abi.encodeCall(IInkQuotrons.darkOwnerOf, (id)));
        uint256 wired = _word(mirror, abi.encodeCall(IInkTerminals.hardwiredOwnerOf, (id)));
        if (holder == address(0)) return flag == 0 && dark == 0 && wired == 0 ? MISSING : UNKNOWN;
        if (flag == 1) return dark == 0 && wired == uint160(holder) ? PERMANENT : UNKNOWN;
        if (flag != 0 || dark != uint160(holder) || wired != 0) return UNKNOWN;

        uint256 units = _liquidUnits(base, holder);
        if (units == 0 || _word(base, abi.encodeCall(IInkQuotrons.darkBalanceOf, (holder))) != units) return UNKNOWN;
        return LINKED;
    }

    // A successful zero owner read is distinct from a failed read. The original
    // Robinhood pair has no per-ID pool getter. Both later deployments do.
    function _ownerRecord(address base, address mirror, uint256 id, bool checkPool)
        private
        view
        returns (bool valid, address holder)
    {
        if (id == 0 || id > MAX_ID) return (false, address(0));
        if (_word(mirror, abi.encodeCall(IQuotronsMirror.base, ())) != uint160(base)) return (false, address(0));
        if (_word(base, abi.encodeCall(IQuotronsBase.UNIT, ())) != UNIT) return (false, address(0));
        uint256 owner = _word(base, abi.encodeCall(IQuotronsBase.ownerOfId, (id)));
        if (owner > type(uint160).max) return (false, address(0));
        if (checkPool && _word(base, abi.encodeCall(IQuotronsPool.isIdAvailable, (id))) != (owner == 0 ? 1 : 0)) {
            return (false, address(0));
        }
        bytes memory input = abi.encodeCall(IQuotronsMirror.ownerOf, (id));
        if (owner == 0) return (_confirmsUnminted(mirror, input), address(0));
        if (_word(mirror, input) != owner) return (false, address(0));
        // The upper bound above rejects dirty address words before narrowing.
        // forge-lint: disable-next-line(unsafe-typecast)
        return (true, address(uint160(owner)));
    }

    // Only these pinned mirrors signal absence with Error("unminted"). Require
    // the entire revert, including its length. A generic revert proves nothing.
    function _confirmsUnminted(address mirror, bytes memory input) private view returns (bool) {
        bytes memory expected = abi.encodeWithSignature("Error(string)", "unminted");
        bytes memory result = new bytes(expected.length);
        bool reverted;
        assembly ("memory-safe") {
            let ok := staticcall(30000, mirror, add(input, 32), mload(input), add(result, 32), mload(result))
            reverted := and(iszero(ok), eq(returndatasize(), mload(result)))
        }
        return reverted && keccak256(result) == keccak256(expected);
    }

    function _liquidUnits(address base, address holder) private view returns (uint256) {
        if (_word(base, abi.encodeCall(IQuotronsBase.erc721TransferExempt, (holder))) != 0) return 0;
        uint256 balance = _word(base, abi.encodeCall(IQuotronsBase.balanceOf, (holder)));
        if (balance > MAX_ID * UNIT) return 0;
        return balance / UNIT;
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
