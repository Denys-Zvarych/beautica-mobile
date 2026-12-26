#!/usr/bin/env python3
"""Frame a raw Beautica app screenshot into a store image (Google Play 1080x1920 by default).

Usage:
    python3 frame.py RAW.png "Line one\\nline two" OUT.png [--size play|insta|ios69]

The headline's line break may be a real newline or the two characters ``\\n``.
Output: RGB PNG (no alpha) of the --size canvas (see SIZES).

Layout (calibrated against store-assets/<role>/play-store-live/NN-<screen>.png):
  * background  - assets/background.png (warm-beige blurred plate + phone shadow,
                  extracted from the original set); procedural fallback if missing
  * headline    - Comfortaa Bold, two lines centred, line 1 #4A3322, line 2 #6A4A28
  * phone       - golden-brown edge #8A6840, near-black bezel #241912, camera dot,
                  side button; screen 680x1360 at (200,462)
  * screen      - raw 720x1600 cropped to y 60..1500 (status bar + nav bar removed)
"""
from __future__ import annotations

import argparse
import sys
from functools import lru_cache
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
FONT_PATH = HERE / "fonts" / "Comfortaa-wght.ttf"
BG_PATH = HERE / "assets" / "background.png"

# Output canvases (--size). play = Google Play (the reference layout all constants below are
# calibrated on), insta = Instagram 4:5 feed post, ios69 = App Store iPhone 6.9" (phase 646).
SIZES = {"play": (1080, 1920), "insta": (1080, 1350), "ios69": (1320, 2868)}
SIZE_ALIASES = {"store": "play"}  # legacy spelling of --size play
W, H = SIZES["play"]

# VelvetTouch palette
BASE = (0xE6, 0xDD, 0xD0)
ACCENT = (0xB8, 0x9A, 0x7A)
MOCHA = (0x6A, 0x4A, 0x28)
HEADLINE_COLORS = [(0x4A, 0x33, 0x22), MOCHA]  # line 1 darker, line 2 mocha

# Headline
FONT_WEIGHT = 700
FONT_SIZE = 66
LINE_BASELINES = [179, 267]  # baseline y of each line
HEADLINE_MAX_W = 1000  # warn when a line is wider than this
HEADLINE_FIT_W = 940   # shrink the font (both lines, same size) so the widest line fits; keeps >= 100 px side margins
HEADLINE_MIN_SIZE = 56 # never shrink below this (floor); wider lines still warn

# Phone geometry (inclusive pixel boxes, as measured on the reference)
EDGE_BOX = (174, 436, 906, 1848)
EDGE_R = 96
EDGE_COLOR = (0x8A, 0x68, 0x40)
BEZEL_BOX = (178, 440, 902, 1844)
BEZEL_R = 92
BEZEL_COLOR = (0x24, 0x19, 0x12)
SCREEN_BOX = (200, 462, 879, 1821)
SCREEN_R = 68
CAMERA_BOX = (529, 478, 551, 500)
CAMERA_COLOR = (0x12, 0x0C, 0x08)
BUTTON_BOX = (904, 740, 910, 860)
BUTTON_R = 3

# Instagram 4:5 feed post (--size insta): same plate, headline and phone, re-laid out
INSTA_W, INSTA_H = SIZES["insta"]
INSTA_FONT_SIZE = 60
INSTA_LINE_BASELINES = [118, 196]
INSTA_PHONE_TOP = 262          # y of the phone's outer edge
INSTA_PHONE_SCALE = 0.735      # phone scale vs the store layout (1413 px tall -> ~1039 px)
BG_CLEAN_BAND = 400            # top rows of assets/background.png that hold no baked phone

# App Store 6.9" (--size ios69): headline block and phone scale from width (IOS_K), the phone and its
# screen grow in height to fill the taller 19.5:9 canvas; bottom margin scales like the store layout.
IOS_W, IOS_H = SIZES["ios69"]
IOS_K = IOS_W / W

# Raw screenshot crop (in 720x1600 raw pixels); scaled proportionally for other sizes
RAW_REF_W = 720
RAW_CROP_TOP = 60
RAW_CROP_BOTTOM = 1500


