// Gives Students A, B, C, the outside wallet and the three club treasuries 1,000 test USDC each (local demo).
const { ethers } = require("hardhat");
async function main() {
  const s = await ethers.getSigners();
  for (const w of [s[1], s[2], s[4], s[6], s[5], s[7], s[8]]) {
    const usdc = await ethers.getContractAt("TestUSDC", process.env.USDC, w);
    if ((await usdc.balanceOf(w.address)) === 0n) await (await usdc.faucet()).wait();
  }
  console.log("funded");
}
main().catch((e) => { console.error(e); process.exit(1); });
