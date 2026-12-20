// Deploys the test USDC and the ticket renderer (before the ABX collection, which needs the renderer address).
const { ethers } = require("hardhat");
async function main() {
  const usdc = await (await ethers.getContractFactory("TestUSDC")).deploy();
  const renderer = await (await ethers.getContractFactory("TicketRenderer")).deploy();
  await usdc.waitForDeployment(); await renderer.waitForDeployment();
  console.log(JSON.stringify({ usdc: usdc.target, renderer: renderer.target }));
}
main().catch((e) => { console.error(e); process.exit(1); });
