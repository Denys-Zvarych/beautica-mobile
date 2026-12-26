"""Phase 646: render_all.py output-folder routing (hermetic: temp raw/out dirs, committed fixture).

Run: python3 -m unittest tests.test_render_all -v (from tools/store-assets).
render_all.py is a script, so it is run as a subprocess; raw_dir/out_dir are its positional args.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOL = HERE.parent
RAW = HERE / "fixtures" / "raw.png"
ROWS = json.loads((TOOL / "headlines.uk.json").read_text(encoding="utf-8"))
NAME, ROW = next(iter(ROWS.items()))  # one slide only: others are reported SKIPPED (missing raw)
ROLE = NAME.split("/")[0]


class RenderAllRoutingTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.raw = Path(tmp.name) / "raw"
        self.out = Path(tmp.name) / "out"
        (self.raw / ROW["raw"]).parent.mkdir(parents=True)
        shutil.copy(RAW, self.raw / ROW["raw"])

    def run_render(self, *extra):
        return subprocess.run(
            [sys.executable, str(TOOL / "render_all.py"), str(self.raw), str(self.out), *extra],
            capture_output=True, text=True, timeout=120,
        )

    def files(self):
        return sorted(p.relative_to(self.out).as_posix() for p in self.out.rglob("*.png"))

    def test_ios69_writes_to_app_store_folder_only(self):
        r = self.run_render("--size", "ios69")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.files(), [NAME.replace("/play-store/", "/app-store/")])
        self.assertTrue(self.files()[0].startswith(f"{ROLE}/app-store/"))

    def test_default_writes_to_play_store_folder(self):
        r = self.run_render()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.files(), [NAME])

    def test_explicit_play_matches_default(self):
        self.run_render("--size", "play")
        self.assertEqual(self.files(), [NAME])

    def test_insta_routing_unchanged_stays_in_play_store_folder(self):
        r = self.run_render("--size", "insta")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.files(), [NAME])

    def test_unknown_size_rejected_cleanly_with_no_output(self):
        r = self.run_render("--size", "nope")
        self.assertEqual(r.returncode, 2)
        self.assertNotIn("Traceback", r.stderr)
        self.assertEqual(self.files(), [])
        self.assertEqual(list(self.out.rglob("*")), [])


if __name__ == "__main__":
    unittest.main()
