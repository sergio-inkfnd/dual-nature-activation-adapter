// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {ActivationReader} from "../src/ActivationReader.sol";

/// @dev The selector matches the adapter. The response can be arbitrary raw ABI.
contract ReaderFixture {
    bytes private response;
    bool private fail;

    function configure(bytes calldata raw, bool shouldRevert) external {
        response = raw;
        fail = shouldRevert;
    }

    function readActivation(address mirror, uint256 tokenId) external view {
        require(mirror == address(0xABCD) && tokenId == 3763);
        bytes memory raw = response;
        bool shouldRevert = fail;
        assembly ("memory-safe") {
            if shouldRevert { revert(add(raw, 32), mload(raw)) }
            return(add(raw, 32), mload(raw))
        }
    }
}

contract ActivationReaderTest {
    address private constant MIRROR = address(0xABCD);
    address private constant BASE = address(0xBEEF);
    uint256 private constant UNIT = 1e18;
    ReaderFixture private immutable source = new ReaderFixture();

    function _read() private view returns (uint8) {
        return ActivationReader.read(address(source), MIRROR, 3763, BASE, UNIT);
    }

    function testReadsAllThreeKnownStatesAndForwardsArguments() public {
        for (uint8 state = 0; state <= 2; ++state) {
            source.configure(abi.encode(state, BASE, UNIT), false);
            require(_read() == state);
        }
        require(ActivationReader.read(address(source), MIRROR, 3764, BASE, UNIT) == 255);
        require(ActivationReader.read(address(source), address(1), 3763, BASE, UNIT) == 255);
    }

    function testUnknownAndUnrecognizedCodesStayUnknown() public {
        source.configure(abi.encode(255, address(0), 0), false);
        require(_read() == 255);
        source.configure(abi.encode(255, BASE, UNIT), false);
        require(_read() == 255);
        source.configure(abi.encode(3, BASE, UNIT), false);
        require(_read() == 255);
    }

    function testMissingRequiresZeroBaseAndUnitAndValidConfiguration() public {
        source.configure(abi.encode(254, address(0), 0), false);
        require(_read() == 254);
        require(ActivationReader.read(address(source), MIRROR, 3763, address(0), UNIT) == 255);
        require(ActivationReader.read(address(source), MIRROR, 3763, BASE, 0) == 255);
        source.configure(abi.encode(254, BASE, 0), false);
        require(_read() == 255);
        source.configure(abi.encode(254, address(0), UNIT), false);
        require(_read() == 255);
        source.configure(abi.encode(254, BASE, UNIT), false);
        require(_read() == 255);
        source.configure(abi.encode(254, uint256(1) << 160, 0), false);
        require(_read() == 255);
    }

    function testMissingRequiresExactSuccessfulResponse() public {
        bytes memory missing = abi.encode(254, address(0), 0);
        source.configure(missing, true);
        require(_read() == 255);
        source.configure(abi.encode(254, address(0)), false);
        require(_read() == 255);
        source.configure(bytes.concat(missing, hex"00"), false);
        require(_read() == 255);
    }

    function testReservedCodesCannotReportALiveOrMissingId() public {
        for (uint256 code = 3; code < 254; ++code) {
            source.configure(abi.encode(code, BASE, UNIT), false);
            require(_read() == 255);
        }
        for (uint256 code = 3; code < 254; ++code) {
            source.configure(abi.encode(code, address(0), 0), false);
            require(_read() == 255);
        }
    }

    function testOnlyMatchingLiveStatesSatisfyAStateCondition() public pure {
        for (uint8 state = 0; state <= 2; ++state) {
            require(ActivationReader.matches(state, state));
            require(!ActivationReader.matches(state, (state + 1) % 3));
            require(!ActivationReader.matches(254, state) && !ActivationReader.matches(state, 254));
            require(!ActivationReader.matches(255, state) && !ActivationReader.matches(state, 255));
        }
        require(!ActivationReader.matches(254, 254));
        require(!ActivationReader.matches(255, 255));
        require(!ActivationReader.matches(3, 3));
    }

    function testWrongPairOrUnitIsUnknown() public {
        source.configure(abi.encode(0, address(1), UNIT), false);
        require(_read() == 255);
        source.configure(abi.encode(0, BASE, UNIT + 1), false);
        require(_read() == 255);
    }

    function testRejectsZeroConfigurationEvenWhenResponseMatches() public {
        source.configure(abi.encode(0, address(0), UNIT), false);
        require(ActivationReader.read(address(source), MIRROR, 3763, address(0), UNIT) == 255);
        source.configure(abi.encode(0, BASE, 0), false);
        require(ActivationReader.read(address(source), MIRROR, 3763, BASE, 0) == 255);
        require(ActivationReader.read(address(0), MIRROR, 3763, BASE, UNIT) == 255);
        require(ActivationReader.read(address(source), address(0), 3763, BASE, UNIT) == 255);
    }

    function testRejectsShortLongAndEmptyData() public {
        require(_read() == 255);
        source.configure(abi.encode(1, BASE), false);
        require(_read() == 255);
        source.configure(bytes.concat(abi.encode(1, BASE, UNIT), hex"00"), false);
        require(_read() == 255);
    }

    function testRevertDataCannotMasqueradeAsValidAnswer() public {
        source.configure(abi.encode(1, BASE, UNIT), true);
        require(_read() == 255);
    }

    function testRejectsDirtyAddressWord() public {
        source.configure(abi.encode(2, (uint256(1) << 160) | uint160(BASE), UNIT), false);
        require(_read() == 255);
    }

    function testFuzzRejectsDirtyStateWord(uint248 highBits) public {
        uint256 dirty = (uint256(highBits) | 1) << 8;
        source.configure(abi.encode(dirty | 1, BASE, UNIT), false);
        require(_read() == 255);
        source.configure(abi.encode(dirty | 254, address(0), 0), false);
        require(_read() == 255);
    }
}
