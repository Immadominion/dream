# Icons8 animated icons

One set, Icons8 **Plumpy** (animated), so the four read as a family. Each is
a Lottie JSON in `assets/lottie/icons8/`, drawn by `DreamAnimatedIcon`
(`lib/shared/widgets/dream_animated_icon.dart`), which recolours them to the
theme: line in `onSurface`, fill in the colour each place passes.

| File | Icon | Used for |
|---|---|---|
| `sparkling.json` | [Sparkling](https://icons8.com/icon/Wr3bJeh5mdTO/sparkling) | Agents tab, no agents yet (loops) |
| `search.json` | [Search](https://icons8.com/icon/4ghGQIns7siu/search) | Agent page, running with no open trades (loops) |
| `bell.json` | [Notification](https://icons8.com/icon/qAlkcUQZ981v/notification) | Notifications, empty (rings once) |
| `check.json` | [Checkmark](https://icons8.com/icon/kWLjE8PUmRA2/checkmark) | Hire sheet, the agent has started (draws once, holds at frame 12 of 28: the file loops and ends on an empty circle) |

## Not in git

This repo is public, and the licence (§179) forbids letting third parties
get at the files as standalone files. So the JSON files are git-ignored
(`/assets/lottie/icons8/*.json`, `/third_party/icons8/originals/`).
Without them the app still builds and the icons' space stays empty.

- **CI:** `dream-release.yml` and `dream-patch.yml` restore them from the
  repo secret `ICONS8_LOTTIE_TGZ` (a base64 tar.gz of the four files) and
  check them against `SHA256SUMS`. A missing or wrong secret fails the build.
- **Locally:** download them again (below), or ask for the tarball.

## How the files are made

1. Download each icon from its page as **JSON**, signed in to Icons8 with the
   GitHub button (the GitHub Student plan, active until 22 Dec 2026, unlocks
   JSON). Save the downloads as `originals/<file>.json`.
2. Plumpy draws everything black and makes the light parts by dropping a
   layer's or group's opacity to 35%. A colour filter can't tell those apart
   from the line, so make them solid white:

       python3 -I third_party/icons8/two_tone.py third_party/icons8/originals assets/lottie/icons8

3. Check the output against `SHA256SUMS`.

Downloaded 11 Dec 2026. SHA-256 of the originals, as Icons8 served them:

    fc204e110c46a0a19718ca77e3bf392a8585ce9fbfc0c1d5fafdbbcbd15b4448  bell.json
    10090c289e779a94020d09042c5edc5759f98946b7a71a85e36ce458081addd3  check.json
    36c2f13cc34238fd79faddae119bee00fd852f43de44c9a2552db3aaece88f12  search.json
    3bb4882a70950f6a178e575594376d42d996fbee09670aa8fcada2e1562e11ee  sparkling.json

## Licence and credit

- **Licence:** [Icons8 Universal Multimedia License Agreement](LICENSE.txt).
  Licensed third-party media, not open source. Recolouring is allowed for
  licensees ("reasonably modify while maintaining the integrity of Content").
- **Attribution:** required on the GitHub Student plan. The app credits
  Icons8 in Account → Settings → About ("Animations · Icons8", links to
  icons8.com). Name Icons8 in the store listing's credits too.
