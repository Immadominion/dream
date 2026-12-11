# Agent profile pictures

Shipped: `assets/images/agents/{rider,scout,carry,shadow}.webp` (512×512, webp q88).

- Source: generated on 11 Dec 2026 with Antigravity's image generator (`agy --print`, its built-in
  `image-generator` subagent), from Joel's request to drive Antigravity for the agents' pictures.
- Picks: `gen/{agent}-v1.jpg` (1024×1024). v2 and v3 of each are kept for comparison.
  `gen/rider-a1.jpg` was the style seed that the other three were matched to.
- Style: one glossy toy-robot design per agent; only the accent colour, prop and background change.
  Rider indigo with a rising light ribbon, Scout gold with binoculars, Carry emerald hugging coins,
  Shadow graphite, hooded, with an offset ghost silhouette.
- Checked as circle crops at 96 px and 40 px on a light background before shipping.
- Antigravity writes images into its own session folder (`~/.gemini/antigravity-cli/brain/<id>/`),
  not the working directory; copy them out from there.
- AI-generated. Name the generator in the app's credits.
