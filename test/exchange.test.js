const { expect } = require("chai");
const { ethers } = require("hardhat");
const U = (n) => ethers.parseUnits(String(n), 6);
const CBS = 1n, MBA = 2n, SNOW = 1n << 8n;

describe("C³ TicketExchange", () => {
  let osa, platform, exbo, snow, alice, bob, carol, dave, door, outsider, hbs, usdc, ticket, ex, renderer;
  const GALA = 0, MIXER = 1;
  const bal = (s) => usdc.balanceOf(s.address ?? s);
  const ev = (o = {}) => ({ capacity: 4, floorBps: 5000, transferDeadline: 0, audience: CBS, selfCheckIn: false, theme: 0,
    title: "CBS WINTER GALA", venue: "MoMA", when: "SAT 20 FEB 2027", tag: "BLACK TIE", ...o });
  const tier = (price, until, endsAt = 0) => ({ price, until, endsAt });
  const now = async () => (await ethers.provider.getBlock("latest")).timestamp;
  const skip = async (s) => { await ethers.provider.send("evm_increaseTime", [s]); await ethers.provider.send("evm_mine"); };

  beforeEach(async () => {
    [osa, platform, exbo, snow, alice, bob, carol, dave, door, outsider, hbs] = await ethers.getSigners();
    usdc = await (await ethers.getContractFactory("TestUSDC")).deploy();
    ticket = await (await ethers.getContractFactory("MockTicket")).deploy();
    ex = await (await ethers.getContractFactory("TicketExchange")).deploy(osa.address, ticket.target, usdc.target, platform.address);
    renderer = await (await ethers.getContractFactory("TicketRenderer")).deploy();
    await ticket.setMinter(ex.target);
    await ticket.setHook(ex.target);
    await ex.setIssuer(exbo.address, true, "ExBo");
    await ex.setIssuer(snow.address, true, "Snow Sports");
    await ex.setStaff(door.address, true);
    await ex.setCredentials([alice.address, bob.address, carol.address, dave.address], CBS | MBA);
    await ex.setCredentials([hbs.address], MBA);
    // Gala: $150 face, resale floor 50% of face, 4 seats, CBS students only
    await ex.connect(exbo).createEvent(ev(), [tier(U(150), 4)]);
    // Free MBA mixer with venue-screen self check-in, open to all MBA students
    await ex.connect(exbo).createEvent(ev({ capacity: 50, audience: MBA, selfCheckIn: true, title: "MBA MIXER" }), [tier(0, 50)]);
    for (const s of [exbo, alice, bob, carol, dave, outsider, hbs]) {
      await usdc.connect(s).faucet();
      await usdc.connect(s).approve(ex.target, ethers.MaxUint256);
      await ticket.connect(s).setApprovalForAll(ex.target, true);
    }
  });

  describe("organizers", () => {
    it("only OSA-approved clubs can create events, from a valid template", async () => {
      await expect(ex.connect(alice).createEvent(ev(), [tier(U(10), 4)])).to.be.revertedWithCustomError(ex, "NotIssuer");
      await expect(ex.connect(exbo).createEvent(ev(), [tier(U(10), 3)])).to.be.revertedWithCustomError(ex, "BadInput");
      await expect(ex.connect(exbo).createEvent(ev(), [tier(U(10), 3), tier(U(20), 3), tier(U(25), 4)])).to.be.revertedWithCustomError(ex, "BadInput");
      await expect(ex.connect(alice).setIssuer(bob.address, true, "x")).to.be.revertedWithCustomError(ex, "OwnableUnauthorizedAccount");
      await ex.setIssuer(alice.address, true, "New club");
      await ex.connect(alice).createEvent(ev(), [tier(U(10), 4)]);
    });

    it("only the issuing club can open or close its sales", async () => {
      await expect(ex.connect(snow).setSaleOpen(GALA, false)).to.be.revertedWithCustomError(ex, "NotIssuer");
      await ex.connect(exbo).setSaleOpen(GALA, false);
      await expect(ex.connect(alice).buyPrimary(GALA)).to.be.revertedWithCustomError(ex, "SaleClosed");
    });
  });

  describe("primary sale", () => {
    it("mints a numbered ticket; the club gets 98% and C³ gets 2%", async () => {
      const x0 = await bal(exbo);
      await ex.connect(alice).buyPrimary(GALA);
      await ex.connect(bob).buyPrimary(GALA);
      expect(await ticket.ownerOf(1)).to.equal(bob.address);
      const t = await ex.tickets(1);
      expect(t.serial).to.equal(2n);
      expect(t.face).to.equal(U(150));
      expect(await bal(platform)).to.equal(U(6));
      expect((await bal(exbo)) - x0).to.equal(U(294));
    });

    it("tiers advance by count and by time; a ticket's face value is what was paid", async () => {
      const t0 = await now();
      await ex.connect(exbo).createEvent(ev(), [tier(U(15), 1), tier(U(20), 3, t0 + 3600), tier(U(25), 4)]);
      await ex.connect(alice).buyPrimary(2);
      expect((await ex.currentTier(2)).price).to.equal(U(20));
      await ex.connect(bob).buyPrimary(2);
      await skip(3700);
      expect((await ex.currentTier(2)).price).to.equal(U(25));
      await ex.connect(carol).buyPrimary(2);
      expect((await ex.tickets(0)).face).to.equal(U(15));
      expect((await ex.tickets(1)).face).to.equal(U(20));
      expect((await ex.tickets(2)).face).to.equal(U(25));
      expect(await ex.maxFace(2)).to.equal(U(25));
      await expect(ex.connect(bob).list(1, U(21))).to.be.revertedWithCustomError(ex, "AboveCap"); // capped at what he paid
    });

    it("free RSVPs cost nothing", async () => {
      const before = await bal(alice);
      await ex.connect(alice).buyPrimary(MIXER);
      expect(await bal(alice)).to.equal(before);
      expect((await ex.tickets(0)).face).to.equal(0n);
    });

    it("enforces capacity and 1 ticket per event", async () => {
      await ex.connect(alice).buyPrimary(GALA);
      await expect(ex.connect(alice).buyPrimary(GALA)).to.be.revertedWithCustomError(ex, "HoldLimit");
      await ex.connect(bob).buyPrimary(GALA);
      await ex.connect(carol).buyPrimary(GALA);
      await ex.connect(dave).buyPrimary(GALA);
      await ex.setCredentials([door.address], CBS);
      await expect(ex.connect(door).buyPrimary(GALA)).to.be.revertedWithCustomError(ex, "SoldOut");
    });
  });

  describe("who can buy", () => {
    it("CBS-only events refuse outsiders and other schools, on first sale and in the resale line", async () => {
      await expect(ex.connect(outsider).buyPrimary(GALA)).to.be.revertedWithCustomError(ex, "NotEligible");
      await expect(ex.connect(hbs).buyPrimary(GALA)).to.be.revertedWithCustomError(ex, "NotEligible");
      await expect(ex.connect(hbs).joinWaitlist(GALA, U(150))).to.be.revertedWithCustomError(ex, "NotEligible");
    });

    it("an all-MBA event admits other schools' MBA students; club-members-only works too", async () => {
      await ex.connect(hbs).buyPrimary(MIXER);
      await expect(ex.connect(outsider).buyPrimary(MIXER)).to.be.revertedWithCustomError(ex, "NotEligible");
      await ex.connect(snow).createEvent(ev({ audience: SNOW, title: "SKI TRIP" }), [tier(U(425), 4)]);
      await expect(ex.connect(alice).buyPrimary(2)).to.be.revertedWithCustomError(ex, "NotEligible");
      await ex.setCredentials([alice.address], CBS | MBA | SNOW);
      await ex.connect(alice).buyPrimary(2);
    });
  });

  describe("resale price band", () => {
    beforeEach(async () => { await ex.connect(alice).buyPrimary(GALA); });

    it("refuses a markup and a below-floor ($1 + Venmo) listing", async () => {
      await expect(ex.connect(alice).list(0, U(151))).to.be.revertedWithCustomError(ex, "AboveCap");
      await expect(ex.connect(alice).list(0, U(1))).to.be.revertedWithCustomError(ex, "BelowFloor");
      await expect(ex.connect(alice).list(0, U(74.99))).to.be.revertedWithCustomError(ex, "BelowFloor");
      await ex.connect(alice).list(0, U(75));
    });

    it("tickets can't be sent directly, and the transfer deadline closes resale", async () => {
      await expect(ticket.connect(alice).transferFrom(alice.address, bob.address, 0)).to.be.revertedWithCustomError(ex, "TransfersLocked");
      await ex.connect(exbo).createEvent(ev({ transferDeadline: (await now()) + 100 }), [tier(U(10), 4)]);
      await ex.connect(bob).buyPrimary(2);
      await skip(200);
      await expect(ex.connect(bob).list(1, U(10))).to.be.revertedWithCustomError(ex, "TransferWindowClosed");
      await expect(ex.connect(carol).joinWaitlist(2, U(10))).to.be.revertedWithCustomError(ex, "TransferWindowClosed");
    });
  });

  describe("FIFO line with willingness to pay", () => {
    beforeEach(async () => { await ex.connect(alice).buyPrimary(GALA); });

    it("class demo: $100 listing goes to first in line; seller $98, club $2, $50 of the $150 deposit back", async () => {
      await ex.connect(bob).joinWaitlist(GALA, U(150));
      await ex.connect(carol).joinWaitlist(GALA, U(150));
      const [a0, b0, c0] = [await bal(alice), await bal(bob), await bal(exbo)];
      await expect(ex.connect(alice).list(0, U(100))).to.emit(ex, "Sold").withArgs(0, 0, alice.address, bob.address, U(100), U(2));
      expect(await ticket.ownerOf(0)).to.equal(bob.address);
      expect((await bal(alice)) - a0).to.equal(U(98));
      expect((await bal(exbo)) - c0).to.equal(U(2));
      expect((await bal(bob)) - b0).to.equal(U(50));
      expect(await ex.waitlistPosition(GALA, carol.address)).to.equal(1n);
    });

    it("a buyer whose deposit is too low is passed over but keeps their place", async () => {
      await ex.connect(bob).joinWaitlist(GALA, U(80));
      await ex.connect(carol).joinWaitlist(GALA, U(150));
      await ex.connect(alice).list(0, U(120));
      expect(await ticket.ownerOf(0)).to.equal(carol.address);
      expect(await ex.waitlistPosition(GALA, bob.address)).to.equal(1n);
      await ex.connect(dave).buyPrimary(GALA);
      await ex.connect(dave).list(1, U(80));
      expect(await ticket.ownerOf(1)).to.equal(bob.address);
    });

    it("joining matches the cheapest listing within your price at once, never your own", async () => {
      await ex.connect(alice).list(0, U(140));
      await ex.connect(bob).buyPrimary(GALA);
      await ex.connect(bob).list(1, U(90));
      await ex.connect(carol).joinWaitlist(GALA, U(100));
      expect(await ticket.ownerOf(1)).to.equal(carol.address);
      await ex.connect(alice).joinWaitlist(GALA, U(150)); // her own $140 listing is skipped: she queues
      expect(await ex.waitlistPosition(GALA, alice.address)).to.equal(1n);
      expect(await ticket.ownerOf(0)).to.equal(ex.target);
    });

    it("deposits can't exceed the highest face value; leaving refunds in full", async () => {
      await expect(ex.connect(bob).joinWaitlist(GALA, U(151))).to.be.revertedWithCustomError(ex, "AboveCap");
      const b0 = await bal(bob);
      await ex.connect(bob).joinWaitlist(GALA, U(120));
      expect(await ex.waitlistDeposit(GALA, bob.address)).to.equal(U(120));
      await ex.connect(bob).leaveWaitlist(GALA);
      expect(await bal(bob)).to.equal(b0);
    });

    it("skips and refunds buyers who are no longer eligible", async () => {
      await ex.connect(bob).joinWaitlist(GALA, U(150));
      await ex.connect(carol).joinWaitlist(GALA, U(150));
      await ex.setCredentials([bob.address], 0);
      const b0 = await bal(bob);
      await ex.connect(alice).list(0, U(100));
      expect(await ticket.ownerOf(0)).to.equal(carol.address);
      expect((await bal(bob)) - b0).to.equal(U(150));
    });
  });

  describe("door and attendance badges", () => {
    beforeEach(async () => { await ex.connect(alice).buyPrimary(GALA); });

    it("check-in turns the ticket into a non-transferable Proof-of-Attendance badge", async () => {
      await expect(ex.connect(alice).checkIn(0, alice.address)).to.be.revertedWithCustomError(ex, "NotStaff");
      await ex.connect(door).checkIn(0, alice.address);
      await expect(ex.connect(door).checkIn(0, alice.address)).to.be.revertedWithCustomError(ex, "AlreadyUsed");
      await expect(ex.connect(alice).list(0, U(100))).to.be.revertedWithCustomError(ex, "AlreadyUsed");
      expect(await ex.attendance(alice.address)).to.equal(1n);
      expect((await ex.eventInfo(GALA)).e.checkedIn).to.equal(1n);
      const img = (await renderer.render(ticket.target, 0, ethers.encodeBytes32String("image")))[1];
      expect(ethers.toUtf8String(img)).to.include("PROOF OF ATTENDANCE").and.include("CBS WINTER GALA");
      const traits = ethers.toUtf8String((await renderer.render(ticket.target, 0, ethers.encodeBytes32String("attributes")))[1]);
      expect(JSON.parse(traits).find((x) => x.trait_type === "Status").value).to.equal("Proof of Attendance");
    });

    it("the issuing club can check in at its own door; other clubs can't", async () => {
      await expect(ex.connect(snow).checkIn(0, alice.address)).to.be.revertedWithCustomError(ex, "NotStaff");
      await ex.connect(exbo).checkIn(0, alice.address);
    });

    it("free events: self check-in with the venue screen's signed, 60-second code", async () => {
      await ex.connect(bob).buyPrimary(MIXER); // token 1
      const code = async (signer, ts) => signer.signMessage(ethers.getBytes(await ex.venueCodeHash(MIXER, ts)));
      let ts = await now();
      await expect(ex.connect(bob).selfCheckIn(1, ts, await code(alice, ts))).to.be.revertedWithCustomError(ex, "BadVenueCode");
      await expect(ex.connect(alice).selfCheckIn(0, ts, await code(door, ts))).to.be.revertedWithCustomError(ex, "SelfCheckInOff");
      await expect(ex.connect(bob).selfCheckIn(1, ts - 120, await code(door, ts - 120))).to.be.revertedWithCustomError(ex, "BadVenueCode");
      ts = await now();
      await expect(ex.connect(bob).selfCheckIn(1, ts, await code(door, ts))).to.emit(ex, "CheckedIn").withArgs(1, bob.address, bob.address);
    });
  });

  describe("cancellation", () => {
    it("refunds face value from the club to every holder, listed or not; voids tickets; returns deposits", async () => {
      await ex.connect(alice).buyPrimary(GALA);
      await ex.connect(bob).buyPrimary(GALA);
      await ex.connect(carol).buyPrimary(GALA);
      await ex.connect(door).checkIn(2, carol.address); // already attended: keeps the badge, no refund
      await ex.connect(alice).list(0, U(100));
      await ex.connect(dave).joinWaitlist(GALA, U(60));
      const [a0, b0, c0, d0, x0] = [await bal(alice), await bal(bob), await bal(carol), await bal(dave), await bal(exbo)];
      await expect(ex.connect(snow).cancelEvent(GALA)).to.be.revertedWithCustomError(ex, "NotIssuer");
      await expect(ex.connect(exbo).cancelEvent(GALA)).to.emit(ex, "EventCancelled").withArgs(GALA, U(300));
      expect((await bal(alice)) - a0).to.equal(U(150));
      expect((await bal(bob)) - b0).to.equal(U(150));
      expect(await bal(carol)).to.equal(c0);
      expect((await bal(dave)) - d0).to.equal(U(60));
      expect(x0 - (await bal(exbo))).to.equal(U(300));
      expect((await ex.tickets(1)).voided).to.equal(true);
      await expect(ex.connect(bob).list(1, U(100))).to.be.revertedWithCustomError(ex, "Voided");
      await expect(ex.connect(door).checkIn(1, bob.address)).to.be.revertedWithCustomError(ex, "Voided");
      await expect(ex.connect(dave).buyPrimary(GALA)).to.be.revertedWithCustomError(ex, "EventIsCancelled");
      const img = ethers.toUtf8String((await renderer.render(ticket.target, 1, ethers.encodeBytes32String("image")))[1]);
      expect(img).to.include("CANCELLED");
    });
  });
});
