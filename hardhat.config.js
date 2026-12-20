require("@nomicfoundation/hardhat-ethers");
require("@nomicfoundation/hardhat-chai-matchers");
const fs = require("fs");
// Read the test-only deployer key from .env (git-ignored) without printing it.
const envKey = () => {
  try { const m = fs.readFileSync(__dirname + "/.env", "utf8").match(/^ABX_DEPLOYER_PK=(0x[0-9a-fA-F]{64})$/m); return m ? [m[1]] : []; }
  catch { return []; }
};
const fork = process.env.FORK_URL;
module.exports = {
  solidity: { version: "0.8.24", settings: { optimizer: { enabled: true, runs: 200 }, viaIR: true, evmVersion: "cancun" } },
  networks: {
    hardhat: fork ? { chainId: 421614, forking: { url: fork }, mining: { auto: true } } : {},
    arbitrumSepolia: { url: "https://sepolia-rollup.arbitrum.io/rpc", chainId: 421614, accounts: envKey() },
  },
};
