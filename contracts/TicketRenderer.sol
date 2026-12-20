// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @dev ABX's field renderer interface (abx-contracts/src/uri/IAbxFieldRenderer.sol).
interface IAbxFieldRenderer {
    function render(address token, uint256 tokenId, bytes32 field)
        external
        view
        returns (string memory contentType, bytes memory data);
}

interface IMinterOf {
    function minter() external view returns (address);
}

interface IExchangeTickets {
    function tickets(uint256 tokenId)
        external
        view
        returns (uint64 eventId, uint32 serial, uint64 issuedAt, address originalBuyer, bool checkedIn, uint128 face, bool voided);
    function listingOf(uint256 tokenId) external view returns (uint256);
    function eventMeta(uint256 eventId)
        external
        view
        returns (string memory title, string memory venue, string memory when, string memory tag, uint8 theme);
}

/// @title C³ ticket renderer
/// @notice Draws each ticket's image and traits on-chain from the exchange's record of it: the event
/// the club created, ticket number, original buyer, and state. A checked-in ticket is drawn as a
/// Proof-of-Attendance badge; a cancelled one as voided. Implements the `image` and `attributes` fields.
contract TicketRenderer is IAbxFieldRenderer {
    using Strings for uint256;

    bytes32 private constant F_IMAGE = "image";
    bytes32 private constant F_ATTRIBUTES = "attributes";
    error UnsupportedField();

    struct Ev {
        string title;
        string venue;
        string when;
        string tag;
        string bg;
        string acc;
    }

    struct T {
        bool issued;
        uint64 eventId;
        uint32 serial;
        address buyer;
        bool used;
        bool listed;
        bool voided;
        Ev ev;
    }

    function _theme(uint8 th) private pure returns (string memory bg, string memory acc) {
        if (th == 1) return ("#1d4f91", "#b9d9eb");
        if (th == 2) return ("#5a1530", "#e8c6a0");
        if (th == 3) return ("#14532d", "#a7e3c0");
        if (th == 4) return ("#3b2a63", "#d6c8ff");
        return ("#0b1d3a", "#c9a227");
    }

    function _read(address token, uint256 tokenId) private view returns (T memory t) {
        if (tokenId == type(uint256).max || token.code.length == 0) return t;
        // Low-level static calls with length checks: a missing or odd contract can never make this revert.
        (bool ok, bytes memory r) = token.staticcall(abi.encodeCall(IMinterOf.minter, ()));
        if (!ok || r.length < 32) return t;
        uint256 rawEx = abi.decode(r, (uint256));
        if (rawEx >> 160 != 0) return t;
        address ex = address(uint160(rawEx));
        if (ex.code.length == 0) return t;
        (ok, r) = ex.staticcall(abi.encodeCall(IExchangeTickets.tickets, (tokenId)));
        if (!ok || r.length < 224) return t;
        (uint256 e, uint256 s, uint256 at, uint256 b, uint256 used,, uint256 voided) =
            abi.decode(r, (uint256, uint256, uint256, uint256, uint256, uint256, uint256));
        if (at == 0 || e > type(uint64).max || s > type(uint32).max || b >> 160 != 0) return t;
        (ok, r) = ex.staticcall(abi.encodeCall(IExchangeTickets.eventMeta, (e)));
        if (!ok || r.length < 160) return t;
        (string memory title, string memory venue, string memory when, string memory tag, uint8 th) =
            abi.decode(r, (string, string, string, string, uint8));
        (string memory bg, string memory acc) = _theme(th);
        t.ev = Ev(title, venue, when, tag, bg, acc);
        (t.issued, t.eventId, t.serial, t.buyer, t.used, t.voided) = (true, uint64(e), uint32(s), address(uint160(b)), used != 0, voided != 0);
        (ok, r) = ex.staticcall(abi.encodeCall(IExchangeTickets.listingOf, (tokenId)));
        if (ok && r.length >= 32) t.listed = abi.decode(r, (uint256)) != 0;
    }

    function render(address token, uint256 tokenId, bytes32 field)
        external
        view
        returns (string memory contentType, bytes memory data)
    {
        T memory t = _read(token, tokenId);
        if (field == F_IMAGE) return ("image/svg+xml", bytes(_svg(t)));
        if (field == F_ATTRIBUTES) return ("application/json", bytes(_traits(t)));
        revert UnsupportedField();
    }

    function _num(uint32 s) private pure returns (string memory) {
        string memory n = uint256(s).toString();
        if (s < 10) return string.concat("00", n);
        if (s < 100) return string.concat("0", n);
        return n;
    }

    function _short(address a) private pure returns (string memory) {
        bytes memory h = bytes(Strings.toHexString(a));
        bytes memory o = new bytes(13);
        for (uint256 i; i < 6; ++i) o[i] = h[i];
        o[6] = "."; o[7] = "."; o[8] = ".";
        for (uint256 i; i < 4; ++i) o[9 + i] = h[38 + i];
        return string(o);
    }

    function _svg(T memory t) private pure returns (string memory) {
        Ev memory e = t.issued ? t.ev : Ev("C&#179; TICKET", "Campus Ticket Exchange", "TBA", "ADMIT ONE", "#333a45", "#b9d9eb");
        string memory head = string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 320" font-family="Helvetica,Arial,sans-serif">',
            '<rect width="640" height="320" rx="18" fill="', e.bg, '"/>',
            '<rect x="10" y="10" width="620" height="300" rx="12" fill="none" stroke="', e.acc, '" stroke-width="', t.used ? "4" : "1.5", '" opacity="', t.used ? "1" : ".6", '"/>',
            '<line x1="478" y1="22" x2="478" y2="298" stroke="', e.acc, '" stroke-width="2" stroke-dasharray="6 6"/>',
            '<circle cx="478" cy="0" r="16" fill="#fff"/><circle cx="478" cy="320" r="16" fill="#fff"/>'
        );
        string memory left = string.concat(
            '<text x="36" y="52" fill="', e.acc, '" font-size="13" letter-spacing="4" font-weight="700">', t.used ? "C&#179; &#183; PROOF OF ATTENDANCE" : "C&#179; &#183; CAMPUS TICKET", '</text>',
            '<text x="36" y="104" fill="#fff" font-size="34" font-weight="800">', e.title, '</text>',
            '<text x="36" y="140" fill="#fff" font-size="18">', e.venue, '</text>',
            '<text x="36" y="206" fill="', e.acc, '" font-size="11" letter-spacing="2">WHEN</text>',
            '<text x="36" y="230" fill="#fff" font-size="19" font-weight="700">', e.when, '</text>'
        );
        string memory foot;
        if (!t.issued) foot = '<text x="36" y="272" fill="#fff" font-size="13" opacity=".7">Not issued</text>';
        else if (t.used) foot = string.concat(
            '<rect x="36" y="252" width="216" height="30" rx="15" fill="', e.acc, '"/>',
            '<text x="144" y="272" fill="', e.bg, '" font-size="12" font-weight="800" text-anchor="middle">SOULBOUND &#183; NON-TRANSFERABLE</text>',
            '<text x="266" y="272" fill="#fff" font-size="12" opacity=".75">Attended by ', _short(t.buyer), '</text>'
        );
        else foot = string.concat(
            '<rect x="36" y="252" width="190" height="30" rx="15" fill="#1f9d63"/>',
            '<text x="131" y="272" fill="#fff" font-size="13" font-weight="700" text-anchor="middle">&#10003; VERIFIED TICKET</text>',
            '<text x="240" y="272" fill="#fff" font-size="12" opacity=".75">Original buyer ', _short(t.buyer), '</text>'
        );
        string memory stub = string.concat(
            '<text x="558" y="62" fill="', e.acc, '" font-size="12" letter-spacing="2" text-anchor="middle">', t.used ? "BADGE" : "TICKET", '</text>',
            '<text x="558" y="122" fill="#fff" font-size="46" font-weight="800" text-anchor="middle">', t.issued ? string.concat("#", _num(t.serial)) : "-", '</text>',
            '<text x="558" y="176" fill="', e.acc, '" font-size="13" font-weight="700" text-anchor="middle">', e.tag, '</text>',
            '<text x="558" y="232" fill="#fff" font-size="11" opacity=".7" text-anchor="middle">', t.used ? "ATTENDED" : "ADMIT ONE", '</text>',
            '<text x="558" y="282" fill="#fff" font-size="10" opacity=".5" text-anchor="middle">', t.listed ? "FOR RESALE" : "ON-CHAIN", '</text>'
        );
        string memory stamp = "";
        if (t.used) stamp = string.concat(
            '<g transform="translate(372 150)"><circle r="54" fill="', e.acc, '"/><circle r="46" fill="none" stroke="', e.bg, '" stroke-width="2" stroke-dasharray="3 4"/>',
            '<text y="-6" fill="', e.bg, '" font-size="15" font-weight="900" text-anchor="middle" letter-spacing="1">I WAS</text>',
            '<text y="14" fill="', e.bg, '" font-size="15" font-weight="900" text-anchor="middle" letter-spacing="1">THERE</text>',
            '<text y="32" fill="', e.bg, '" font-size="9" font-weight="700" text-anchor="middle">&#10003; CHECKED IN</text></g>'
        );
        else if (t.voided) stamp = '<rect width="640" height="320" rx="18" fill="#111" opacity=".55"/><g transform="rotate(-10 320 160)"><rect x="150" y="122" width="340" height="76" rx="10" fill="none" stroke="#fff" stroke-width="6"/><text x="320" y="174" fill="#fff" font-size="36" font-weight="900" text-anchor="middle" letter-spacing="3">CANCELLED</text></g><text x="320" y="240" fill="#fff" font-size="15" text-anchor="middle">Event cancelled &#183; face value refunded</text>';
        return string.concat(head, left, foot, stub, stamp, "</svg>");
    }

    function _trait(string memory k, string memory v) private pure returns (string memory) {
        return string.concat('{"trait_type":"', k, '","value":"', v, '"}');
    }

    function _traits(T memory t) private pure returns (string memory) {
        if (!t.issued) return "[]";
        Ev memory e = t.ev;
        string memory status = t.used ? "Proof of Attendance" : t.voided ? "Cancelled (refunded)" : t.listed ? "Listed for resale" : "Valid";
        return string.concat(
            "[", _trait("Event", e.title), ",", _trait("Venue", e.venue), ",", _trait("When", e.when), ",",
            _trait("Ticket Number", _num(t.serial)), ",", _trait("Status", status), ",",
            _trait("Transferable", t.used || t.voided ? "No" : "Only through C3"), "]"
        );
    }
}