def load_font(size: int, weight: int) -> ImageFont.FreeTypeFont:
    font = ImageFont.truetype(str(FONT_PATH), size)
    try:
        font.set_variation_by_axes([weight])
    except OSError:
        pass  # static font file: weight fixed
    return font


def procedural_background() -> Image.Image:
    """Fallback when assets/background.png is missing: soft beige blobs + phone shadow."""
    bg = Image.new("RGB", (W, H), BASE)
    d = ImageDraw.Draw(bg)
    d.rectangle((0, 0, W, 420), fill=(233, 226, 214))
    d.ellipse((-300, 520, 520, 760), fill=(212, 200, 182))
    d.ellipse((380, 220, 1300, 520), fill=(219, 209, 193))
    d.rectangle((0, 1500, W, H), fill=(214, 200, 180))
    bg = bg.filter(ImageFilter.GaussianBlur(90))
    shadow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        (EDGE_BOX[0] + 14, EDGE_BOX[1] + 28, EDGE_BOX[2] + 14, EDGE_BOX[3] + 28),
        EDGE_R, fill=110)
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    return Image.composite(Image.new("RGB", (W, H), (110, 84, 58)), bg, shadow)


def background() -> Image.Image:
    if BG_PATH.exists():
        return Image.open(BG_PATH).convert("RGB").resize((W, H))
    return procedural_background()


def screen_content(raw_path: Path) -> Image.Image:
    raw = Image.open(raw_path).convert("RGB")
    k = raw.width / RAW_REF_W
    top, bottom = round(RAW_CROP_TOP * k), round(RAW_CROP_BOTTOM * k)
    sw = SCREEN_BOX[2] - SCREEN_BOX[0] + 1
    sh = SCREEN_BOX[3] - SCREEN_BOX[1] + 1
    crop = raw.crop((0, top, raw.width, bottom))
    # keep aspect: fit width, then centre-crop / pad height to the screen box
    scaled_h = round(crop.height * sw / crop.width)
    crop = crop.resize((sw, scaled_h), Image.LANCZOS)
    out = Image.new("RGB", (sw, sh), BASE)
    out.paste(crop, (0, 0))
    return out


