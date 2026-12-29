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

    def test_whitespace_recipient_cannot_trigger_upload_of_absent_envelope(self):
        text = (ACTIVE / "win_x64.yml").read_text(encoding="utf-8")
        self.assertIn("id: seal_qualification", text)
        self.assertIn("[string]::IsNullOrWhiteSpace($env:PILIDESK_REVIEW_CERT)", text)
        self.assertIn("if: ${{ steps.seal_qualification.outputs.sealed == 'true' }}", text)
        self.assertNotIn("if: ${{ inputs.qualification_recipient != '' }}", text)
        self.assertIn("if-no-files-found: error", text)

    def test_flutter_archive_requires_verified_staging_and_https_redirects(self):
        text = (ROOT / "tool/windows.ps1").read_text(encoding="utf-8")
        self.assertIn("Get-PiliVerifiedArchive", text)
        self.assertIn("--proto-redir '=https'", text)
        self.assertNotIn("--continue-at -", text)
        self.assertTrue((ROOT / "tool/windows_verified_download.ps1").is_file())

    def test_hosted_qualification_requires_install_parity_before_sealing(self):
        text = (ACTIVE / "win_x64.yml").read_text(encoding="utf-8")
        package = text.index("./tool/windows.ps1 Package")
        install = text.index("./tool/windows_installer_qualification.ps1")
        seal = text.index("id: seal_qualification")
        self.assertLess(package, install)
        self.assertLess(install, seal)
        self.assertIn("dist/WINDOWS_INSTALLER_QUALIFICATION.json", text)
        self.assertNotIn("continue-on-error: true", text)
        script = (ROOT / "tool/windows_installer_qualification.ps1").read_text(encoding="utf-8")
        for required in ("PILIDESKQA=1", "VERYSILENT", "same-version-reinstall", "Get-FileHash",
                         "Capture-UserInstallFootprint", "Start-Process", "WindowStyle Hidden"):
            self.assertIn(required, script)

    def test_inno_deprecation_is_removed_without_widening_architecture(self):
        text = (ROOT / "windows/packaging/exe/inno_setup.iss").read_text(encoding="utf-8-sig")
        for option in ["ArchitecturesAllowed", "ArchitecturesInstallIn64BitMode"]:
            self.assertRegex(text, r"(?m)^" + option + "=x64os$")
            self.assertNotRegex(text, r"(?m)^" + option + "=x64(?:compatible)?$")

    def test_harness_material_ui_pin_is_derived_from_root_lock(self):
        text = (ROOT / "tool/windows_widgets.ps1").read_text(encoding="utf-8")
        self.assertIn("pubspec.lock", text)
        self.assertIn("$materialUiVersion", text)
        self.assertNotIn("material_ui: 1.14.0", text)
        self.assertIn("flutter_smart_dialog:", text)
        self.assertIn("dialogPackageUri", text)
        self.assertIn("windows_shortcut_modal_test.dart", text)
        self.assertIn("Different package:", text)


if __name__ == "__main__":
    unittest.main()
