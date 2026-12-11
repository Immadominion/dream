# Dream: Smart Copy (CoinGecko Long Tail entry)

This is the working contract between the Dream app (this repo, branch `feat/coingecko-copy`, cut from `main` 1.0.1) and dream-server (`../dream-server-longtail`, branch `feat/coingecko-intel`, cut from `dream-v2`).

**The entry.** CoinGecko × Superteam "Long Tail", deadline 15 Dec 2026 23:59:59 UTC. Track: **Seeker Mobile Apps**. Flutter was confirmed by Solana Mobile (Beeman, to Joel, 10 Dec). Results 22 Dec. This track's lens: does it only make sense on a phone, and does the wallet flow (MWA or Seeker Connect) work when a judge installs the APK? Bonus points go to SKR, the Seeker Genesis Token, and being ready for the dApp Store. Submit a public repo, the APK linked from the README, a demo of 3 minutes or less that shows the wallet flow on a Seeker, and the README sections "How CoinGecko API is used" and "How Solana Mobile is used". Rules that bind us:

- Dream already exists, so only a new, clearly separate feature built from 1 Dec counts. The README must say exactly what is new.
- CoinGecko data is core to the feature, and "Data by CoinGecko API" appears wherever its data is shown.
- The CoinGecko key never ships in the APK and is never committed. The app calls dream-server, which calls CoinGecko.
- Judges install the APK and run the connect-and-sign flow. It must work end to end.
- The Trading track's lens applies in spirit too: the numbers are right and the risk is visible.

## What is new (decided 10 Dec)

Copy trading already let you copy Dream broadcasters or paste any Phoenix wallet. Smart Copy answers the two questions that come before you copy: *who is worth copying* and *what am I walking into*.

1. **Find traders.** dream-server reads Phoenix perps fills from the chain and indexes the traders it finds. The Phoenix program is `EtrnLzgbS7nMMy5fbD42kXiUzGg8XQzJ972Xtk1cjWih`, and each market's pubkey is in `GET https://perp-api.phoenix.trade/exchange/markets`. The index adds each trader's Phoenix account, history and CoinGecko wallet data, scores them, and marks bots and market makers so they stay out of the list. The app shows them beside broadcasters, which keep their badge. Tested 10 Dec: sampling 97 of 964 txs on the SOL market (30 minutes) gave 11 distinct signers, each a valid Phoenix trader authority, but one signer made 65 of the 97, which looks like a maker or crank.
2. **Report card.** You paste a wallet or tap a trader and get their Phoenix record, their Solana spot record from CoinGecko, whether they look like a bot or a person, and three plain lines written from those numbers only.
3. **Before you copy.** For the market a leader trades, CoinGecko's numbers are linked through `coinGeckoId` on Phoenix's markets. They cover Phoenix funding, open interest and volume, the same coin's funding on other venues, and the coin's 24h and 7d move and volatility. From these we show what it costs you per day at your copy size, whether the side is crowded, and a suggested stop.
4. **Alerts that carry the check.** When a leader you follow opens a trade, the push says what they did plus one line of the check, and tapping it opens the copy sheet already filled in.

5. **Seeker badge (track bonus).** A trader whose wallet holds a Seeker Genesis Token gets a "Seeker" badge and can be filtered on. Names show as `.skr` names where one exists, through the app's existing `wallet_name_service`.
   - The SGT is a Token-2022 mint. Group and metadata address: `GT22s89nU4iWFkNXj1Bw6uYhJJWDRPpShHt4Bk8f99Te`. Mint authority: `GT2zuHVaZQYZSyQMgJPLzvkmyztfyXg2NJunqFp4p3A4`.
   - Verify all three properties: mint authority, metadata pointer, group membership.
   - Sources: https://docs.solanamobile.com/solana-mobile-stack/seeker-genesis-token.md and the `seeker-genesis-token` skill in solana-mobile/solana-mobile-dev-skill.
   - Added fields: `traders[].seeker: boolean` and `wallet.seeker: boolean`.

