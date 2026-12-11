"""Render every slide in headlines.uk.json: python3 render_all.py [raw_dir] [out_dir].

Defaults: raw_dir = out_dir = <monorepo>/store-assets; headlines.uk.json paths are <role>/screens/… (raw) and <role>/play-store/… (output).
Reuses frame.frame(); raw captures stay outside the repo.
"""
import json
import sys
from pathlib import Path

import frame

here = Path(__file__).parent
base = here.resolve().parents[2] / "store-assets"  # monorepo root store-assets/ (beautica-mobile/tools/store-assets -> root)
raw_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else base
out_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else base
out_dir.mkdir(parents=True, exist_ok=True)
for name, row in json.loads((here / "headlines.uk.json").read_text(encoding="utf-8")).items():
    if not (raw_dir / row["raw"]).exists():
        print("SKIPPED (missing raw):", row["raw"])
        continue
    (out_dir / name).parent.mkdir(parents=True, exist_ok=True)
    frame.frame(raw_dir / row["raw"], row["headline"], out_dir / name)
    print("rendered", out_dir / name)
