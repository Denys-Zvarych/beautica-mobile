#!/usr/bin/env python3
"""Lightly Gaussian-blur person names / phones in raw screenshots. Writes copies."""
import json, sys
from pathlib import Path
from PIL import Image, ImageFilter, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2] / "store-assets"  # monorepo root store-assets/: raw captures + outputs
BOXES = json.load(open(HERE / "blur_boxes.json"))
RADIUS = 7

def blur(src, dst, boxes):
    im = Image.open(src).convert("RGB")
    for b in boxes:
        x0, y0, x1, y1 = b[:4]; r = b[4] if len(b) > 4 else RADIUS
        p = 14
        cx0, cy0, cx1, cy1 = max(0, x0-p), max(0, y0-p), min(im.width, x1+p), min(im.height, y1+p)
        crop = im.crop((cx0, cy0, cx1, cy1))
        bl = crop.filter(ImageFilter.GaussianBlur(r))
        mask = Image.new("L", crop.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((x0-cx0, y0-cy0, x1-cx0, y1-cy0), radius=8, fill=255)
        mask = mask.filter(ImageFilter.GaussianBlur(3 if r > 5 else 1))
        crop.paste(bl, (0, 0), mask)
        im.paste(crop, (cx0, cy0))
    dst.parent.mkdir(parents=True, exist_ok=True)
    im.save(dst)

for rel, boxes in BOXES.items():
    src = ROOT / rel
    d, name = rel.split("/")
    blur(src, ROOT / f"{d}-blur" / name, boxes)
    print("blurred", rel, len(boxes))
