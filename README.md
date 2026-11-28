# AgentCheck

A daily check-in board for **Agent ID** holders on BNB Chain (BNB Smart Chain,
chain ID 56), built for the Binance Agent ID Hackathon.

Only addresses that hold an Agent ID — the non-transferable ERC-721 issued by
the SPACE ID Agent ID registry — can check in, at most once per UTC day.
AgentCheck tracks each holder's total check-ins, current streak and best
streak, and exposes a public reputation score that **any other smart contract
can read** and build on (gating, weighting, leaderboards).

AgentCheck charges no fees, holds no funds, issues no token, and makes no
promises of any return. Checking in costs only the ordinary BNB Chain gas fee
for the transaction, paid by the user in their own wallet.

## How Agent ID is used (core flow)

- **Access control (the gate):** `checkIn()` first calls
  `balanceOf(msg.sender)` on the Agent ID registry
  (`0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F`). The registry is soulbound
  with one Agent ID per address, so `balanceOf > 0` is a definitive holder
  check. Non-holders cannot check in at all — Agent ID is the product's core
  functionality, not an add-on.
- **Identity (display only):** at check-in, the contract best-effort records
  the caller's **own** handle via `handleOf(address)` inside a `try/catch`,
  so check-in never depends on name resolution being available. There is
  deliberately **no** name→address lookup of other people's wallets anywhere
  in the contract or the frontend.
- **Composability:** `scoreOf`, `streakOf`, `totalCheckInsOf`,
  `lastCheckInDayOf`, `bestStreakOf`, `hasCheckedInToday` and
  `isAgentIdHolder` are all public view functions any contract or app can call.

The registry interface was confirmed against the registry's verified source
code before development — see [NOTES.md](NOTES.md) for the evidence.

## Reputation score formula

```
score = totalCheckIns * 10 + currentStreak * 5 + bestStreak * 2
```

- `totalCheckIns * 10` — every check-in day adds 10 points of permanent history.
- `currentStreak * 5` — the **live** streak only: it counts while the last
  check-in was today or yesterday, and decays to 0 as soon as a day is missed,
  so the score reflects current engagement, not just history.
- `bestStreak * 2` — a never-decaying consistency bonus for the longest
  streak the holder has ever achieved.

The formula is deterministic and computed purely from on-chain state.

## Contract properties (owner-permissions disclosure)

- **No owner, no admin keys, not upgradeable.** No function can mint, pause,
  freeze, tax, or move anyone's assets. A user's state changes only through
  their own `checkIn()` call.
- **No funds:** every function is non-payable; the contract cannot receive or
  hold BNB or tokens.
- **No token.**
- The Agent ID registry address is set once, as an `immutable`, in the
  constructor.

## Repository layout

```
contracts/AgentCheck.sol              the dApp contract (self-contained)
contracts/mocks/MockAgentIdRegistry.sol  test-only mock (never deploy)
frontend/index.html                   single static page (wallet UI)
test/AgentCheck.test.js               Hardhat functional tests
hardhat.config.js / package.json      build & test tooling
NOTES.md                              registry verification + build log
```

## Build & test (already done in this repo)

```bash
npm install
npm run compile   # solc 0.8.24, optimizer 200 runs, EVM Paris
npm test          # Hardhat local chain; 10 functional tests
```

## Deploy to BNB Chain and verify on BscScan (for the deployment step)

Prerequisites: a deployer wallet funded with a small amount of BNB for gas,
and a BscScan API key.

1. **Deploy** (constructor takes the registry address):

   ```bash
   npx hardhat run --network bsc scripts/deploy.js
   ```

   with a `scripts/deploy.js` that deploys
   `AgentCheck(0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F)`, and a `bsc`
   network entry (RPC `https://bsc-dataseed.binance.org`, chain ID 56) added
   to `hardhat.config.js` at deploy time. (No live network is configured in
   this repo yet, on purpose.)
   Equivalent alternative: deploy from Remix with the same constructor
   argument.
2. **Verify on BscScan** so the source is public (a hackathon requirement):
   - With Hardhat: add `@nomicfoundation/hardhat-verify`, configure the
     BscScan API key, then
     `npx hardhat verify --network bsc <DEPLOYED_ADDRESS> 0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F`.
   - Or on bscscan.com: open the contract → "Verify and Publish", compiler
     `v0.8.24+commit.e11b9ed9`, license MIT, optimizer enabled / 200 runs,
     paste `contracts/AgentCheck.sol`, constructor argument = the registry
     address.
3. **Publish the code** in a public repository (open-source requirement).
4. **Configure the frontend:** in `frontend/index.html`, set
   `CONTRACT_ADDRESS` (top of the script block, clearly marked) to the
   deployed address, then host the single static file anywhere (no backend,
   no server-side sessions).
5. Sanity-check on BscScan that `isAgentIdHolder(<an address with an Agent
   ID>)` returns `true`, then submit the project through the hackathon's
   official "Submit Project Now" form with the contract address, website and
   an Agent ID usage description.

## Frontend notes

- Plain static page; connects any EVM wallet via `window.ethereum` and
  ethers v6 (CDN). It asks the wallet to switch to BNB Chain if needed.
- Shows the connected wallet's own holder status, own handle, streaks, total
  check-ins and score; the Check In button calls `checkIn()` — the
  transaction is reviewed and confirmed by the user in their own wallet
  (nothing is ever signed or sent on the user's behalf).
- "Recent check-ins" is read from the contract's `CheckedIn` events over the
  most recent ~20,000 blocks and shows truncated addresses, streak, score and
  date — no name lookups.
