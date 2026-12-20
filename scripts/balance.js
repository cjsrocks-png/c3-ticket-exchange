const { ethers } = require("hardhat");
(async () => { const [s] = await ethers.getSigners(); console.log(s.address, ethers.formatEther(await ethers.provider.getBalance(s.address)), "ETH"); })();
