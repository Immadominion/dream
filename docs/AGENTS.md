# Dream Agents — design and build spec (11 Dec 2026)

Agents are named traders with a face and a style. You hire one, give it a budget and limits, and it trades Phoenix perps for you while you're away. It tells you what it did and why, and you can pause or stop it at any time. Copy trading becomes one of the agents.

## What was decided, and why

1. **The Copy tab becomes the Agents tab. There are no app "modes".**
   - The bottom nav stays at three tabs: Markets · Agents · Positions.
   - Mode switches hide features and double the UI. Binance Lite/Pro and Coinbase Simple/Advanced show the cost.
   - Robinhood shipped agents (29 Sep 2026) inside its main app, as named things you create. Joel's reference (Desktop `design2/5/6`) shows agents as a row of profiles.
2. **The name is "Agents"**, not "Automations". It is the word the market uses (Robinhood, Senpi, Phoenix's own "hand it to an AI agent", MoonPay PayBox), and the reference uses it.
3. **Copy trading becomes one agent, "Shadow".** Your existing copy subscriptions appear as Shadow agents. The copy engine and the Smart Copy discovery flow stay as they are.
4. **Strategies are deterministic rules. No model decides trades.**
   - No public evidence shows an edge after fees, whether from LLMs, time-series foundation models or the new "decision models":
     - a preregistered study had 0 of 160 cases beat "no change" (arXiv 2611.12141);
     - two live agent fleets over six months showed no directional edge (arXiv 2609.05663);
     - Aura's own ML never beat its baseline (`meteroa-sage/AURA_ML_AUDIT_2026-04-17.md`).
   - What did measurably help, in that live-fleet paper:
     - a mechanical bracket exit (about +39 bps per position);
     - the risk/leverage setting, which explained most of the behaviour.
   - So every entry has a stop and a take-profit attached on-chain, and risk is one slider.
5. **"Learns from CoinGecko data", said honestly:**
   - Scout picks its markets from CoinGecko signals (trending, volume surges, gainers).
   - Every agent keeps a public net-after-fees record from a house practice account that runs all the time.
   - An allocator that leans toward the agents doing best live comes once there is live data (next phase).
   - A forecasting model (Chronos-2, Apache-2.0) may later run as a filter, in shadow mode only, and ships only if a forward test shows it helps after fees.
6. **Language models only talk.** Messages are server-side templates in v1. They are clear, cheap and never wrong about numbers.
7. **Custody does not change.**
   - Live agents trade through the same path as the copy engine: the user's Dream (Privy) wallet with the server signer, under the Phoenix-only policy.
   - Every agent position is an isolated Phoenix position with its own collateral and an on-chain stop and take-profit.
   - Next phase, for wallet-app (Seed Vault/Phantom) users: Phoenix `DelegateTrader` sets a position authority that can trade but cannot withdraw (docs.phoenix.trade/sdk/accounts).
8. **Money is built in:**
   - every agent order routes through Phoenix Flight with Dream's builder authority, so the builder fee is collected on-chain on every fill;
   - every live position an agent opens costs 1 credit (the existing battery credits);
   - practice is free;
   - no performance fee in v1.

## The roster (v1)

The universe is Phoenix markets. "Majors" means BTC, ETH and SOL, plus the 3 Phoenix markets with the most 24h volume (CoinGecko `derivatives/exchanges/phoenix`). Agents evaluate each newly closed 1h candle. Exits are handled by the on-chain bracket plus a time stop checked by the runner.

| Kind | Name | Tagline | Markets | Rules (long side; short mirrors) | Stop / Take profit | Time stop |
|---|---|---|---|---|---|---|
| `trend` | **Rider** | Rides strong trends on the big coins | Majors | EMA20 > EMA50, close > EMA20, ADX(14) ≥ 22, and EMA20 crossed above EMA50 within the last 3 candles | 2×ATR(14) / 3×ATR | 48h |
| `reversion` | **Snap** | Buys sharp dips, sells sharp spikes | Majors | ADX(14) < 20 (ranging) and RSI(14) < 28 and close < lower Bollinger(20,2) | 1.5×ATR / the middle band, at least 1×ATR | 12h |
| `scout` | **Scout** | Catches coins CoinGecko says are heating up | Phoenix markets whose coin is in CoinGecko trending or the top-gainers list | Long only: 1h close above the prior 24h high, and 1h volume ≥ 1.5× its 24h average | 1.5×ATR / 3×ATR | 24h |
| `carry` | **Carry** | Gets paid funding when the crowd leans too far | Majors | \|funding\| ≥ 0.01%/h → take the side that receives funding, unless price is beyond 2×ATR from EMA50 against it | 2.5×ATR / 2×ATR | 24h, or when \|funding\| falls below 0.005%/h |
| `copy` | **Shadow** | Copies a trader you pick | Whatever the leader trades | The existing copy engine | Copy settings | — |

**Limits for every rule agent:**
- one position per market;
- at most 3 open positions;
- at most 6 opens per UTC day (to cap fee drag);
- no new entry within 2h of a stop-out on the same market.

**Risk slider (1–5):**

| Risk | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|
| Leverage | 1× | 2× | 3× | 4× | 5× |
| Collateral per trade (% of budget) | 10% | 15% | 20% | 25% | 33% |
| Daily loss cap (% of budget) | 5% | 8% | 10% | 15% | 20% |

- Leverage never exceeds the market's max.
- When realized plus unrealized loss for the UTC day reaches the cap, the agent closes nothing but pauses new entries until 00:00 UTC, and says so.

**Run for:** 1 day, 3 days, 1 week or "Until I stop". When the time is up, the agent closes its positions and ends.

**Ask before each trade** (optional): the agent posts a proposal and sends a push. It executes only if the user approves within 10 minutes; otherwise the proposal expires.

**Practice:** the agent trades with fake money at Phoenix mark prices, minus Phoenix taker fees (3.5 bps) and the builder fee. It is free, needs no wallet delegation, and is the default for a user's first agent.

## Revision 1 (11 Dec 2026, after the long backtest) — written before re-testing

**Result that forced it.** On BTC, ETH and SOL from Feb 2018 to Dec 2026 (hourly, net of fees, rules unchanged):
- Rider lost 47.9%, though it was +29.5% before fees: 1,846 trades paid $775 in fees on $1,000.
- Snap lost 38.2% and was positive in only 17 of 36 quarters.
- Carry made +1.0% on 3 trades, but there is only 13 months of funding data.
- Hourly rules trade too often for perps fees.

**Changes:**
1. **Practice first.** An agent can be hired live only when its record is positive after fees, over at least 2 years of backtest or at least 30 days of the house practice account. Otherwise it is practice-only. The roster says so (`liveAllowed`, `liveBlockedReason`) and the app locks the Practice switch on, with that reason shown.
2. **Snap is removed from the roster.** There is no principled fix that wouldn't be fitted to the data. Its code stays, unused.
3. **Rider moves to daily candles.** The rule is chosen from the time-series momentum literature (crypto momentum at 1–4 week horizons: Liu & Tsyvinski, *Risks and Returns of Cryptocurrency*, RFS 2021; Moskowitz, Ooi & Pedersen, *Time Series Momentum*, JFE 2012). It is not chosen from our results, and it is tested once with no tuning afterwards.
   - **Check:** once a day, on the closed 00:00 UTC daily candle.
   - **Long:** close > EMA(50 days) and the 28-day return > 0.
   - **Short:** close < EMA(50 days) and the 28-day return < 0.
   - **Otherwise:** flat.
   - **Exit:** close at the next daily check when the signal is no longer the same side. There is no take-profit, because trends need room. There is no time stop.
   - **Stop:** an on-chain stop at 3× ATR(14 days) on every entry.
   - **Limits:** one position per market. Sizing follows the risk slider as before.
   - **Test:** BTC, ETH and SOL, Feb 2018 to Dec 2026, daily candles from CoinGecko, net of Phoenix taker fees and funding where known. Report total, per quarter, max drawdown, trades, and BTC buy-and-hold alongside.
4. **Scout and Carry stay, practice-only** under rule 1, until their house practice records qualify.
5. **New roster fields:** `recordNote` (string: the plain source line), `liveAllowed` (bool), `liveBlockedReason` (string or null; e.g. "Practice only until its record is positive after fees.").
6. **UX pass, 11 Dec:** roster entries also carry `traits` (3 labels, ≤ 18 characters, shown as icon chips) and `record.curve` (60 points of cumulative net return in %, from 0 to `netReturnPct`, drawn as the sparkline). The hire sheet leads with the record (number, curve, worst dip, trades). The rules, markets, hold time and `recordNote` sit folded under "How it decides". Agents show generated portraits (`assets/images/agents/`, see `art/agents/README.md`), and the tab icon is a sparkle.

**Results of Revision 1** (run once each, nothing tuned afterwards):
- **Rider, daily:** BTC, ETH and SOL, Feb 2018 to Dec 2026, risk 3, fixed sizing on $1,000.
  - Net after fees and liquidation: +1,609.5%. Holding BTC made +369.5% over the same span.
  - Positive in 24 of 36 quarters and in every calendar year.
  - Max drawdown 33.8%. 611 trades. Fees $237.50.
  - By coin: SOL $8,736, ETH $3,967, BTC $3,392. 2021 holds 47% of the gain.
  - An independent re-implementation on the same closes reproduced the result before the safety rule (+$17.8k against +$17.9k).
  - Data caveat: CoinGecko daily candles only, and funding is known only from Nov 2025.
- **Safety rule (all agents, engine and backtest):** effective leverage = max(1, min(slider, market max, floor(0.6 / stop distance))). Collateral is unchanged. An entry whose stop sits more than 60% away even at 1× is skipped. Isolated liquidation is modelled with Phoenix maintenance margin (50% of the initial margin at max leverage).
- **Practice-first:** Rider and Shadow can go live. Scout (no record) and Carry (13 months of data) are practice-only until their house practice records qualify.
- **Live trading stays off** (`AGENT_LIVE_ENABLED=false`) until Joel says yes.

## API contract (dream-server-longtail, all JSON)

Auth is the existing `walletAuth` headers, except for the roster.

- `GET /v1/agents/roster` (public) →
  `{ "agents": [RosterAgent] }`
  - `RosterAgent`:
    - `kind`, `name`, `tagline`, `description`, `markets` (string, e.g. "BTC, ETH, SOL and the busiest Phoenix markets"), `holdTime` ("Hours to 2 days")
    - `howItDecides`: [string]
    - `record`: `{ source: "practice" | "backtest", days, netReturnPct, trades, winRatePct, maxDrawdownPct }` or `null`
- `GET /v1/agents` → `{ "agents": [Agent] }`, the caller's agents, newest first. Stopped and ended agents are kept for 7 days.
- `POST /v1/agents` with `{ kind, mode: "live"|"practice", budgetUsd, risk: 1..5, runFor: "1d"|"3d"|"7d"|"open", confirmTrades: bool }` → `Agent`
  - Errors are `{ error: code, message }` with these codes:
    - `needs_delegation` (409): live without a registered follower wallet;
    - `no_credits` (402): live with 0 credits;
    - `budget_too_small` (400): under $10;
    - `too_many_agents` (409): more than 5 active.
- `PATCH /v1/agents/:id` with `{ budgetUsd?, risk?, confirmTrades?, runFor? }` → `Agent`
- `POST /v1/agents/:id/pause`, `/resume` → `Agent`
- `POST /v1/agents/:id/stop` with `{ closePositions: true }` → `Agent`
- `GET /v1/agents/:id/events?before=<iso>&limit=<n≤50>` → `{ "events": [AgentEvent] }`, newest first
- `POST /v1/agents/:id/proposals/:eventId/approve` or `/decline` → `AgentEvent`

**`Agent`:**
- `id`, `kind`, `name`
- `mode`: `"live"` | `"practice"`
- `status`: `"running"` | `"paused"` | `"stopped"` | `"ended"`
- `pausedReason`: `"user"` | `"daily_loss"` | `"no_credits"` | `"error"` | `null`
- `risk`, `budgetUsd`, `runFor`, `endsAt` (ISO or null), `confirmTrades`, `createdAt`
- `stats`: `{ pnlUsd, pnlTodayUsd, trades, wins, openPositions }`
- `positions`: `[{ symbol, side: "long"|"short", sizeUsd, collateralUsd, leverage, entryPrice, stopPrice, takeProfitPrice, markPrice, pnlUsd, openedAt }]`
- `lastEvent`: `AgentEvent` or `null`

**`AgentEvent`:**
- `id`, `agentId`, `createdAt`
- `type`: `"started"` | `"opened"` | `"closed"` | `"skipped"` | `"proposal"` | `"proposal_expired"` | `"paused"` | `"resumed"` | `"stopped"` | `"ended"` | `"error"` | `"daily_summary"`
- `text`: one or two plain sentences in the agent's voice, already final, e.g. "SOL broke out with strong volume. I went long $40 at 3×. Stop $182.10, target $196.40."
- `data`:
  - `symbol?`, `side?`, `sizeUsd?`, `leverage?`, `entryPrice?`, `exitPrice?`, `stopPrice?`, `takeProfitPrice?`, `pnlUsd?`, `txSignature?`
  - `reason?`: `"take_profit"` | `"stop"` | `"time"` | `"user"` | `"run_ended"` | `"daily_loss"`
  - `proposalStatus?`: `"pending"` | `"approved"` | `"declined"` | `"expired"`, and `expiresAt?`

`skipped` events are rare: they are only posted when a setup was found but a limit blocked it, so the user learns the limits.

## Push

The existing notification pipeline sends a push for `opened`, `closed`, `proposal`, `paused` (daily loss or credits) and `ended`. The push title is the agent name and the body is the event `text`.
