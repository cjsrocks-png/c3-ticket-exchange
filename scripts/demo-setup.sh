#!/bin/bash
# Builds the full C³ demo on the local copy of Arbitrum Sepolia (start it first with
# `npm run chain`). Uses real ABX contracts and Hardhat's public dev keys: fake money only.
set -euo pipefail
cd "$(dirname "$0")/.."
export ABX_CHAIN=arbitrum-sepolia ABX_RPC_URLS=http://127.0.0.1:8545
export ABX_DEPLOYER_PK=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
export FORK_URL=x
OWNER=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
hh() { npx hardhat run "$1" --network localhost 2>/dev/null | tail -1; }

echo "1/5 test USDC + ticket renderer"
S1=$(hh scripts/demo-step1.js)
USDC=$(node -pe "JSON.parse(process.argv[1]).usdc" "$S1"); RENDERER=$(node -pe "JSON.parse(process.argv[1]).renderer" "$S1")

echo "2/5 ABX ticket collection (unique ERC-721, image + traits drawn on-chain)"
D=$(npx abx deploy-code --image-renderer "$RENDERER" --attributes-renderer "$RENDERER" --onchain-uri --max 2000 \
  --name "C3 Campus Tickets" --symbol C3TIX --creator "C3" --royalty-bps 0 \
  --description "C3: verified campus event tickets that become Proof-of-Attendance badges after check-in. Class project on a test network." \
  --send --json 2>/dev/null)
TICKET=$(node -pe "JSON.parse(process.argv[1]).address" "$D"); BLOCK=$(node -pe "JSON.parse(process.argv[1]).deployBlock" "$D")

echo "3/5 exchange: OSA approves 3 clubs, clubs create 4 events"
S2=$(TICKET=$TICKET USDC=$USDC hh scripts/demo-step2.js)
EX=$(node -pe "JSON.parse(process.argv[1]).exchange" "$S2")

echo "4/5 wire ABX: minter, transfer hook (exchange-only moves, 1 per event), payee, open sales"
npx abx set-minter "$TICKET" --minter "$EX" --send >/dev/null 2>&1
npx abx set-param-hooks "$TICKET" --transfer "$EX" --send >/dev/null 2>&1
npx abx set-primary-payee "$TICKET" --payee "$OWNER" --send >/dev/null 2>&1
npx abx unpause "$TICKET" --send >/dev/null 2>&1

USDC=$USDC hh scripts/demo-fund.js >/dev/null
echo "5/5 site config"
cat > site/config.local.js <<JS
Object.assign(window.C3_CONFIG.networks.local, { ticket: "$TICKET", exchange: "$EX", usdc: "$USDC", fromBlock: $BLOCK });
JS
npx abx state "$TICKET" 2>/dev/null | grep -E "minter|paused|supply" || true
npx abx set-param-hooks "$TICKET" 2>/dev/null | grep -i transfer || true
echo "Ready: ticket $TICKET · exchange $EX · USDC $USDC"
