# Beautica — Google Play screenshot framing

`frame.py` turns a raw device screenshot (720x1600, or any 9:20 capture) into a
1080x1920 RGB store image: warm-beige blurred background, two-line Comfortaa
headline, dark-brown phone mockup with the app screen (status bar and nav bar cropped).

## Requirements

Python 3 + Pillow (`python3 -m pip install pillow`). Nothing else.

## Run

```bash
cd beautica-mobile/tools/store-assets   # images live in the monorepo root: ../../../store-assets (S below)
S=../../../store-assets
python3 frame.py $S/client/screens/04-pick-time.png "Ваші записи —\nзавжди під рукою" $S/client/play-store/01-pick-time.png
```

- Arg 1: raw screenshot. Arg 2: headline, `\n` = line break (2 lines expected). Arg 3: output PNG.
- `--size insta` renders a 1080x1350 Instagram 4:5 feed post instead: same plate, headline
  (60 px) and phone mockup, phone scaled to 0.735 and centred under the headline. Default is
  `--size store` (1080x1920 Google Play), which is unchanged.

```bash
python3 frame.py --size insta $S/salon/screens/01-board.png "Майстрам:\nтри дні на одному екрані" $S/master/instagram/17-master-3day.png
```

- Line 1 is drawn in `#4A3322`, line 2 in mocha `#6A4A28`. Keep each line under ~1000 px
  (about 18 characters); the script warns on stderr when a line is wider.

Render the current store set (phase 606) from `headlines.uk.json`: `python3 render_all.py`
(default root `store-assets/`: raw captures `<role>/screens/`, output `<role>/play-store/`).

`headlines.v1.json` / `headlines.v1.unblurred.json` record the first live set (now `store-assets/<role>/play-store-live/`,
01–18 + Instagram); their raw captures were deleted on 2026-12-05, so they are history only.

## Blurring names

`blur_names.py` reads `blur_boxes.json` (`"raw2/x.png": [[x0,y0,x1,y1(,radius)], ...]`, raw
720x1600 pixel boxes) and writes Gaussian-blurred copies to `raw2-blur/` / `raw3-blur/`, never
touching the originals. Box keys name raw paths relative to `store-assets/`. Default radius 7; phone numbers blur only the last 4 digits with radius 5.

```bash
python3 blur_names.py   # paths in blur_boxes.json are relative to the root store-assets/ folder
```

## Files

- `frame.py` — the pipeline; all layout constants are at the top.
- `headlines.uk.json` — current store set (phase 606): output name, source raw, headline.
- `headlines.v1*.json` — first live set (history).
- `render_all.py` — renders `headlines.uk.json`.
- `blur_names.py` + `blur_boxes.json` — blur names/phones in raw captures.
- `assets/background.png` — background plate (blur + phone drop shadow) recovered from
  the original 8 images, so new images match the old ones exactly. If it is missing,
  `frame.py` falls back to an approximate procedural background.
- `fonts/Comfortaa-wght.ttf` — official Comfortaa variable font from `google/fonts`
  (OFL, see `fonts/OFL.txt`), drawn at weight 700, 66 px.

## Calibration

Against the original v1 posters (`<role>/play-store-live/`), the mean absolute pixel difference is 0.07–0.11
(on a 0–255 scale), and 99.6 % of pixels are identical. The only remaining differences
are glyph-edge anti-aliasing in the headline and about 40 px per screen corner.
