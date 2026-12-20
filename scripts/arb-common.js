// Test-only wallets for the Arbitrum Sepolia deploy. Keys live in .env (git-ignored) and are never printed.
const fs = require("fs");
const { ethers } = require("hardhat");
const ENV = __dirname + "/../.env";
const ROLES = ["EXBO", "SNOW", "WINE", "STUDENT_A"];
function keys() {
  let env = fs.readFileSync(ENV, "utf8");
  for (const r of ROLES) if (!new RegExp(`^ARB_${r}_PK=`, "m").test(env)) env += `ARB_${r}_PK=${ethers.Wallet.createRandom().privateKey}\n`;
  fs.writeFileSync(ENV, env, { mode: 0o600 });
  const get = (n) => env.match(new RegExp(`^${n}=(0x[0-9a-fA-F]{64})$`, "m"))[1];
  const p = ethers.provider;
  return { osa: new ethers.Wallet(get("ABX_DEPLOYER_PK"), p), exbo: new ethers.Wallet(get("ARB_EXBO_PK"), p), snow: new ethers.Wallet(get("ARB_SNOW_PK"), p), wine: new ethers.Wallet(get("ARB_WINE_PK"), p), studentA: new ethers.Wallet(get("ARB_STUDENT_A_PK"), p) };
}
const OUT = __dirname + "/../deployments/arbitrum-sepolia.json";
const load = () => (fs.existsSync(OUT) ? JSON.parse(fs.readFileSync(OUT, "utf8")) : {});
const save = (o) => fs.writeFileSync(OUT, JSON.stringify({ ...load(), ...o }, null, 2) + "\n");
module.exports = { keys, load, save };
