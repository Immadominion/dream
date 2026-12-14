# Dream

**Perpetual futures trading terminal on Solana** — powered by [Phoenix Trade](https://perp-api.phoenix.trade).

Dream is a mobile-first Flutter app that lets users trade perpetual futures directly from their phone with their Solana wallet — no custodian, no bridge, no compromise.

---

## What It Does

- **Trade perps on Solana** — market and limit orders on Phoenix's on-chain CLOB
- **Real-time market data** — live orderbook, candles, mark price, funding rate via WebSocket
- **Position management** — open positions, P&L, liquidation price at a glance
- **Account overview** — USDC collateral, order history, funding payments
- **Sign in two ways** — Privy embedded wallet (email/OAuth) or external wallet via MWA (Phantom, Solflare)

---

## Built for Long Tail (from 1 Dec 2026)

Agents and Smart Copy, version 2.0.0 (build 6). Everything below is new in this release; copy trading itself (follow a wallet, copy amount, slippage, stop-loss) shipped before.

- **Agents** (Agents tab). Hire a trading agent that follows one written rule and shows its record after fees. Rider rides trends on BTC, ETH and SOL from daily candles. Scout trades Phoenix markets whose coins are on CoinGecko's trending or top-gainers lists. Carry takes the side that gets paid funding. Shadow is copy trading: it copies a trader you pick. Every agent can run in practice (paper trades at Phoenix prices, after fees). Live needs a record that is positive after fees, so only Rider and Shadow can go live today. Each agent has a budget, a risk level (leverage 1x to 5x, a share of the budget per trade, a daily loss cap that pauses new entries), at most 3 open positions and 6 opens a day, and can ask before each trade. Rules make every trade decision; a language model only writes the short updates. Data: `GET /v1/agents/roster`, `/v1/agents`.
- **Find traders** (Agents tab → Shadow → Find traders). Broadcasters and traders found on chain in one list, sorted by 7-day PnL, 30-day PnL or win rate. Broadcasters keep their badge. Each row says Person, Bot or Unclear; bots are hidden until you choose to show them. Data: `GET /v1/intel/traders`.
- **Report card** (tap any trader, tap a wallet you copy, or paste any wallet under "Check any wallet"). Perps record (PnL, win rate, trades, collateral, open positions), spot record on Solana (realized and unrealized PnL, best and worst tokens), person or bot with the reasons, and three plain lines on how the wallet trades. Pasting a wallet now opens its report card first; copying starts from there. Data: `GET /v1/intel/wallet/:address`.
- **Before you copy**. In the copy settings sheet and under each open position on a report card: what funding costs or pays per day at your copy amount, whether the leader's side is crowded and why, the 24-hour and 7-day move, the daily swing, funding on other venues, and a suggested stop you can apply to the stop-loss slider in one tap. Risk is written in words, not only shown in colour. It is fetched again when you change the amount. Data: `GET /v1/intel/market/:symbol`.
- **Seeker owners and `.skr` names**. Traders whose wallet holds a Seeker Genesis Token carry a "Seeker" badge in Find traders and on their report card, and Find traders can show only them. Traders without a broadcaster name show their domain name (`.skr` first) through the app's existing wallet name lookup, or a short address.
- **Trade alerts that open the copy sheet**. A push carrying a leader, market, side and leverage opens the copy sheet already filled in for that trade, from the tray, while the app is open, or from the in-app notifications list. The `dispatch-notifications` function forwards these fields for events whose payload has `copySignal: true`.
- **States and refresh**. Every new screen has loading, empty, error and pull-to-refresh states, refreshes quietly in the background on app resume and tab switch (no stale countdown banners), and credits "Data by CoinGecko API".
- **Review switches**. Debug and profile builds run with `--dart-define=SMART_COPY_FIXTURES=true` use labelled sample data (marked "Sample data" on screen), and `--dart-define=SMART_COPY_SERVER_URL=<url>` sends the Smart Copy calls alone to another dream-server (the copy engine keeps its usual server). Release builds ignore both and always use `DREAM_SERVER_URL`.

<p>
  <img src="docs/longtail-shots/1-agents-home.png" width="200" alt="Agents tab: Rider, Scout, Carry and Shadow with live status">
  <img src="docs/longtail-shots/2-rider-agent.png" width="200" alt="Rider agent info sheet: 8.8-year post-fee backtest curve and traits">
  <img src="docs/longtail-shots/3-seeker-traders.png" width="200" alt="Find traders filtered to Seeker owners with .skr names and bots hidden">
  <img src="docs/longtail-shots/4-before-you-copy.png" width="200" alt="Before you copy: funding by venue, crowding meter, suggested stop, Data by CoinGecko API">
</p>

Live data on a Seeker (Dream 2.0.0, 14 Dec 2026). Left to right: Agents tab, Rider info sheet, Find traders (Seeker owners & `.skr` names), Before you copy.

### Try it

1. Download **[Dream 2.0.0 APK](https://github.com/Immadominion/dream/releases/tag/v2.0.0)** and install it on a Seeker (or any Android 9+ phone).
2. Sign in: **Connect wallet** uses Mobile Wallet Adapter (Seed Vault on Seeker, or Phantom / Solflare) and asks you to sign one message. Email or X sign-in gives you an embedded wallet instead.
3. Agents tab → **Shadow** → **Find traders**. Tap anyone for their report card, or paste any Solana wallet under **Check any wallet**.
4. On a report card, tap an open position to see **Before you copy** for that trade, or tap **Copy** to open the copy sheet with the same check at your amount.
5. Agents tab → pick an agent → **Hire** in practice to watch it trade with paper money and post its updates.

### How CoinGecko API is used

The app never holds a CoinGecko key. It calls [dream-server](https://github.com/Immadominion/dream-server) (`src/intel/`), which calls the CoinGecko Pro API, caches each answer, and returns only the numbers the screens show, each with `updatedAt` and "Data by CoinGecko API".

| Screen | What you see | CoinGecko endpoint |
|---|---|---|
| Find traders, Report card | Spot record on Solana: realized and unrealized PnL, best and worst tokens | `/onchain/wallets/{address}/pnl?networks=solana` |
| Report card | Trades in the last 30 days, last trade time, part of the person-or-bot call | `/onchain/networks/solana/wallets/{address}/trades` |
| Before you copy | Phoenix open interest, 24h volume, mark vs index (funding comes from Phoenix's live feed, with CoinGecko's ticker as the fallback) | `/derivatives/exchanges/phoenix?include_tickers=all` |
| Before you copy | The same market's funding on other perp venues | `/derivatives/exchanges/{venue}?include_tickers=all` |
| Before you copy | Price, 24h and 7d move | `/coins/markets?ids={id}&price_change_percentage=24h,7d` |
| Before you copy | Daily swing (7-day hourly volatility) and the suggested stop built from it (Phoenix candles for stocks and FX, which have no CoinGecko coin) | `/coins/{id}/market_chart?days=7` |
| Agents (Scout) | The markets Scout watches: Phoenix markets whose coin is trending or a top 24h gainer | `/search/trending`, `/coins/top_gainers_losers` |
| Agents (all) | The busiest Phoenix markets, added to BTC, ETH and SOL | `/derivatives/exchanges/phoenix?include_tickers=all` |
| Agents (Rider's record) | The backtest behind Rider's record: BTC, ETH and SOL daily candles, Feb 2018 to Dec 2026, net of fees | `/coins/{id}/ohlc/range` |

Phoenix markets are matched to CoinGecko by the `coinGeckoId` Phoenix publishes for each market. Traders are found on chain (the signers of Phoenix fills), and their perps record comes from Phoenix's public API. CoinGecko adds what Phoenix alone can't: the wallet's spot record across Solana, and the market context around each copy.

### How Solana Mobile is used

- **Mobile Wallet Adapter.** Connect and sign go through MWA (`solana_mobile_client`): Seed Vault on Seeker, or any MWA wallet. Copy trades are Solana transactions on the Phoenix program.
- **Seeker Genesis Token.** dream-server checks each listed trader's wallet for the Seeker Genesis Token (Token-2022, group `GT22s89nU4iWFkNXj1Bw6uYhJJWDRPpShHt4Bk8f99Te`) and caches the answer for a day. Holders carry a **Seeker** badge, and Find traders can show only them.
- **`.skr` names.** Wallets show their `.skr` name first through the app's wallet name lookup, then other domains, then a short address.
- **dApp Store.** Dream is live on the Solana dApp Store. 2.0.0 is signed with the same key and installs over the store version, keeping your data.

---

## Tech Stack

| Layer | Choice |
|-------|--------|
| Framework | Flutter (Dart) |
| State | Riverpod (Notifier pattern) |
| Auth | Privy SDK + Solana MWA |
| Trading | Phoenix Trade REST + WebSocket API |
| Revenue | Phoenix Flight builder fee program |
| Storage | Hive + SharedPreferences |
| Blockchain | Solana (`solana` package, RPC proxied via `dream-server /v1/rpc`) |

---

## Auth Architecture

Two sign-in paths, one unified auth state:

```
Email/OAuth → Privy SDK → embedded Solana wallet  ─┐
                                                    ├──► clientAuthProvider
MWA (Android) → Phantom/Solflare → SIWS + Privy   ─┘
                                                        ↓
                                              phoenixAuthProvider
                                          (Phoenix JWT, auto-refreshes)
```

- `clientAuthProvider` — app-level session; exposes `walletAddress`
- `phoenixAuthProvider` — Phoenix JWT; exposes `accessToken` for trading API calls
- Phoenix JWT auto-refreshes silently; only requires wallet re-sign when refresh token expires

---

## Phoenix Integration

```
GET  /v1/auth/nonce            → sign nonce with wallet
POST /v1/auth/login/wallet     → receive JWT pair
POST /v1/auth/refresh          → silent token refresh (no re-sign)
GET  /exchange/markets         → market list
GET  /v1/exchange/snapshot     → full exchange state
GET  /trader/{pubkey}/state    → positions + orders + collateral
POST /v1/ix/place-isolated-market-order-enhanced → build order tx
POST /v1/ix/place-isolated-limit-order-enhanced  → build limit order tx
WS   /v1/ws                    → orderbook, candles, traderState, allMids
```

Builder fees via [Phoenix Flight](https://flight.phoenix.trade) — Dream earns bps on every taker fill.

---

## Getting Started

```bash
cp .env.example .env    # fill in public Privy and Supabase values (no secret keys in APK); DREAM_SERVER_URL is already set
flutter pub get
flutter run             # Android; MWA sign-in needs a device with a wallet (Seeker: Seed Vault)
```

To look at Smart Copy without a wallet or a server, run a debug build with sample data:

```bash
flutter run --dart-define=SMART_COPY_FIXTURES=true
```

To run the server half yourself, see [dream-server](https://github.com/Immadominion/dream-server#run-it), then point the Smart Copy calls at it:

```bash
flutter run --dart-define=SMART_COPY_SERVER_URL=http://<your-ip>:3002
```

---

## Project Structure

```
lib/
  core/
    constants/app_constants.dart          # All URLs + env-backed keys
    models/phoenix/phoenix_models.dart    # All Phoenix data types
    providers/
      auth/client_auth_provider.dart      # App auth (Privy + MWA)
      phoenix/phoenix_auth_provider.dart  # Phoenix JWT state
    services/
      phoenix/phoenix_auth_service.dart   # Nonce, sign, JWT storage
      wallet/privy_wallet_manager.dart    # Privy embedded wallet
      wallet/mwa_wallet_service.dart      # MWA (Android only)
  features/
    markets/      # Markets list + live prices (cached with 429 retry)
    agents/       # Autonomous trading agents (Rider, Scout, Carry, Shadow)
    intelligence/ # Smart Copy: Find traders, Report card, Before you copy
    trade/        # Order entry — market + limit
    positions/    # Open positions, P&L
    account/      # Collateral, Phoenix withdraw, history, settings
```