## Endpoints (dream-server, public, rate-limited, cached)

All amounts are USD numbers and all percentages are plain percent (2.5 means 2.5%). Every response carries `updatedAt` (ISO) and `attribution: "Data by CoinGecko API"`.

### `GET /v1/intel/traders?sort=pnl7d|pnl30d|winRate&limit=50`
```json
{ "traders": [ {
    "address": "…", "source": "chain|broadcaster", "label": null,
    "kind": "person|bot|unknown",
    "pnl7dUsd": 0, "pnl30dUsd": 0, "winRatePct": 0, "trades30d": 0,
    "maxDrawdownPct": 0, "collateralUsd": 0, "lastTradeAt": "…",
    "openPositions": [ { "symbol": "SOL", "side": "long|short", "sizeUsd": 0, "leverage": 0, "entryPrice": 0, "uPnlUsd": 0 } ]
  } ], "updatedAt": "…", "attribution": "Data by CoinGecko API" }
```

### `GET /v1/intel/wallet/:address`
```json
{ "address": "…", "kind": "person|bot|unknown", "kindReasons": ["…"],
  "phoenix": { "found": true, "collateralUsd": 0, "uPnlUsd": 0, "pnl7dUsd": 0, "pnl30dUsd": 0, "winRatePct": 0, "trades30d": 0, "openPositions": [] },
  "spot": { "found": true, "realizedPnlUsd": 0, "unrealizedPnlUsd": 0, "tokens": 0,
            "best": [ { "symbol": "…", "realizedPnlUsd": 0 } ], "worst": [], "trades30d": 0, "lastTradeAt": "…" },
  "read": ["…", "…", "…"],
  "updatedAt": "…", "attribution": "Data by CoinGecko API" }
```

### `GET /v1/intel/market/:symbol?side=long|short&sizeUsd=20&leverage=5`
```json
{ "symbol": "SOL", "coinGeckoId": "solana", "price": 0, "change24hPct": 0, "change7dPct": 0, "volatility7dPct": 0,
  "phoenix": { "fundingRatePctPerHour": 0, "openInterestUsd": 0, "volume24hUsd": 0, "markVsIndexPct": 0 },
  "otherVenues": [ { "venue": "Hyperliquid", "fundingRatePctPerHour": 0, "openInterestUsd": 0 } ],
  "forYou": { "fundingCostPerDayUsd": 0, "crowded": false, "crowdedReason": "…", "suggestedStopPct": 0 },
  "read": ["…", "…"],
  "updatedAt": "…", "attribution": "Data by CoinGecko API" }
```

Funding units must be checked against Phoenix's own market data before any number reaches a screen. CoinGecko's `funding_rate` field does not state its interval.

## Data sources (checked 10 Dec with the Analyst key)

- `/derivatives/exchanges/phoenix?include_tickers=all`: 116 Phoenix perps, each with `funding_rate`, `open_interest_usd`, `h24_volume`, `last` and `index`. Hyperliquid, Drift, Pacifica and GMX (Solana) are in `/derivatives/exchanges/list`.
- `/onchain/wallets/{addr}/pnl?networks=solana`, `/onchain/networks/solana/wallets/{addr}/trades` and `/onchain/networks/solana/tokens/{addr}/top_traders` all work.
- `/coins/{id}/market_chart` and `/coins/markets` give price change and volatility.
- Phoenix public API: `/trader/{authority}/state`, `/pnl` (needs Dream's `resolution` and `limit` params), `/trades-history`, `/exchange/markets`.

## What it must not be

- A number on screen that is not traceable to a response.
- A reskin of the old copy page with a CoinGecko logo added.
- Advice language ("you should buy"). We show facts and the risk, and the user decides.
- Vendor names in UI copy. The exception is the required "Data by CoinGecko API" attribution.
