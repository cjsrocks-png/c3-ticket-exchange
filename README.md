# C³ · Campus Ticket Exchange (class project)

A decentralized campus ticket exchange and Proof-of-Attendance protocol, piloted at Columbia Business School and built on ABX.
OSA-approved clubs launch NFT tickets from a standard template, with proceeds going straight to the club treasury. Students resell at or below face value through a first-come line, and every ticket becomes a soulbound attendance badge after check-in.
Network: Arbitrum (Arbitrum Sepolia for testing). The demo runs on a local copy of Arbitrum Sepolia with ABX's real contracts. USDC here is play money.

## Live on Arbitrum Sepolia
| Contract | Arbiscan |
|---|---|
| C³ exchange (sales, resale line, check-in, clubs, credentials) | https://sepolia.arbiscan.io/address/0xeb7148Af2a65480dB67945417d92B49e6d04E880 |
| C3 Campus Tickets (ABX ERC-721, on-chain art) | https://sepolia.arbiscan.io/address/0x5666abE4BAa69FB88a9f4ADDA4135Fc0dc46ce40 |
| Ticket renderer | https://sepolia.arbiscan.io/address/0xEa5938A6901deF38A1E656541f6804F92efA28F3 |
| Test USDC (faucet) | https://sepolia.arbiscan.io/address/0xA398D5f4699615160e8Db92861434064Dd278652 |
| Sample purchase: Gala ticket #001 | https://sepolia.arbiscan.io/tx/0xd8c937565543d76ab89605f3586453ad759555118421b51c105e2269be82cfb2 |

Three OSA-approved clubs (ExBo, Snow Sports Club, Wine Society) each created their events on-chain. All addresses are in `deployments/arbitrum-sepolia.json`. To use the live contracts from the site, run `npm run site` and open http://localhost:5173/?net=arbitrum-sepolia with MetaMask on Arbitrum Sepolia.

## Run the demo
Run each command in its own terminal, in order:

```bash
npm run chain   # 1. local copy of Arbitrum Sepolia (keep it running)
```

```bash
npm run demo    # 2. deploys everything and creates 4 events; demo wallets get 1,000 test USDC
```

```bash
npm run site    # 3. open http://localhost:5173
```

Running `npm run demo` again gives a clean slate. Switch wallets with the menu at the top right: students, Door staff, the three clubs, and OSA.

## Demo script
1. **Student A** buys a CBS Winter Gala ticket ($150). Ticket #001 is minted. ExBo receives $147 and C³ $3, in the same transaction.
2. **Student B**, then **Student C**: **Marketplace → Join the line** for the Gala, each with a $150 max deposit.
3. **Student A**: **My Tickets → Sell**. $1 is refused (the floor is $75). List at $100. It sells instantly to B, first in line: A gets $98, ExBo gets $2, and B gets $50 of the deposit back.
4. **Outsider** (no CBS credential): every Buy and Join button says "Not eligible".
5. **Student A** buys a Wine Class ticket: Early Bird $40, rising to $45 and then $50 as tickets sell.
6. **Student C** RSVPs free to the MBA Mixer. **Door staff → Door → Venue screen** shows a rotating code. Then **Student C → My Tickets → Check in at the venue** turns the ticket into a Proof-of-Attendance badge.
7. **Student B → Entry pass** (signed QR, refreshes every 15 s). **Door staff → Door → Scan the pass on screen → Admit**. The Gala ticket becomes B's badge, and a second scan is refused.
8. **ExBo** (club): the **Club dashboard** shows treasury, revenue after the 2% C³ fee, royalties, show rate and a holder list. **Create event** launches a new event. **Cancel event** refunds every holder face value from the club treasury and voids the tickets.
9. **OSA**: approve or revoke clubs, and grant soulbound credentials (CBS student, MBA, alumni, club member).

`npx hardhat run scripts/bypass-check.js --network localhost` tries to break the rules by calling the contracts directly: a direct send, safeTransferFrom, a $1 listing, a listing above face, and an outsider joining the line and buying. All 6 are refused. `npm test` runs 19 contract tests.

## Rules the contracts enforce
- Only OSA-approved clubs issue tickets. Primary proceeds go straight to the club, minus C³'s flat 2%. C³ takes nothing on resale.
- Price tiers (Early Bird / General / Day-Of) advance automatically by count or time. A ticket's face value is what was paid.
- Per-event buyer restrictions (club members, CBS students, all MBA, alumni, public) apply to first sale and resale.
- Tickets move only through the exchange (ABX transfer hook): no direct sends.
- Resale price between the club's floor (50% of face in the demo) and face value, via a first-in, first-out line with a willingness-to-pay deposit. The seller never picks the buyer. 2% of each resale goes to the club.
- One ticket per event per wallet. Optional resale deadline.
- Check-in by a staff-scanned signed pass (valid < 60 s) or venue-screen self check-in. Checked-in tickets are soulbound badges.
- Cancellation refunds face value from the club treasury to every current holder and voids the tickets.

## What's where
| Piece | File |
|---|---|
| Ticket collection | ABX SeriesCode (ERC-721), deployed by `abx deploy-code` |
| Ticket and badge image + traits drawn on-chain | `contracts/TicketRenderer.sol` |
| Clubs, credentials, tiers, sales, FIFO resale line, floor and cap, fees, transfer lock (ABX hook), check-in, cancellation | `contracts/TicketExchange.sol` |
| Test USDC with a faucet | `contracts/TestUSDC.sol` |
| Website (Events, Marketplace, My Tickets, Door, Club dashboard, OSA) | `site/index.html`, `site/config.js` |
| Tests | `test/exchange.test.js` |

## Not built yet
Guest +1 tickets, email wallets with a gas paymaster, separate SBT contracts (credentials are a soulbound registry inside the exchange), and loyalty perks. 

Logo: `site/brand/mark.svg` is an original placeholder C³ monogram.

Not audited. Don't use with real money.
