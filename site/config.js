// Network settings. `local` is a local copy of Arbitrum Sepolia (real ABX contracts, fake money) used for
// the class demo; scripts/demo-setup.sh rewrites config.local.js with its addresses.
window.C3_CONFIG = {
  network: "local",
  brand: { logo: "brand/mark.svg", product: "C³", tagline: "Campus Ticket Exchange", school: "Columbia Business School" },
  networks: {
    "arbitrum-sepolia": {
      chainId: 421614, name: "Arbitrum Sepolia", rpc: "https://sepolia-rollup.arbitrum.io/rpc",
      explorer: "https://sepolia.arbiscan.io",
      ticket: "0x5666abE4BAa69FB88a9f4ADDA4135Fc0dc46ce40", exchange: "0xeb7148Af2a65480dB67945417d92B49e6d04E880",
      usdc: "0xA398D5f4699615160e8Db92861434064Dd278652", fromBlock: 339182844,
      platform: { name: "C³ platform", address: "0x62550DeC20C6e73F3B7E83eaCf6EF224C98655c0" },
    },
    local: {
      chainId: 421614, name: "Local copy of Arbitrum Sepolia", rpc: "http://127.0.0.1:8545", explorer: "",
      ticket: "", exchange: "", usdc: "", fromBlock: 0,
      // Hardhat's public development keys. Local demo only; never use them on a real network.
      demo: [
        { name: "Student A", role: "student", color: "#1d4f91", key: "0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d" },
        { name: "Student B", role: "student", color: "#a3470d", key: "0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a" },
        { name: "Student C", role: "student", color: "#6b3fa0", key: "0x47e179ec197488593b187f80a00eb0da91f1b9d0b13f8733639f19c30a34926a" },
        { name: "Outsider", role: "student", color: "#6b7a90", key: "0x92db14e403b83dfe3df233f83dfa3a0d7096f21ca9b0d6d6b8d88b2b4ec1564e", note: "No CBS credential" },
        { name: "Door staff", role: "staff", color: "#11734b", key: "0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6" },
        { name: "ExBo", role: "club", color: "#0b1d3a", key: "0x8b3a350cf5c34c9194ca85829a2df0ec3153be0318b5e2d3348e872092edffba" },
        { name: "Snow Sports Club", role: "club", color: "#2a6a9c", key: "0x4bbbf85ce3377467afe5d46f804f221813b2bb87f24d81f60f1fcdbf7cbf4356" },
        { name: "Wine Society", role: "club", color: "#5a1530", key: "0xdbda1821b80551c9d65939329250298aa3472ba22feea921c0cf5d620ea67b97" },
        { name: "OSA", role: "osa", color: "#9a5b00", key: "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80" },
      ],
      platform: { name: "C³ platform", address: "0xa0Ee7A142d267C1f36714E4a8F75612F20a79720" },
    },
  },
};
