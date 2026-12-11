"""Turn Icons8 Plumpy animations into a clean two-tone source.

Plumpy draws everything in black and makes the light parts by dropping a
layer's or a group's opacity (35%). A colour filter can't tell those apart
from the line, so this script makes the light parts solid white at full
opacity and leaves the line black. DreamAnimatedIcon then maps black to the
theme's line colour and white to its fill colour.

Usage (from the repo root):
    python3 -I third_party/icons8/two_tone.py third_party/icons8/originals assets/lottie/icons8

Reads every *.json in the first folder and writes the same names to the
second. Track-matte layers are left alone. Fails if a file has a colour that
is not black, or a part with animated opacity, so a new icon is checked by
hand rather than quietly drawn wrong.
"""

import json
import sys
from pathlib import Path

WHITE = [1, 1, 1, 1]


def static_opacity(prop):
    if prop is None:
        return 100
    if prop.get("a") == 1:
        raise SystemExit(f"animated opacity is not handled: {json.dumps(prop)[:80]}")
    k = prop["k"]
    return k[0] if isinstance(k, list) else k


def check_black(paint):
    c = paint["c"]
    if c.get("a") == 1 or [round(x, 4) for x in c["k"][:3]] != [0, 0, 0]:
        raise SystemExit(f"unexpected colour: {json.dumps(c)[:80]}")


def paint_white(items):
    """Make every fill and stroke under these shape items solid white."""
    for item in items:
        ty = item.get("ty")
        if ty in ("fl", "st"):
            check_black(item)
            item["c"]["k"] = list(WHITE)
        elif ty == "gr":
            paint_white(item.get("it", []))


def walk_groups(items, found, where):
    """Groups with a part opacity become white, the rest stay black."""
    for item in items:
        ty = item.get("ty")
        if ty in ("fl", "st"):
            check_black(item)
        elif ty == "gr":
            tr = next((i for i in item.get("it", []) if i.get("ty") == "tr"), None)
            if tr is not None and static_opacity(tr.get("o")) < 100:
                tr["o"]["k"] = 100
                paint_white(item["it"])
                found.append(f"{where} / group {item.get('nm', '?')!r}")
            else:
                walk_groups(item.get("it", []), found, where)


def convert(doc):
    found = []
    for layer in doc["layers"]:
        name = layer.get("nm", "?")
        if layer.get("td") == 1:  # a track matte: only its shape matters
            continue
        shapes = layer.get("shapes", [])
        if static_opacity(layer["ks"].get("o")) < 100:
            layer["ks"]["o"]["k"] = 100
            paint_white(shapes)
            found.append(f"layer {name!r}")
        else:
            walk_groups(shapes, found, f"layer {name!r}")
    return found


def main(src, dst):
    src, dst = Path(src), Path(dst)
    files = sorted(src.glob("*.json"))
    if not files:
        raise SystemExit(f"no .json files in {src}")
    for path in files:
        doc = json.loads(path.read_text())
        found = convert(doc)
        if not found:
            raise SystemExit(f"{path.name}: no light parts found")
        (dst / path.name).write_text(json.dumps(doc, separators=(",", ":")))
        print(f"{path.name}: white -> {', '.join(found)}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
