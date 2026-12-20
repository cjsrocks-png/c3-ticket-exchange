const { ethers } = require("hardhat");
const U = (n) => ethers.parseUnits(String(n), 6);
async function main() {
  const [owner, alice, bob] = await ethers.getSigners();
  const usdc = await (await ethers.getContractFactory("TestUSDC")).deploy();
  const ticket = await (await ethers.getContractFactory("MockTicket")).deploy();
  const ex = await (await ethers.getContractFactory("TicketExchange")).deploy(owner.address, ticket.target, usdc.target, owner.address);
  await ticket.setMinter(ex.target);
  await ex.configureEvent(0, U(150), U(150), 300, 2, true);
  await ex.configureEvent(1, U(425), U(425), 120, 1, true);
  await ex.configureEvent(2, U(45), U(45), 30, 2, true);
  for (const s of [alice, bob]) {
    await usdc.connect(s).faucet();
    await usdc.connect(s).approve(ex.target, ethers.MaxUint256);
    await ticket.connect(s).setApprovalForAll(ex.target, true);
  }
  await ex.connect(alice).buyPrimary(0, 2);
  await ex.connect(alice).buyPrimary(2, 1);
  await ex.connect(alice).list(0, U(140));
  await ex.connect(alice).list(2, U(40));
  console.log(JSON.stringify({ usdc: usdc.target, ticket: ticket.target, exchange: ex.target, alice: alice.address, bob: bob.address }));
}
main().catch((e) => { console.error(e); process.exit(1); });
