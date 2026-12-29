"""Check that the Windows bundle carries its complete source provenance notice."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class AttributionGate(unittest.TestCase):
    def test_no_template_copyright_or_unused_legacy_windows_icon(self):
        rc = (ROOT / "windows/runner/Runner.rc").read_text(encoding="utf-8-sig")
        self.assertNotIn("com.example", rc)
        self.assertIn("PiliPlus", rc)
        self.assertIn("PiliDesk", rc)
        self.assertFalse((ROOT / "windows/runner/resources/app_icon.ico").exists())
        self.assertIn('"pilidesk.ico"', rc)

    def test_provenance_document_is_checked_and_packaged(self):
        cmake = (ROOT / "windows/CMakeLists.txt").read_text(encoding="utf-8")
        check = (ROOT / "tool/check_windows.ps1").read_text(encoding="utf-8")
        package = (ROOT / "tool/windows.ps1").read_text(encoding="utf-8")
        self.assertIn('/UPSTREAM.md"', cmake)
        self.assertIn("'UPSTREAM.md'", check)
        self.assertIn('"$root/UPSTREAM.md"', package)
        self.assertTrue((ROOT / "UPSTREAM.md").is_file())


if __name__ == "__main__":
    unittest.main()
