// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title Test USDC for the CBS Ticket Exchange class demo
/// @notice Play money on a test network. Anyone can claim from the faucet. No real value.
contract TestUSDC is ERC20 {
    uint256 public constant FAUCET_AMOUNT = 1_000e6;
    uint256 public constant FAUCET_COOLDOWN = 1 hours;
    mapping(address => uint256) public lastClaim;

    error TooSoon();

    constructor() ERC20("C3 Test USDC", "tUSDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    /// @notice Get 1,000 test USDC, once an hour per wallet.
    function faucet() external {
        if (block.timestamp < lastClaim[msg.sender] + FAUCET_COOLDOWN && lastClaim[msg.sender] != 0) revert TooSoon();
        lastClaim[msg.sender] = block.timestamp;
        _mint(msg.sender, FAUCET_AMOUNT);
    }
}
