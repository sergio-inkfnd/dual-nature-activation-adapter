// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

interface IERC165 {
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}

/// @notice Read-only observation of an existing collection on the current chain.
/// @dev The adapter advertises ERC-165 ID 0x357d460c independently of the legacy mirror.
interface IDualNatureActivationAdapter is IERC165 {
    /// @param mirror The exact ERC-721 collection being inspected.
    /// @param tokenId A token ID in that collection, for its current lifetime only.
    /// @return state Linked (0), Redeemable (1), Permanent (2), Missing (254), or Unknown (255).
    /// @return base The associated fungible contract, or address(0) for Missing and Unknown.
    /// @return unit The pair's fixed unit in base token subunits, or zero for Missing and Unknown.
    /// @dev Missing confirms absence at this block only. Neither sentinel satisfies a state-dependent trade.
    /// @dev The unit is a conversion size, never a quote or proof of a redemption right.
    function readActivation(address mirror, uint256 tokenId)
        external
        view
        returns (uint8 state, address base, uint256 unit);
}
