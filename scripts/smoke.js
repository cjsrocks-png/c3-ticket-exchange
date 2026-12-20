const { ethers } = require("hardhat");
async function main() {
  const { EX, USDC, TICKET } = process.env;
  const [, a] = await ethers.getSigners();
  const usdc = await ethers.getContractAt("TestUSDC", USDC, a);
  const ex = await ethers.getContractAt("TicketExchange", EX, a);
  await (await usdc.faucet()).wait();
  await (await usdc.approve(EX, ethers.MaxUint256)).wait();
  await (await ex.buyPrimary(2)).wait();
  const t = await ethers.getContractAt(["function ownerOf(uint256) view returns (address)","function tokenURI(uint256) view returns (string)"], TICKET);
  console.log("owner of #0:", await t.ownerOf(0), "buyer:", a.address);
  console.log("ticket:", JSON.stringify(await ex.tickets(0), (k, v) => typeof v === "bigint" ? v.toString() : v));
}
main().catch((e) => { console.error(e); process.exit(1); });
