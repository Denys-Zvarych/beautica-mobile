"""Phase 646: frame.py size table. Run: python3 -m unittest discover -s tests (from tools/store-assets)
or python3 -m pytest tests/test_sizes.py.

Hashes are SHA-256 of the decoded RGB pixels (not PNG bytes: encoder/zlib versions may differ),
captured with the pre-refactor frame.py on tests/fixtures/raw.png.
"""
import hashlib
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import frame  # noqa: E402

RAW = HERE / "fixtures" / "raw.png"
HEADLINE = "Line one\\nline two"
BASELINE_PLAY = "72de5a2818dd9ea2b0ec6860deebce35e14fecb9a1a71b9ec597dbec80457ee1"
BASELINE_INSTA = "c59d57a6465fff01cec2862ab2981b166bde1b48945d40b71fb4491e61283bde"


def render(size: str) -> Image.Image:
    with tempfile.TemporaryDirectory() as d:
        out = Path(d) / "out.png"
        frame.frame(RAW, HEADLINE, out, size)
        return Image.open(out).convert("RGB")


def pixel_hash(img: Image.Image) -> str:
    return hashlib.sha256(img.tobytes()).hexdigest()


class SizesTest(unittest.TestCase):
    def test_play_is_byte_identical_to_pre_refactor(self):
        img = render("play")
        self.assertEqual(img.size, (1080, 1920))
        self.assertEqual(pixel_hash(img), BASELINE_PLAY)

    def test_legacy_store_alias_is_play(self):
        self.assertEqual(pixel_hash(render("store")), BASELINE_PLAY)

    def test_insta_is_byte_identical_to_pre_refactor(self):
        img = render("insta")
        self.assertEqual(img.size, (1080, 1350))
        self.assertEqual(pixel_hash(img), BASELINE_INSTA)

    def test_ios69_is_exactly_1320x2868(self):
        self.assertEqual(render("ios69").size, (1320, 2868))

    def test_unknown_size_rejected(self):
        with self.assertRaises(ValueError):
            render("nope")


if __name__ == "__main__":
    unittest.main()
