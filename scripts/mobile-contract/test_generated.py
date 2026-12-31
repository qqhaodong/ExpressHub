"""Detect drift between handoff tokens, parsing rules and the three shipped source trees."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from unittest import TestCase

ROOT = Path(__file__).resolve().parents[2]
INPUTS = Path("scripts/mobile-contract")


class NativeContractTest(TestCase):
    def test_regeneration_matches_checked_in_sources(self):
        # Generate away from the working tree. The design folder stays read-only.
        with tempfile.TemporaryDirectory() as folder:
            stage = Path(folder)
            source = stage / INPUTS
            source.mkdir(parents=True)
            for name in ("generate.py", "classification.json", "logistics-fields.json"):
                shutil.copyfile(ROOT / INPUTS / name, source / name)
            for name in ("web", "tests"):
                shutil.copytree(ROOT / INPUTS / name, source / name)
            tokens = Path("design/tokens/design-tokens.json")
            (stage / tokens).parent.mkdir(parents=True)
            shutil.copyfile(ROOT / tokens, stage / tokens)
            platforms = ("android", "ios", "harmony")
            selected = [name for name in platforms if (ROOT / name).is_dir()]
            self.assertTrue(selected)
            for name in selected:
                (stage / name).mkdir()
            subprocess.run(
                [sys.executable, "-B", source / "generate.py"], cwd=stage, check=True
            )
            outputs = [INPUTS / "web/reader.js", INPUTS / "web/route.js"]
            for name in platforms:
                if name not in selected:
                    self.assertFalse((stage / name).exists())
                    continue
                files = [
                    p.relative_to(stage)
                    for p in (stage / name).rglob("*")
                    if p.is_file()
                ]
                self.assertGreaterEqual(len(files), 7, name)
                outputs.extend(files)
            for path in outputs:
                with self.subTest(path=path):
                    self.assertTrue((ROOT / path).is_file())
                    self.assertEqual(
                        (ROOT / path).read_bytes(), (stage / path).read_bytes()
                    )
