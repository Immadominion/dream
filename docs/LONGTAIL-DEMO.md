# Long Tail demo: Dream Agents and Smart Copy

Target 2:30; hard limit 3:00. Show the real release build, 2.0.0+6, against production. The official track accepts a wallet connect-and-sign demonstration on a Seeker, another Android device, or an emulator using Fake Wallet. Dream's footage uses a Seeker. Record the actual wallet interaction separately; never imply that an unrecorded signature happened.

| Time | On screen | Narration |
|---|---|---|
| 0:00–0:12 | Agents tab, then Shadow | Copy trading shows you a wallet's profit. But how does that wallet trade, and what will copying cost? Dream brings those checks to Solana Seeker. |
| 0:12–0:30 | Connect wallet → Seed Vault → user approves → app signed in | Dream connects through Mobile Wallet Adapter. On Seeker, Seed Vault handles the signature. The app never asks for your seed phrase. |
| 0:30–1:02 | Rider sheet, expand how it decides, hire in practice, activity feed | Agents follow written rules. Rider follows daily trends, Scout watches CoinGecko's trending coins and gainers, and Carry watches funding. Rider's chart is a historical simulation, with its assumptions shown, not a live return. Start a rule agent in practice to see paper trades and an activity feed before using money. |
| 1:02–1:25 | Shadow → Find traders → show flagged bots → hide → Seeker filter | Shadow copies a trader you choose. Dream discovers Phoenix traders from onchain fills and flags behaviour that looks automated. You can inspect those reasons, show the flagged wallets, or filter to Seeker Genesis Token holders. Names such as dot-skr domains make wallets easier to recognise. |
| 1:25–1:52 | Wallet report card, perps, Solana spot, classification reasons | A report card combines the wallet's Phoenix perps record with its Solana spot record from CoinGecko, including realised and unrealised profit and loss. The behaviour label is a signal to inspect, not proof that a wallet belongs to a person. |
| 1:52–2:20 | Before you copy, funding at amount, cross-venue bars, suggested stop | Before you copy, see daily funding at your chosen size, market crowding, funding on other venues, and a suggested stop based on recent price movement. These checks help you understand exposure before you choose. |
| 2:20–2:30 | CoinGecko credit, markets, Dream end card | CoinGecko data powers the checks; its API key stays on our server. Dream is already on the Solana dApp Store. Agents and Smart Copy are the new features built for Long Tail. |

## Footage and edit notes

- Existing footage lives in `../.tools/demo-2.0.0/` relative to the app checkout: `01-agents-hire-practice.mp4`, `02-shadow-find-traders-seeker.mp4`, `03-report-card-before-you-copy.mp4`, and `04-markets-and-withdraw-broll.mp4`. The four source clips total about 101 seconds and contain no audio. Add narration and the actual wallet-flow clip before exporting the submission cut.
- Keep a visible **Historical simulation** caption whenever Rider's historical return is on screen. If practical, add: **Fees modelled; funding from Nov 2025; no gap slippage.** Never describe the result as live profit or a forecast.
- Label the hire/activity sequence **Practice · paper trades**. Only confirm a practice hire in the demo. Showing a live copy sheet does not establish that a live order executed.
- A daily loss check pauses new entries after the threshold is detected; it is not a guaranteed maximum loss. Avoid “liquidation-safe”, “guaranteed”, or claims that Shadow passed a shared backtest.
- Wallet consent, biometric approval and any real transaction remain with the user. No seed phrases, login tokens, PINs or notifications in the exported frame.
- Use current screen values without hardcoding trader counts or wallet classifications into the narration. Keep attribution readable wherever CoinGecko data is visible.
- Narration starts on the first frame. Use clean cuts and restrained sound; listen to the finished export and check the full running time before upload.

## Official reference

[Seeker Mobile Apps listing](https://superteam.fun/earn/listing/long-tail-seeker-mobile-apps-with-coingecko-data/), checked 14 December 2026. The demo must be at most three minutes, accessible by link on YouTube, Loom or X, and show the working wallet flow. The listing's framework/template requirements are separate from the user's reported Flutter approval; preserve that written exception with the submission records.
