// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";

/// @dev The ABX ERC-721 SeriesCode collection. The exchange is its authorized minter.
interface ITicket721 {
    function mint(address to) external returns (uint256 tokenId);
    function ownerOf(uint256 tokenId) external view returns (address);
    function transferFrom(address from, address to, uint256 tokenId) external;
    function nextTokenId() external view returns (uint256);
}

/// @dev ABX transfer hook (abx-contracts IAbxTransferHook): called by the token after every
/// ownership change, mints included, with `operator` = the caller that initiated it. A revert vetoes the move.
interface IAbxTransferHook {
    function onTokenTransfer(uint256 tokenId, address from, address to, address operator, uint256 amount) external;
}

/// @title C³ campus ticket exchange
/// @notice One shared marketplace where many approved organizers issue their own NFT tickets, settled in USDC.
///  - The school (OSA, the owner) approves issuers and grants soulbound credentials (CBS student, MBA
///    student, alumni, club member). Credentials live here and cannot be transferred.
///  - Each approved club creates its own events: face-value tiers, capacity, resale floor, transfer
///    deadline, who may buy, and door mode. Proceeds go straight to the club's treasury, minus C³'s 2%.
///  - Resale: a ticket's face value is what was paid for it. Sellers list between the club's floor and
///    face value. Buyers wait in a first-in, first-out line with a deposit equal to their willingness to
///    pay; a listing goes to the longest-waiting buyer whose deposit covers its price, in one atomic swap.
///    2% of each resale goes to the club. C³ takes nothing on resales.
///  - As the collection's ABX transfer hook, the exchange is the only way a ticket can move: no direct
///    sends, so no side deals. It also caps holdings at one ticket per event per wallet.
///  - Check-in (staff scan or venue-screen self check-in) marks a ticket used. A used ticket can never
///    move again: it becomes the holder's permanent Proof-of-Attendance badge.
///  - A club that cancels refunds face value from its treasury to every current holder, and the tickets are voided.
/// CLASS PROJECT / TESTNET ONLY. Not audited.
contract TicketExchange is ReentrancyGuard, Ownable, IAbxTransferHook {
    using SafeERC20 for IERC20;

    uint256 private constant BPS = 10_000;
    uint256 public constant MAX_FEE_BPS = 1_000; // 10%
    uint256 public constant PASS_TTL = 60;       // seconds a venue code stays valid

    // Credential bits. Bits 8 and up are club memberships (one bit per club).
    uint256 public constant CBS_STUDENT = 1;
    uint256 public constant MBA_STUDENT = 2;
    uint256 public constant ALUMNI = 4;

    struct Tier {
        uint128 price;   // face value while this tier is current (0 = free RSVP)
        uint32 until;    // tier ends once this many tickets have been sold in total
        uint64 endsAt;   // tier also ends at this time (0 = no time limit)
    }

    struct EventConfig {
        address issuer;           // the club's treasury wallet
        uint32 capacity;
        uint32 sold;
        uint32 checkedIn;
        uint16 floorBps;          // resale floor as a share of the ticket's face value
        uint64 transferDeadline;  // no listing or joining a line after this (0 = none)
        uint256 audience;         // 0 = open to the public, else any matching credential bit
        bool open;
        bool cancelled;
        bool selfCheckIn;         // free / high-volume events: students scan a venue screen
        uint8 theme;
        string title;
        string venue;
        string when;
        string tag;
    }

    struct TicketInfo {
        uint64 eventId;
        uint32 serial;          // 1-based number within its event
        uint64 issuedAt;        // 0 = not issued by this exchange
        address originalBuyer;
        bool checkedIn;         // true = Proof-of-Attendance badge, locked forever
        uint128 face;           // face value = the price paid at issue
        bool voided;            // event cancelled and refunded
    }

    struct Listing {
        address seller;
        uint256 tokenId;
        uint256 price;
        bool active;
    }

    struct WaitEntry {
        address buyer;
        uint256 deposit;        // willingness to pay, held in escrow
        bool active;
    }

    ITicket721 public immutable ticket;
    IERC20 public immutable usdc;

    address public platformWallet;   // C³: 2% of primary sales, pays students' network fees
    uint256 public platformFeeBps = 200;
    uint256 public royaltyBps = 200; // club's share of every resale

    mapping(address => bool) public issuers;
    mapping(address => string) public issuerName;
    mapping(address => uint256) public credentials;
    mapping(address => bool) public staff;
    mapping(address => uint256) public attendance;   // badges earned per wallet
    uint256 public maxHold = 1;

    EventConfig[] internal _events;
    mapping(uint256 => Tier[]) internal _tiers;
    mapping(uint256 => uint256[]) internal _eventTokens;
    mapping(uint256 => TicketInfo) public tickets;
    mapping(uint256 => mapping(address => uint256)) public held; // eventId => wallet => tickets held

    Listing[] public listings;
    mapping(uint256 => uint256) public listingOf;     // tokenId => listingId + 1 while listed
    mapping(uint256 => uint256[]) internal _eventListings;

    mapping(uint256 => WaitEntry[]) internal _queue;
    mapping(uint256 => uint256) public queueHead;
    mapping(uint256 => uint256) public waiting;
    mapping(uint256 => mapping(address => uint256)) public waitIndex; // eventId => buyer => index + 1

    event IssuerSet(address indexed issuer, bool ok, string name);
    event CredentialsSet(address indexed wallet, uint256 bits);
    event StaffSet(address indexed who, bool ok);
    event FeesSet(uint256 platformFeeBps, address platformWallet, uint256 royaltyBps);
    event EventCreated(uint256 indexed eventId, address indexed issuer, string title, uint32 capacity);
    event SaleOpen(uint256 indexed eventId, bool open);
    event EventCancelled(uint256 indexed eventId, uint256 refunded);
    event Refunded(uint256 indexed tokenId, address indexed holder, uint256 amount);
    event TicketIssued(uint256 indexed tokenId, uint256 indexed eventId, uint32 serial, address indexed buyer, uint256 paid, uint256 platformFee);
    event Listed(uint256 indexed listingId, uint256 indexed tokenId, address indexed seller, uint256 price);
    event Cancelled(uint256 indexed listingId, uint256 indexed tokenId);
    event Sold(uint256 indexed listingId, uint256 indexed tokenId, address seller, address indexed buyer, uint256 price, uint256 fee);
    event WaitlistJoined(uint256 indexed eventId, address indexed buyer, uint256 deposit, uint256 position);
    event WaitlistLeft(uint256 indexed eventId, address indexed buyer, uint256 refund);
    event CheckedIn(uint256 indexed tokenId, address indexed holder, address indexed by);

    error SaleClosed();
    error SoldOut();
    error HoldLimit();
    error NotEligible();
    error AboveCap();
    error BelowFloor();
    error NotActive();
    error NotSeller();
    error NotHolder();
    error NotOfficial();
    error AlreadyUsed();
    error AlreadyWaiting();
    error NotWaiting();
    error NotStaff();
    error NotTicket();
    error NotIssuer();
    error TransfersLocked();
    error TransferWindowClosed();
    error EventIsCancelled();
    error Voided();
    error SelfCheckInOff();
    error BadVenueCode();
    error BadInput();

    constructor(address owner_, address ticket_, address usdc_, address platform_) Ownable(owner_) {
        if (ticket_ == address(0) || usdc_ == address(0) || platform_ == address(0)) revert BadInput();
        ticket = ITicket721(ticket_);
        usdc = IERC20(usdc_);
        platformWallet = platform_;
    }

    // ---------------------------------------------------------------- school (OSA)

    function setIssuer(address issuer, bool ok, string calldata name) external onlyOwner {
        if (issuer == address(0)) revert BadInput();
        issuers[issuer] = ok;
        issuerName[issuer] = name;
        emit IssuerSet(issuer, ok, name);
    }

    /// @notice Grant soulbound credentials (a bitmask). They are records here, not tokens anyone can send.
    function setCredentials(address[] calldata wallets, uint256 bits) external onlyOwner {
        for (uint256 i; i < wallets.length; ++i) {
            credentials[wallets[i]] = bits;
            emit CredentialsSet(wallets[i], bits);
        }
    }

    function setStaff(address who, bool ok) external onlyOwner {
        staff[who] = ok;
        emit StaffSet(who, ok);
    }

    function setFees(uint256 platformBps, address platform_, uint256 royalty) external onlyOwner {
        if (platformBps > MAX_FEE_BPS || royalty > MAX_FEE_BPS || platform_ == address(0)) revert BadInput();
        (platformFeeBps, platformWallet, royaltyBps) = (platformBps, platform_, royalty);
        emit FeesSet(platformBps, platform_, royalty);
    }

    function setMaxHold(uint256 n) external onlyOwner {
        if (n == 0) revert BadInput();
        maxHold = n;
    }

    // ---------------------------------------------------------------- organizers (approved clubs)

    struct EventInput {
        uint32 capacity;
        uint16 floorBps;
        uint64 transferDeadline;
        uint256 audience;
        bool selfCheckIn;
        uint8 theme;
        string title;
        string venue;
        string when;
        string tag;
    }

    /// @notice An approved club creates an event from the standard template. Tiers run in order; the
    /// last tier must end at capacity. The caller's wallet is the treasury that receives the proceeds.
    function createEvent(EventInput calldata p, Tier[] calldata tiers) external returns (uint256 eventId) {
        if (!issuers[msg.sender]) revert NotIssuer();
        if (p.capacity == 0 || p.floorBps > BPS || tiers.length == 0 || tiers.length > 4) revert BadInput();
        uint32 prev;
        for (uint256 i; i < tiers.length; ++i) {
            if (tiers[i].until <= prev) revert BadInput();
            prev = tiers[i].until;
        }
        if (prev != p.capacity) revert BadInput();

        eventId = _events.length;
        EventConfig storage e = _events.push();
        e.issuer = msg.sender;
        e.capacity = p.capacity;
        e.floorBps = p.floorBps;
        e.transferDeadline = p.transferDeadline;
        e.audience = p.audience;
        e.selfCheckIn = p.selfCheckIn;
        e.theme = p.theme;
        e.title = p.title;
        e.venue = p.venue;
        e.when = p.when;
        e.tag = p.tag;
        e.open = true;
        for (uint256 i; i < tiers.length; ++i) _tiers[eventId].push(tiers[i]);
        emit EventCreated(eventId, msg.sender, p.title, p.capacity);
        emit SaleOpen(eventId, true);
    }

    modifier onlyIssuerOf(uint256 eventId) {
        if (eventId >= _events.length || _events[eventId].issuer != msg.sender) revert NotIssuer();
        _;
    }

    function setSaleOpen(uint256 eventId, bool open) external onlyIssuerOf(eventId) {
        if (_events[eventId].cancelled) revert EventIsCancelled();
        _events[eventId].open = open;
        emit SaleOpen(eventId, open);
    }

    /// @notice Cancel the event: refunds face value from the club's treasury to every current holder
    /// (including sellers whose ticket is listed), voids those tickets and returns every waitlist
    /// deposit. The club must approve the total refund in USDC first.
    function cancelEvent(uint256 eventId) external nonReentrant onlyIssuerOf(eventId) {
        EventConfig storage e = _events[eventId];
        if (e.cancelled) revert EventIsCancelled();
        e.cancelled = true;
        e.open = false;

        uint256 refunded;
        uint256[] storage ids = _eventTokens[eventId];
        for (uint256 i; i < ids.length; ++i) {
            uint256 tokenId = ids[i];
            TicketInfo storage t = tickets[tokenId];
            if (t.checkedIn || t.voided) continue;
            t.voided = true;
            address holder;
            uint256 lid = listingOf[tokenId];
            if (lid != 0) {
                Listing storage l = listings[lid - 1];
                l.active = false;
                listingOf[tokenId] = 0;
                holder = l.seller;
            } else {
                holder = ticket.ownerOf(tokenId);
            }
            if (t.face != 0) usdc.safeTransferFrom(e.issuer, holder, t.face);
            refunded += t.face;
            emit Refunded(tokenId, holder, t.face);
        }

        WaitEntry[] storage q = _queue[eventId];
        for (uint256 i = queueHead[eventId]; i < q.length; ++i) {
            WaitEntry storage w = q[i];
            if (!w.active) continue;
            w.active = false;
            waitIndex[eventId][w.buyer] = 0;
            usdc.safeTransfer(w.buyer, w.deposit);
            emit WaitlistLeft(eventId, w.buyer, w.deposit);
        }
        queueHead[eventId] = q.length;
        waiting[eventId] = 0;
        emit EventCancelled(eventId, refunded);
    }

    // ---------------------------------------------------------------- eligibility and pricing

    function eligible(address wallet, uint256 eventId) public view returns (bool) {
        uint256 a = _events[eventId].audience;
        return a == 0 || credentials[wallet] & a != 0;
    }

    /// @notice The tier on sale now: first tier not yet sold through and not expired.
    function currentTier(uint256 eventId) public view returns (bool found, uint256 index, uint256 price) {
        EventConfig storage e = _events[eventId];
        Tier[] storage ts = _tiers[eventId];
        for (uint256 i; i < ts.length; ++i) {
            if (e.sold < ts[i].until && (ts[i].endsAt == 0 || block.timestamp < ts[i].endsAt)) return (true, i, ts[i].price);
        }
    }

    /// @notice Highest face value in the event: the most a buyer can deposit in the resale line.
    function maxFace(uint256 eventId) public view returns (uint256 m) {
        Tier[] storage ts = _tiers[eventId];
        for (uint256 i; i < ts.length; ++i) if (ts[i].price > m) m = ts[i].price;
    }

    function _windowOpen(EventConfig storage e) private view returns (bool) {
        return e.transferDeadline == 0 || block.timestamp < e.transferDeadline;
    }

    // ---------------------------------------------------------------- primary sale

    /// @notice Buy (or RSVP for) one ticket at the current tier. Mints a new, numbered ticket to you.
    /// The club receives the price minus C³'s platform fee. Approve the price in USDC first.
    function buyPrimary(uint256 eventId) external nonReentrant returns (uint256 tokenId) {
        if (eventId >= _events.length) revert BadInput();
        EventConfig storage e = _events[eventId];
        if (e.cancelled) revert EventIsCancelled();
        if (!e.open) revert SaleClosed();
        if (!eligible(msg.sender, eventId)) revert NotEligible();
        if (e.sold >= e.capacity) revert SoldOut();
        if (waitIndex[eventId][msg.sender] != 0) revert AlreadyWaiting();
        (bool found,, uint256 price) = currentTier(eventId);
        if (!found) revert SoldOut();
        uint32 serial = ++e.sold;

        uint256 fee = (price * platformFeeBps) / BPS;
        if (price != 0) {
            usdc.safeTransferFrom(msg.sender, e.issuer, price - fee);
            if (fee != 0) usdc.safeTransferFrom(msg.sender, platformWallet, fee);
        }
        // Record the ticket before minting so the transfer hook (this contract) sees its event.
        uint256 expected = ticket.nextTokenId();
        tickets[expected] = TicketInfo({
            eventId: uint64(eventId),
            serial: serial,
            issuedAt: uint64(block.timestamp),
            originalBuyer: msg.sender,
            checkedIn: false,
            face: uint128(price),
            voided: false
        });
        _eventTokens[eventId].push(expected);
        tokenId = ticket.mint(msg.sender); // the hook enforces the holding limit here
        if (tokenId != expected) revert BadInput();
        emit TicketIssued(tokenId, eventId, serial, msg.sender, price, fee);
    }

    // ---------------------------------------------------------------- resale: sellers

    /// @notice List your ticket between the club's floor and its face value. It goes at once to the
    /// longest-waiting buyer whose deposit covers the price; otherwise it waits for the next to join.
    /// Requires ticket.setApprovalForAll(exchange, true).
    function list(uint256 tokenId, uint256 price) external nonReentrant returns (uint256 listingId) {
        TicketInfo storage t = tickets[tokenId];
        if (t.issuedAt == 0) revert NotOfficial();
        if (t.checkedIn) revert AlreadyUsed();
        if (t.voided) revert Voided();
        EventConfig storage e = _events[t.eventId];
        if (e.cancelled) revert EventIsCancelled();
        if (!_windowOpen(e)) revert TransferWindowClosed();
        if (price == 0 || price < (uint256(t.face) * e.floorBps) / BPS) revert BelowFloor();
        if (price > t.face) revert AboveCap();
        if (ticket.ownerOf(tokenId) != msg.sender) revert NotHolder();

        listingId = listings.length;
        listings.push(Listing({seller: msg.sender, tokenId: tokenId, price: price, active: true}));
        listingOf[tokenId] = listingId + 1;
        _eventListings[t.eventId].push(listingId);
        ticket.transferFrom(msg.sender, address(this), tokenId);
        emit Listed(listingId, tokenId, msg.sender, price);

        _matchListing(t.eventId, listingId, price);
    }

    /// @notice Take an unsold ticket off the market and get it back.
    function cancel(uint256 listingId) external nonReentrant {
        Listing storage l = listings[listingId];
        if (!l.active) revert NotActive();
        if (l.seller != msg.sender) revert NotSeller();
        l.active = false;
        listingOf[l.tokenId] = 0;
        ticket.transferFrom(address(this), msg.sender, l.tokenId);
        emit Cancelled(listingId, l.tokenId);
    }

    // ---------------------------------------------------------------- resale: buyers (FIFO line)

    /// @notice Join the event's resale line with a deposit equal to the most you'll pay (up to the
    /// event's highest face value). If a ticket at or under that price is listed, you get the cheapest
    /// one now; otherwise you get the next listing your deposit covers, after anyone ahead of you whose
    /// deposit also covers it. You pay the listing price and the rest comes back in the same transaction.
    function joinWaitlist(uint256 eventId, uint256 maxPrice) external nonReentrant returns (bool matched) {
        if (eventId >= _events.length) revert BadInput();
        EventConfig storage e = _events[eventId];
        if (e.cancelled) revert EventIsCancelled();
        if (!_windowOpen(e)) revert TransferWindowClosed();
        if (!eligible(msg.sender, eventId)) revert NotEligible();
        if (held[eventId][msg.sender] >= maxHold) revert HoldLimit();
        if (waitIndex[eventId][msg.sender] != 0) revert AlreadyWaiting();
        if (maxPrice == 0) revert BadInput();
        if (maxPrice > maxFace(eventId)) revert AboveCap();

        usdc.safeTransferFrom(msg.sender, address(this), maxPrice);

        (bool found, uint256 listingId) = _cheapestListing(eventId, msg.sender, maxPrice);
        if (found) {
            _settle(listingId, msg.sender, maxPrice);
            return true;
        }
        _queue[eventId].push(WaitEntry({buyer: msg.sender, deposit: maxPrice, active: true}));
        waitIndex[eventId][msg.sender] = _queue[eventId].length;
        waiting[eventId] += 1;
        emit WaitlistJoined(eventId, msg.sender, maxPrice, waiting[eventId]);
    }

    /// @notice Leave the line and get your deposit back.
    function leaveWaitlist(uint256 eventId) external nonReentrant {
        uint256 idx = waitIndex[eventId][msg.sender];
        if (idx == 0) revert NotWaiting();
        WaitEntry storage w = _queue[eventId][idx - 1];
        uint256 refund = w.deposit;
        w.active = false;
        waitIndex[eventId][msg.sender] = 0;
        waiting[eventId] -= 1;
        usdc.safeTransfer(msg.sender, refund);
        emit WaitlistLeft(eventId, msg.sender, refund);
    }

    /// @dev Walks the line from the front. Anyone no longer eligible (now holds a ticket, or lost the
    /// credential) is refunded and dropped. The first buyer whose deposit covers the price gets it.
    function _matchListing(uint256 eventId, uint256 listingId, uint256 price) private {
        WaitEntry[] storage q = _queue[eventId];
        uint256 h = queueHead[eventId];
        bool prefix = true; // every entry before this point is inactive, so the head can move past it
        for (uint256 i = h; i < q.length; ++i) {
            WaitEntry storage w = q[i];
            if (!w.active) {
                if (prefix) h = i + 1;
                continue;
            }
            if (held[eventId][w.buyer] >= maxHold || !eligible(w.buyer, eventId)) {
                w.active = false;
                waitIndex[eventId][w.buyer] = 0;
                waiting[eventId] -= 1;
                usdc.safeTransfer(w.buyer, w.deposit);
                emit WaitlistLeft(eventId, w.buyer, w.deposit);
                if (prefix) h = i + 1;
                continue;
            }
            if (w.deposit >= price) {
                w.active = false;
                waitIndex[eventId][w.buyer] = 0;
                waiting[eventId] -= 1;
                if (prefix) h = i + 1;
                queueHead[eventId] = h;
                _settle(listingId, w.buyer, w.deposit);
                return;
            }
            prefix = false;
        }
        queueHead[eventId] = h;
    }

    /// @dev Cheapest active listing for the event at or under `maxPrice`, not sold by `buyer`; ties go to the oldest.
    function _cheapestListing(uint256 eventId, address buyer, uint256 maxPrice) private view returns (bool found, uint256 best) {
        uint256[] storage ids = _eventListings[eventId];
        uint256 bestPrice = maxPrice + 1;
        for (uint256 i; i < ids.length; ++i) {
            Listing storage l = listings[ids[i]];
            if (l.active && l.seller != buyer && l.price < bestPrice) (found, best, bestPrice) = (true, ids[i], l.price);
        }
    }

    /// @dev Atomic settlement from the buyer's deposit: the seller is paid minus the club royalty, the
    /// club gets the royalty, the buyer gets the change and the ticket, all in this one transaction.
    function _settle(uint256 listingId, address buyer, uint256 deposit) private {
        Listing storage l = listings[listingId];
        l.active = false;
        listingOf[l.tokenId] = 0;
        uint256 price = l.price;
        uint256 fee = (price * royaltyBps) / BPS;
        address club = _events[tickets[l.tokenId].eventId].issuer;

        usdc.safeTransfer(l.seller, price - fee);
        if (fee != 0) usdc.safeTransfer(club, fee);
        if (deposit > price) usdc.safeTransfer(buyer, deposit - price);
        ticket.transferFrom(address(this), buyer, l.tokenId); // hook re-checks the holding limit
        emit Sold(listingId, l.tokenId, l.seller, buyer, price, fee);
    }

    // ---------------------------------------------------------------- ABX transfer hook

    /// @inheritdoc IAbxTransferHook
    /// @dev Tickets move ONLY when this exchange moves them (mint, list, sale, cancel). A holder calling
    /// transferFrom themselves is refused. Used tickets (attendance badges) and voided tickets never move.
    function onTokenTransfer(uint256 tokenId, address from, address to, address operator, uint256) external {
        if (msg.sender != address(ticket)) revert NotTicket();
        if (operator != address(this)) revert TransfersLocked();
        TicketInfo storage t = tickets[tokenId];
        if (t.issuedAt == 0) revert NotOfficial();
        if (from != address(0) && t.checkedIn) revert AlreadyUsed();
        if (t.voided) revert Voided();
        uint256 e = t.eventId;
        if (from != address(0) && from != address(this)) held[e][from] -= 1;
        if (to != address(0) && to != address(this)) {
            if (++held[e][to] > maxHold) revert HoldLimit();
        }
    }

    // ---------------------------------------------------------------- door

    function _admit(uint256 tokenId, address holder, address by) private {
        TicketInfo storage t = tickets[tokenId];
        if (t.issuedAt == 0) revert NotOfficial();
        if (t.voided) revert Voided();
        if (t.checkedIn) revert AlreadyUsed();
        if (ticket.ownerOf(tokenId) != holder) revert NotHolder();
        t.checkedIn = true;
        _events[t.eventId].checkedIn += 1;
        attendance[holder] += 1;
        emit CheckedIn(tokenId, holder, by);
    }

    /// @notice Paid or exclusive events: a club officer checks a ticket in after verifying the holder's
    /// signed, 60-second QR pass. The ticket becomes a Proof-of-Attendance badge.
    function checkIn(uint256 tokenId, address holder) external {
        uint256 eventId = tickets[tokenId].eventId;
        if (!staff[msg.sender] && msg.sender != owner() && msg.sender != _events[eventId].issuer) revert NotStaff();
        _admit(tokenId, holder, msg.sender);
    }

    /// @notice Free or high-volume events: the student scans the rotating code on the venue screen,
    /// signed by the club or its door staff, and checks themselves in. Codes expire after 60 seconds.
    function selfCheckIn(uint256 tokenId, uint64 issuedAt, bytes calldata sig) external {
        TicketInfo storage t = tickets[tokenId];
        EventConfig storage e = _events[t.eventId];
        if (!e.selfCheckIn) revert SelfCheckInOff();
        if (block.timestamp > issuedAt + PASS_TTL || issuedAt > block.timestamp + 30) revert BadVenueCode();
        address signer = ECDSA.recover(MessageHashUtils.toEthSignedMessageHash(venueCodeHash(t.eventId, issuedAt)), sig);
        if (!staff[signer] && signer != e.issuer) revert BadVenueCode();
        _admit(tokenId, msg.sender, msg.sender);
    }

    /// @notice What the venue screen signs (as an Ethereum signed message) for self check-in.
    function venueCodeHash(uint256 eventId, uint64 issuedAt) public view returns (bytes32) {
        return keccak256(abi.encode(address(this), block.chainid, eventId, issuedAt));
    }

    // ---------------------------------------------------------------- views

    function eventCount() external view returns (uint256) {
        return _events.length;
    }

    function eventInfo(uint256 eventId) external view returns (EventConfig memory e, Tier[] memory tiers) {
        return (_events[eventId], _tiers[eventId]);
    }

    /// @notice Display fields for the on-chain ticket renderer.
    function eventMeta(uint256 eventId)
        external
        view
        returns (string memory title, string memory venue, string memory when, string memory tag, uint8 theme)
    {
        EventConfig storage e = _events[eventId];
        return (e.title, e.venue, e.when, e.tag, e.theme);
    }

    function eventTokens(uint256 eventId) external view returns (uint256[] memory) {
        return _eventTokens[eventId];
    }

    function listingCount() external view returns (uint256) {
        return listings.length;
    }

    function activeListings(uint256 start, uint256 count)
        external
        view
        returns (uint256[] memory ids, Listing[] memory out)
    {
        uint256 end = start + count;
        if (end > listings.length) end = listings.length;
        uint256 n;
        for (uint256 i = start; i < end; ++i) if (listings[i].active) ++n;
        ids = new uint256[](n);
        out = new Listing[](n);
        uint256 j;
        for (uint256 i = start; i < end; ++i) {
            if (listings[i].active) {
                (ids[j], out[j]) = (i, listings[i]);
                ++j;
            }
        }
    }

    /// @notice 1-based place in the event's line, or 0 if not waiting.
    function waitlistPosition(uint256 eventId, address buyer) external view returns (uint256 pos) {
        uint256 idx = waitIndex[eventId][buyer];
        if (idx == 0) return 0;
        WaitEntry[] storage q = _queue[eventId];
        for (uint256 i = queueHead[eventId]; i < idx; ++i) if (q[i].active) ++pos;
    }

    /// @notice Deposit held for `buyer` in the event's line (0 if not waiting).
    function waitlistDeposit(uint256 eventId, address buyer) external view returns (uint256) {
        uint256 idx = waitIndex[eventId][buyer];
        return idx == 0 ? 0 : _queue[eventId][idx - 1].deposit;
    }

    /// @notice Token ids in [start, start+count) currently held by `holder` (listed ones excluded).
    function ticketsOf(address holder, uint256 start, uint256 count) external view returns (uint256[] memory ids) {
        uint256 end = start + count;
        uint256 next = ticket.nextTokenId();
        if (end > next) end = next;
        uint256[] memory buf = new uint256[](end > start ? end - start : 0);
        uint256 n;
        for (uint256 id = start; id < end; ++id) {
            if (tickets[id].issuedAt == 0) continue;
            try ticket.ownerOf(id) returns (address o) {
                if (o == holder) buf[n++] = id;
            } catch {}
        }
        ids = new uint256[](n);
        for (uint256 i; i < n; ++i) ids[i] = buf[i];
    }
}
