// Arbitrum Sepolia, step 2: exchange (owner = OSA = deployer, C³ fee to the deployer), 3 clubs, 4 events.
const { ethers } = require("hardhat");
const { keys, load, save } = require("./arb-common");
const U = (n) => ethers.parseUnits(String(n), 6);
const CBS = 1n, MBA = 2n;
async function main() {
  const { osa, exbo, snow, wine, studentA } = keys();
  const d = load();
  for (const w of [exbo, snow, wine, studentA]) { // a little test ETH for gas
    if ((await ethers.provider.getBalance(w.address)) < ethers.parseEther("0.001")) await (await osa.sendTransaction({ to: w.address, value: ethers.parseEther("0.002") })).wait();
  }
  const ex = await (await ethers.getContractFactory("TicketExchange", osa)).deploy(osa.address, d.ticket, d.usdc, osa.address);
  await ex.waitForDeployment();
  await (await ex.setIssuer(exbo.address, true, "ExBo")).wait();
  await (await ex.setIssuer(snow.address, true, "Snow Sports Club")).wait();
  await (await ex.setIssuer(wine.address, true, "Wine Society")).wait();
  await (await ex.setStaff(osa.address, true)).wait();
  await (await ex.setCredentials([studentA.address], CBS | MBA)).wait();
  const ev = (o) => ({ floorBps: 5000, transferDeadline: 0, audience: CBS, selfCheckIn: false, theme: 0, tag: "ADMIT ONE", ...o });
  const t = (price, until) => ({ price: U(price), until, endsAt: 0 });
  await (await ex.connect(exbo).createEvent(ev({ capacity: 300, theme: 0, title: "CBS WINTER GALA", venue: "The Museum of Modern Art", when: "SAT 20 FEB 2027 · 8 PM", tag: "BLACK TIE" }), [t(150, 300)])).wait();
  await (await ex.connect(snow).createEvent(ev({ capacity: 120, theme: 1, title: "CBS SKI TRIP", venue: "Killington, Vermont", when: "29-31 JAN 2027", tag: "BUS + LODGING" }), [t(425, 120)])).wait();
  await (await ex.connect(wine).createEvent(ev({ capacity: 30, theme: 2, title: "WINE CLASS", venue: "Geffen Hall, Columbia", when: "THU 4 FEB 2027 · 7 PM", tag: "TASTING" }), [t(40, 10), t(45, 25), t(50, 30)])).wait();
  await (await ex.connect(exbo).createEvent(ev({ capacity: 200, theme: 3, audience: MBA, selfCheckIn: true, title: "MBA MIXER", venue: "Geffen Hall Atrium", when: "FRI 29 JAN 2027 · 6 PM", tag: "FREE RSVP" }), [t(0, 200)])).wait();
  save({ exchange: ex.target, clubs: { ExBo: exbo.address, "Snow Sports Club": snow.address, "Wine Society": wine.address }, sampleStudent: studentA.address });
  console.log(JSON.stringify({ exchange: ex.target }));
}
main().catch((e) => { console.error(e.shortMessage || e.message); process.exit(1); });