def draw_headline(img: Image.Image, text: str, font_size: int = FONT_SIZE,
                  line_baselines: list[int] = LINE_BASELINES, *, fit_w: int = HEADLINE_FIT_W,
                  min_size: int = HEADLINE_MIN_SIZE, max_w: int = HEADLINE_MAX_W) -> None:
    lines = text.replace("\\n", "\n").split("\n")
    font = load_font(font_size, FONT_WEIGHT)
    d = ImageDraw.Draw(img)
    widest = max(d.textlength(line, font=font) for line in lines)
    if widest > fit_w:
        shrunk = max(min_size, int(font_size * fit_w / widest))
        font = load_font(shrunk, FONT_WEIGHT)
    if len(lines) == 1:
        baselines = [(line_baselines[0] + line_baselines[1]) // 2]
    else:
        gap = line_baselines[1] - line_baselines[0]
        start = line_baselines[0] - gap * (len(lines) - 2) // 2
        baselines = [start + i * gap for i in range(len(lines))]
    for i, (line, y) in enumerate(zip(lines, baselines)):
        color = HEADLINE_COLORS[min(i, len(HEADLINE_COLORS) - 1)]
        w = d.textlength(line, font=font)
        if w > max_w:
            print(f"warning: headline line {line!r} is {w:.0f}px wide (> {max_w})", file=sys.stderr)
        d.text(((img.width - w) // 2, y), line, font=font, fill=color, anchor="ls")


def draw_phone(img: Image.Image, raw_path: Path) -> None:
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(EDGE_BOX, EDGE_R, fill=EDGE_COLOR)
    d.rounded_rectangle(BEZEL_BOX, BEZEL_R, fill=BEZEL_COLOR)
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(SCREEN_BOX, SCREEN_R, fill=255)
    layer = Image.new("RGB", img.size, BASE)
    layer.paste(screen_content(raw_path), SCREEN_BOX[:2])
    img.paste(layer, (0, 0), mask)
    d.ellipse(CAMERA_BOX, fill=CAMERA_COLOR)
    d.rounded_rectangle(BUTTON_BOX, BUTTON_R, fill=MOCHA)


def _plate(size: tuple[int, int], phone_box: tuple[int, int, int, int], edge_r: int,
           shadow_dx: int, shadow_dy: int, shadow_blur: int, soften: int) -> Image.Image:
    """Plate for a non-store canvas: the clean (phone-free) top band of the store plate,
    stretched and softened, plus a soft phone drop shadow at the phone position.
    Cached per parameter set; callers draw on the plate, so each gets its own copy."""
    return _plate_cached(size, phone_box, edge_r, shadow_dx, shadow_dy, shadow_blur, soften).copy()


@lru_cache(maxsize=4)
def _plate_cached(size: tuple[int, int], phone_box: tuple[int, int, int, int], edge_r: int,
                  shadow_dx: int, shadow_dy: int, shadow_blur: int, soften: int) -> Image.Image:
    if BG_PATH.exists():
        band = Image.open(BG_PATH).convert("RGB").resize((W, H)).crop((0, 0, W, BG_CLEAN_BAND))
    else:
        band = procedural_background().crop((0, 0, W, BG_CLEAN_BAND))
    bg = band.resize(size, Image.BICUBIC).filter(ImageFilter.GaussianBlur(soften))
    x0, y0, x1, y1 = phone_box
    shadow = Image.new("L", bg.size, 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        (x0 + shadow_dx, y0 + shadow_dy, x1 + shadow_dx, y1 + shadow_dy), edge_r, fill=110)
    shadow = shadow.filter(ImageFilter.GaussianBlur(shadow_blur))
    return Image.composite(Image.new("RGB", bg.size, (110, 84, 58)), bg, shadow)


def insta_background() -> Image.Image:
    """4:5 plate: see _plate."""
    return _plate((INSTA_W, INSTA_H), insta_phone_box(), round(EDGE_R * INSTA_PHONE_SCALE), 10, 20, 22, 10)


def insta_phone_box() -> tuple[int, int, int, int]:
    """Edge box of the scaled phone on the 4:5 canvas (centred horizontally)."""
    pw = round((EDGE_BOX[2] - EDGE_BOX[0] + 1) * INSTA_PHONE_SCALE)
    ph = round((EDGE_BOX[3] - EDGE_BOX[1] + 1) * INSTA_PHONE_SCALE)
    x0 = (INSTA_W - pw) // 2
    return x0, INSTA_PHONE_TOP, x0 + pw - 1, INSTA_PHONE_TOP + ph - 1


def phone_layer(raw_path: Path) -> Image.Image:
    """The phone (edge, bezel, screen, camera, button) drawn at store geometry on a
    transparent canvas, cropped to the phone's own bounds (EDGE_BOX + side button)."""
    rgb = Image.new("RGB", (W, H), BASE)
    draw_phone(rgb, raw_path)
    alpha = Image.new("L", (W, H), 0)
    ad = ImageDraw.Draw(alpha)
    ad.rounded_rectangle(EDGE_BOX, EDGE_R, fill=255)
    ad.rounded_rectangle(BUTTON_BOX, BUTTON_R, fill=255)
    rgb.putalpha(alpha)
    return rgb.crop((EDGE_BOX[0], EDGE_BOX[1], BUTTON_BOX[2] + 1, EDGE_BOX[3] + 1))


def frame_insta(raw_path: Path, headline: str) -> Image.Image:
    img = insta_background()
    draw_headline(img, headline, INSTA_FONT_SIZE, INSTA_LINE_BASELINES)
    layer = phone_layer(raw_path)
    layer = layer.resize((round(layer.width * INSTA_PHONE_SCALE),
                          round(layer.height * INSTA_PHONE_SCALE)), Image.LANCZOS)
    x0, y0, _, _ = insta_phone_box()
    img.paste(layer, (x0, y0), layer)
    return img


def _k(v: float) -> int:
    return round(v * IOS_K)


def ios_boxes() -> dict:
    """ios69 phone geometry: x/width scale with IOS_K, the phone is stretched in height down to
    the same (scaled) bottom margin as the store layout."""
    top, bottom = _k(EDGE_BOX[1]), IOS_H - 1 - _k(H - 1 - EDGE_BOX[3])
    x0 = _k(EDGE_BOX[0])
    x1 = IOS_W - 1 - x0
    bezel_in, screen_in = _k(BEZEL_BOX[0] - EDGE_BOX[0]), _k(SCREEN_BOX[0] - EDGE_BOX[0])
    cx = (x0 + x1) // 2
    cam_r = _k((CAMERA_BOX[2] - CAMERA_BOX[0]) / 2)
    cam_cy = top + _k(CAMERA_BOX[1] - EDGE_BOX[1]) + cam_r
    return {
        "edge": (x0, top, x1, bottom), "edge_r": _k(EDGE_R),
        "bezel": (x0 + bezel_in, top + bezel_in, x1 - bezel_in, bottom - bezel_in), "bezel_r": _k(BEZEL_R),
        "screen": (x0 + screen_in, top + screen_in, x1 - screen_in, bottom - screen_in), "screen_r": _k(SCREEN_R),
        "camera": (cx - cam_r, cam_cy - cam_r, cx + cam_r, cam_cy + cam_r),
        "button": (x1 + 1 + _k(BUTTON_BOX[0] - EDGE_BOX[2] - 1), top + _k(BUTTON_BOX[1] - EDGE_BOX[1]),
                   x1 + 1 + _k(BUTTON_BOX[2] - EDGE_BOX[2] - 1), top + _k(BUTTON_BOX[3] - EDGE_BOX[1])),
    }


def ios_screen_content(raw_path: Path, box: tuple[int, int, int, int]) -> Image.Image:
    """Capture fitted to the screen width, whole (no Android bar crop: a real iOS capture is native
    1320x2868 incl. its own status bar); taller than the screen -> bottom cropped, shorter -> BASE padded."""
    raw = Image.open(raw_path).convert("RGB")
    sw, sh = box[2] - box[0] + 1, box[3] - box[1] + 1
    scaled = raw.resize((sw, round(raw.height * sw / raw.width)), Image.LANCZOS)
    out = Image.new("RGB", (sw, sh), BASE)
    out.paste(scaled, (0, 0))
    return out


def frame_ios69(raw_path: Path, headline: str) -> Image.Image:
    g = ios_boxes()
    img = _plate((IOS_W, IOS_H), g["edge"], g["edge_r"], _k(10), _k(20), _k(22), _k(10))
    draw_headline(img, headline, _k(FONT_SIZE), [_k(b) for b in LINE_BASELINES],
                  fit_w=_k(HEADLINE_FIT_W), min_size=_k(HEADLINE_MIN_SIZE), max_w=_k(HEADLINE_MAX_W))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(g["edge"], g["edge_r"], fill=EDGE_COLOR)
    d.rounded_rectangle(g["bezel"], g["bezel_r"], fill=BEZEL_COLOR)
    sx0, sy0, sx1, sy1 = g["screen"]
    mask = Image.new("L", (sx1 - sx0 + 1, sy1 - sy0 + 1), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sx1 - sx0, sy1 - sy0), g["screen_r"], fill=255)
    img.paste(ios_screen_content(raw_path, g["screen"]), (sx0, sy0), mask)
    d.ellipse(g["camera"], fill=CAMERA_COLOR)
    d.rounded_rectangle(g["button"], _k(BUTTON_R), fill=MOCHA)
    return img


def frame(raw_path: Path, headline: str, out_path: Path, size: str = "play") -> None:
    size = SIZE_ALIASES.get(size, size)
    if size not in SIZES:
        raise ValueError(f"unknown size {size!r}; choose from {sorted(SIZES)}")
    if size == "ios69":
        img = frame_ios69(raw_path, headline)
    elif size == "insta":
        img = frame_insta(raw_path, headline)
    else:
        img = background()
        draw_headline(img, headline)
        draw_phone(img, raw_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(out_path, "PNG", optimize=True)


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("raw", type=Path, help="raw device screenshot (720x1600 or same aspect)")
    p.add_argument("headline", help='two-line headline, "\\n" separates lines')
    p.add_argument("out", type=Path, help="output PNG path")
    p.add_argument("--size", choices=[*SIZES, *SIZE_ALIASES], default="play",
                   help="play = 1080x1920 Google Play (default); insta = 1080x1350 Instagram 4:5 feed post; "
                        "ios69 = 1320x2868 App Store iPhone 6.9\"")
    a = p.parse_args(argv)
    frame(a.raw, a.headline, a.out, a.size)
    print(a.out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
