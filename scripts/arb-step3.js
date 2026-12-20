// Arbitrum Sepolia, step 3: a test student claims faucet USDC and buys Gala ticket #001 (a real mint on Arbiscan).
const { ethers } = require("hardhat");
const { keys, load, save } = require("./arb-common");
async function main() {
  const { studentA } = keys(); const d = load();
  const usdc = new ethers.Contract(d.usdc, ["function faucet()", "function approve(address,uint256) returns (bool)"], studentA);
  const ex = await ethers.getContractAt("TicketExchange", d.exchange, studentA);
  await (await usdc.faucet()).wait();
  await (await usdc.approve(d.exchange, ethers.parseUnits("150", 6))).wait();
  const r = await (await ex.buyPrimary(0)).wait();
  save({ sampleBuyTx: r.hash });
  console.log(JSON.stringify({ sampleBuyTx: r.hash }));
}
main().catch((e) => { console.error(e.shortMessage || e.message); process.exit(1); });
