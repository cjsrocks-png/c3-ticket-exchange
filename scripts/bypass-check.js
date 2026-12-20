// Tries to get around the site by calling the contracts directly on the local demo chain.
// Every attempt should be refused by the contracts themselves.
const { ethers } = require("hardhat");
const fs = require("fs");
async function main() {
  const cfg = fs.readFileSync("site/config.local.js", "utf8");
  const pick = (k) => cfg.match(new RegExp(k + ': "(0x[0-9a-fA-F]+)"'))[1];
  const s = await ethers.getSigners();
  const [A, B, C, O] = [s[1], s[2], s[4], s[6]];
  const ex = await ethers.getContractAt("TicketExchange", pick("exchange"));
  const nft = new ethers.Contract(pick("ticket"), ["function transferFrom(address,address,uint256)", "function safeTransferFrom(address,address,uint256)", "function ownerOf(uint256) view returns (address)", "function setApprovalForAll(address,bool)"], ethers.provider);
  const tid = 0n;
  if ((await ex.eventInfo(0)).e.sold === 0n) { // fresh demo: Student A buys Gala ticket 0 the normal way
    const usdc = new ethers.Contract(pick("usdc"), ["function approve(address,uint256)"], A);
    await (await usdc.approve(await ex.getAddress(), 150_000_000n)).wait();
    await (await ex.connect(A).buyPrimary(0)).wait();
  }
  const holder = await nft.ownerOf(tid);
  const H = [A, B, C].find((x) => x.address === holder);
  const tryIt = async (label, fn) => {
    try { await (await fn()).wait(); console.log("ALLOWED  ", label); }
    catch (e) { const m = e.revert?.name || e.shortMessage || e.message; console.log("refused  ", label, "→", String(m).split("\n")[0]); }
  };
  await tryIt(`holder sends ticket directly to a friend`, () => nft.connect(H).transferFrom(H.address, C.address, tid));
  await tryIt(`holder uses safeTransferFrom instead`, () => nft.connect(H).safeTransferFrom(H.address, C.address, tid));
  await tryIt(`holder lists at $1 to settle the rest off-platform`, () => ex.connect(H).list(tid, 1_000_000n));
  await tryIt(`holder lists at $151 (above face)`, () => ex.connect(H).list(tid, 151_000_000n));
  await tryIt(`outsider joins the Gala resale line`, () => ex.connect(O).joinWaitlist(0, 150_000_000n));
  await tryIt(`outsider buys from the organizer`, () => ex.connect(O).buyPrimary(0));
  console.log("ticket 0 still held by", (await nft.ownerOf(tid)) === holder ? "the same holder" : "SOMEONE ELSE");
}
main().catch((e) => { console.error(e); process.exit(1); });
