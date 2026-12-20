// Deploys the C³ exchange for an existing ABX collection and sets up the class demo:
// OSA approves three clubs as issuers and grants student credentials; each club creates its events.
const { ethers } = require("hardhat");
const U = (n) => ethers.parseUnits(String(n), 6);
const CBS = 1n, MBA = 2n;
async function main() {
  const { TICKET, USDC } = process.env;
  const s = await ethers.getSigners();
  const [osa, studentA, studentB, staff, studentC, exbo, , snow, wine, platform] = s;
  const ex = await (await ethers.getContractFactory("TicketExchange")).deploy(osa.address, TICKET, USDC, platform.address);
  await ex.waitForDeployment();
  await (await ex.setIssuer(exbo.address, true, "ExBo")).wait();
  await (await ex.setIssuer(snow.address, true, "Snow Sports Club")).wait();
  await (await ex.setIssuer(wine.address, true, "Wine Society")).wait();
  await (await ex.setStaff(staff.address, true)).wait();
  await (await ex.setCredentials([studentA.address, studentB.address, studentC.address], CBS | MBA)).wait();
  const ev = (o) => ({ floorBps: 5000, transferDeadline: 0, audience: CBS, selfCheckIn: false, theme: 0, tag: "ADMIT ONE", ...o });
  const t = (price, until) => ({ price: U(price), until, endsAt: 0 });
  await (await ex.connect(exbo).createEvent(ev({ capacity: 300, theme: 0, title: "CBS WINTER GALA", venue: "The Museum of Modern Art", when: "SAT 20 FEB 2027 · 8 PM", tag: "BLACK TIE" }), [t(150, 300)])).wait();
  await (await ex.connect(snow).createEvent(ev({ capacity: 120, theme: 1, title: "CBS SKI TRIP", venue: "Killington, Vermont", when: "29-31 JAN 2027", tag: "BUS + LODGING" }), [t(425, 120)])).wait();
  await (await ex.connect(wine).createEvent(ev({ capacity: 30, theme: 2, title: "WINE CLASS", venue: "Geffen Hall, Columbia", when: "THU 4 FEB 2027 · 7 PM", tag: "TASTING" }), [t(40, 10), t(45, 25), t(50, 30)])).wait();
  await (await ex.connect(exbo).createEvent(ev({ capacity: 200, theme: 3, audience: MBA, selfCheckIn: true, title: "MBA MIXER", venue: "Geffen Hall Atrium", when: "FRI 29 JAN 2027 · 6 PM", tag: "FREE RSVP" }), [t(0, 200)])).wait();
  console.log(JSON.stringify({ exchange: ex.target }));
}
main().catch((e) => { console.error(e); process.exit(1); });
