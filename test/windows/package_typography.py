"""Regression tests for Windows badge and icon packaging, without a native build."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tool"))
from windows_typography import validate_assets, validate_source

ROOT = Path(__file__).resolve().parents[2]


class TypographyTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.data = Path(temp.name)
        self.assets = self.data / "flutter_assets"
        self.text = self.assets / "assets/typography"
        shutil.copytree(ROOT / "assets/typography", self.text)
        material = self.assets / "fonts/MaterialIcons-Regular.otf"
        material.parent.mkdir()
        material.write_bytes(b"subset fixture")
        self.fonts = [
            {"family": "MaterialIcons", "fonts": [{"asset": "fonts/MaterialIcons-Regular.otf"}]},
            {"family": "PiliDeskNumbers", "fonts": [
                {"asset": "assets/typography/Roboto-Bold.ttf", "weight": 700}
            ]},
        ]
        self.manifest = self.assets / "FontManifest.json"
        self.manifest.write_text(json.dumps(self.fonts), encoding="utf8")
        self.binary = self.assets / "AssetManifest.bin"
        self.binary.write_bytes(b"\x00".join(
            ("assets/typography/" + p.name).encode() for p in self.text.iterdir()
        ))
        (self.data / "app.so").write_bytes(b"snapshot\x00PiliDeskNumbers\x00")

    def test_valid_registration(self):
        validate_source(ROOT)
        validate_assets(self.data)

    def test_stale_registration(self):
        self.fonts.append({"family": "custom_icon", "fonts": []})
        self.manifest.write_text(json.dumps(self.fonts), encoding="utf8")
        with self.assertRaises(ValueError):
            validate_assets(self.data)

    def test_orphan_font(self):
        (self.text / "orphan.ttf").write_bytes(b"stale")
        with self.assertRaises(ValueError):
            validate_assets(self.data)

    def test_replaced_numeric_face(self):
        (self.text / "Roboto-Bold.ttf").write_bytes(b"unqualified")
        with self.assertRaises(ValueError):
            validate_assets(self.data)

    def test_missing_notice(self):
        (self.text / "Material-CC-BY-4.0.txt").unlink()
        with self.assertRaises(ValueError):
            validate_assets(self.data)

    def test_stale_binary_assets(self):
        self.binary.write_bytes(self.binary.read_bytes() + b"\x00digital_id_num\x00")
        with self.assertRaises(ValueError):
            validate_assets(self.data)

    def test_stale_aot(self):
        (self.data / "app.so").write_bytes(b"PiliDeskNumbers\x00custom_icon")
        with self.assertRaises(ValueError):
            validate_assets(self.data)


if __name__ == "__main__":
    unittest.main()
