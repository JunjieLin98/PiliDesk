"""Make the Windows-only, non-publishing workflow boundary regressible."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
ACTIVE = ROOT / ".github" / "workflows"
ARCHIVED = ROOT / ".github" / "upstream-workflows"
LEGACY = {"build.yml", "ios.yml", "jnigen.yml", "linux_x64.yml", "mac.yml"}


class ReleaseWorkflowGate(unittest.TestCase):
    def test_only_windows_qualification_and_verification_are_active(self):
        names = {p.name for p in ACTIVE.iterdir() if p.suffix in {".yml", ".yaml"}}
        self.assertEqual(names, {"win_x64.yml", "windows_ci.yml"})
        self.assertTrue(all((ARCHIVED / f).is_file() for f in LEGACY))

    def test_active_workflows_do_not_publish_or_use_floating_actions(self):
        for path in ACTIVE.iterdir():
            if path.suffix not in {".yml", ".yaml"}:
                continue
            text = path.read_text(encoding="utf-8")
            with self.subTest(workflow=path.name):
                self.assertIn("permissions: {}", text)
                for forbidden in ("write-all", "contents: write", "softprops/action-gh-release", "pull_request_target:"):
                    self.assertNotIn(forbidden, text)
                for action in re.findall(r"(?m)^\s*(?:-\s*)?uses:\s*([^\s#]+)", text):
                    self.assertRegex(action, r"^[\w.-]+/[\w./-]+@[0-9a-f]{40}$")


if __name__ == "__main__":
    unittest.main()
