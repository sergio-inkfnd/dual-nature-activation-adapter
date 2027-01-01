// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {ActivationReader} from "../src/ActivationReader.sol";
import {IDualNatureActivationAdapter} from "../src/IDualNatureActivationAdapter.sol";

interface SettlementVM {
    function mockCall(address target, bytes calldata input, bytes calldata output) external;
    function mockCallRevert(address target, bytes calldata input, bytes calldata output) external;
    function deal(address account, uint256 balance) external;
    function expectRevert(bytes4 selector) external;
}

/// @dev Local fixture for one ID. A replacement holder can also approve the market.
contract ListingMirror {
    mapping(uint256 => address) public ownerOf;
    address private operator;

    error TransferRejected();

    function setFixture(address holder, address approved) external {
        ownerOf[3837] = holder;
        operator = approved;
    }

    function transferFrom(address from, address to, uint256 id) external {
        if (msg.sender != operator || ownerOf[id] != from) revert TransferRejected();
        ownerOf[id] = to;
    }
}

/// @dev Test only. Immutable terms stand in for an authenticated order for
/// linked #3837 at one wei. No signature handling or general marketplace logic.
contract FixedListing {
    address private immutable adapter;
    ListingMirror private immutable mirror;
    address private immutable base;
    address private immutable seller;
    address private immutable buyer;
    bool public filled;

    error OrderMismatch();
    error PaymentFailed();

    constructor(address adapter_, ListingMirror mirror_, address base_, address seller_) {
        adapter = adapter_;
        mirror = mirror_;
        base = base_;
        seller = seller_;
        buyer = msg.sender;
    }

    function fill() external payable {
        require(msg.sender == buyer && msg.value == 1 wei && !filled);
        filled = true;
        if (!ActivationReader.matchesSellerAndState(adapter, address(mirror), 3837, base, 1e18, seller, 0)) {
            revert OrderMismatch();
        }
        mirror.transferFrom(seller, buyer, 3837);
        (bool paid,) = payable(seller).call{value: msg.value}("");
        if (!paid) revert PaymentFailed();
    }
}

contract SellerSettlementTest {
    SettlementVM private constant vm = SettlementVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant SELLER = address(0x1001);
    address private constant SECOND = address(0x1002);
    address private constant BASE = address(0x1003);
    address private constant ADAPTER = address(0x1004);
    ListingMirror private mirror;
    FixedListing private order;

    function setUp() public {
        mirror = new ListingMirror();
        order = new FixedListing(ADAPTER, mirror, BASE, SELLER);
        mirror.setFixture(SELLER, address(order));
        vm.deal(address(this), 1 wei);
        _observe(0);
    }

    function _observe(uint8 state) private {
        bytes memory query = abi.encodeCall(IDualNatureActivationAdapter.readActivation, (address(mirror), 3837));
        vm.mockCall(ADAPTER, query, abi.encode(state, BASE, 1e18));
    }

    function _reject(address holder, bytes4 reason) private {
        vm.expectRevert(reason);
        order.fill{value: 1 wei}();
        require(!order.filled() && mirror.ownerOf(3837) == holder, "order or ownership changed");
        require(address(this).balance == 1 wei && address(order).balance == 0, "buyer charged");
        require(SELLER.balance == 0 && SECOND.balance == 0, "unexpected payment");
    }

    function testMatchingSellerAndStateSettleTogether() public {
        order.fill{value: 1 wei}();
        require(order.filled() && mirror.ownerOf(3837) == address(this));
        require(SELLER.balance == 1 wei && address(this).balance == 0 && address(order).balance == 0);
    }

    function testReplacementOwnerWithOperatorApprovalCannotFillOldOrder() public {
        mirror.setFixture(address(0), address(0));
        mirror.setFixture(SECOND, address(order));
        _reject(SECOND, FixedListing.OrderMismatch.selector);
    }

    function testSameOwnerAndStateCannotIdentifyAnIssuance() public {
        mirror.setFixture(address(0), address(0));
        mirror.setFixture(SELLER, address(order));
        // The helper sees the same terms again. A lifetime-specific order
        // needs an independent issuance identifier before it can be filled.
        require(ActivationReader.matchesSellerAndState(ADAPTER, address(mirror), 3837, BASE, 1e18, SELLER, 0));
    }

    function testSameSellerChangedStateLeavesBuyerUncharged() public {
        _observe(2);
        _reject(SELLER, FixedListing.OrderMismatch.selector);
    }

    function testRevokedApprovalAfterListingRollsBackFill() public {
        mirror.setFixture(SELLER, address(0));
        _reject(SELLER, ListingMirror.TransferRejected.selector);
    }

    function testPaymentFailureRollsBackDelivery() public {
        vm.mockCallRevert(SELLER, "", "");
        _reject(SELLER, FixedListing.PaymentFailed.selector);
    }
}
