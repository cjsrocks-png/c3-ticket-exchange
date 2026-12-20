// Moves test ETH from Ethereum Sepolia to Arbitrum Sepolia through Arbitrum's official Inbox.
// Usage: node scripts/bridge-to-arb.js [--send]   (without --send it only checks and previews)
const { ethers } = require("ethers");
const fs = require("fs");
const L1 = new ethers.JsonRpcProvider("https://ethereum-sepolia-rpc.publicnode.com");
const INBOX = "0xaAe29B0366299461418F5324a79Afc425BE5ae21"; // Arbitrum Sepolia Inbox on Ethereum Sepolia
(async () => {
  const key = fs.readFileSync(__dirname + "/../.env", "utf8").match(/^ABX_DEPLOYER_PK=(0x[0-9a-fA-F]{64})$/m)[1];
  const w = new ethers.Wallet(key, L1);
  const inbox = new ethers.Contract(INBOX, ["function bridge() view returns (address)", "function depositEth() payable returns (uint256)"], w);
  const bridge = new ethers.Contract(await inbox.bridge(), ["function rollup() view returns (address)"], L1);
  const rollup = new ethers.Contract(await bridge.rollup(), ["function chainId() view returns (uint256)"], L1);
  const chainId = await rollup.chainId();
  const bal = await L1.getBalance(w.address);
  console.log("wallet", w.address, "Sepolia balance", ethers.formatEther(bal), "ETH");
  console.log("inbox", INBOX, "→ rollup chainId", chainId.toString(), chainId === 421614n ? "(Arbitrum Sepolia ✓)" : "(NOT Arbitrum Sepolia ✗)");
  if (chainId !== 421614n) process.exit(1);
  const amount = ethers.parseEther("0.045");
  if (!process.argv.includes("--send")) return console.log("preview: would deposit", ethers.formatEther(amount), "ETH to Arbitrum Sepolia");
  if (bal < amount + ethers.parseEther("0.002")) return console.log("not enough yet");
  const tx = await inbox.depositEth({ value: amount });
  console.log("deposit tx", tx.hash); await tx.wait(); console.log("confirmed on Sepolia; arrives on Arbitrum Sepolia in ~10-15 min");
})().catch((e) => { console.error(e.shortMessage || e.message); process.exit(1); });
