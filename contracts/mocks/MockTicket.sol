// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
interface IHook { function onTokenTransfer(uint256, address, address, address, uint256) external; }
/// @dev Unit-test stand-in for ABX SeriesCode: minter-gated mint(to) and a veto transfer hook called
/// after every ownership change. The demo itself runs on the real ABX contracts.
contract MockTicket is ERC721("Mock", "MOCK") {
    address public minter;
    address public hook;
    uint256 public nextTokenId;
    function setMinter(address m) external { minter = m; }
    function setHook(address h) external { hook = h; }
    function mint(address to) external returns (uint256 id) {
        require(msg.sender == minter, "not minter");
        id = nextTokenId++;
        _mint(to, id);
    }
    function _update(address to, uint256 id, address auth) internal override returns (address from) {
        from = super._update(to, id, auth);
        if (hook != address(0)) IHook(hook).onTokenTransfer(id, from, to, msg.sender, 1);
    }
}
