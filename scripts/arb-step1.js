// Arbitrum Sepolia, step 1: test USDC + ticket renderer (the ABX collection needs the renderer address).
const { ethers } = require("hardhat");
const { keys, save } = require("./arb-common");
async function main() {
  const { osa } = keys();
  const usdc = await (await ethers.getContractFactory("TestUSDC", osa)).deploy(); await usdc.waitForDeployment();
  const renderer = await (await ethers.getContractFactory("TicketRenderer", osa)).deploy(); await renderer.waitForDeployment();
  save({ network: "arbitrum-sepolia", chainId: 421614, usdc: usdc.target, renderer: renderer.target, osa: osa.address });
  console.log(JSON.stringify({ usdc: usdc.target, renderer: renderer.target }));
}
main().catch((e) => { console.error(e.shortMessage || e.message); process.exit(1); });
