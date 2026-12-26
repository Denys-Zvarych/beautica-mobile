"""Render every slide in headlines.uk.json: python3 render_all.py [raw_dir] [out_dir] [--size play|insta|ios69].

Defaults: raw_dir = out_dir = <monorepo>/store-assets; headlines.uk.json paths are <role>/screens/… (raw) and <role>/play-store/… (output).
--size ios69 writes <role>/app-store/ instead of <role>/play-store/ (App Store 6.9", 1320x2868).
Reuses frame.frame(); raw captures stay outside the repo.
"""
import argparse
import json
from pathlib import Path

import frame

here = Path(__file__).parent
base = here.resolve().parents[2] / "store-assets"  # monorepo root store-assets/ (beautica-mobile/tools/store-assets -> root)


def main() -> None:
    ap = argparse.ArgumentParser(description="Render every slide in headlines.uk.json.")
    ap.add_argument("raw_dir", nargs="?", type=Path, default=base, help="raw captures dir (default: store-assets/)")
    ap.add_argument("out_dir", nargs="?", type=Path, default=base, help="output dir (default: store-assets/)")
    ap.add_argument("--size", choices=[*frame.SIZES, *frame.SIZE_ALIASES], default="play",
                    help="canvas size (default: play; 'store' is a legacy alias of play)")
    args = ap.parse_args()
    size = frame.SIZE_ALIASES.get(args.size, args.size)
    raw_dir, out_dir = args.raw_dir, args.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, row in json.loads((here / "headlines.uk.json").read_text(encoding="utf-8")).items():
        if not (raw_dir / row["raw"]).exists():
            print("SKIPPED (missing raw):", row["raw"])
            continue
        out_name = name.replace("/play-store/", "/app-store/") if size == "ios69" else name
        (out_dir / out_name).parent.mkdir(parents=True, exist_ok=True)
        frame.frame(raw_dir / row["raw"], row["headline"], out_dir / out_name, size)
        print("rendered", out_dir / out_name)


if __name__ == "__main__":
    main()
