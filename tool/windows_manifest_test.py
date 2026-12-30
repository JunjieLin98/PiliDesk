from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / 'windows/runner/runner.exe.manifest'
INSTALLER = ROOT / 'windows/packaging/exe/inno_setup.iss'


class ManifestTests(unittest.TestCase):
    def test_windows_long_paths_and_non_elevated_execution_declared(self):
        root = ET.parse(MANIFEST).getroot()
        level = root.find('.//{urn:schemas-microsoft-com:asm.v3}requestedExecutionLevel')
        self.assertIsNotNone(level)
        self.assertEqual(level.attrib, {'level':'asInvoker','uiAccess':'false'})
        long_path = root.find('.//{http://schemas.microsoft.com/SMI/2016/WindowsSettings}longPathAware')
        self.assertIsNotNone(long_path)
        self.assertEqual(long_path.text, 'true')
        dpi = root.find('.//{http://schemas.microsoft.com/SMI/2016/WindowsSettings}dpiAwareness')
        self.assertEqual(dpi.text, 'PerMonitorV2')

    def test_runner_uses_executable_relative_data_and_restricted_dll_search(self):
        main = (ROOT / 'windows/runner/main.cpp').read_text(encoding='utf-8')
        link = (ROOT / 'windows/runner/CMakeLists.txt').read_text(encoding='utf-8')
        self.assertIn('PiliDeskConfigureDllSearch()', main)
        self.assertIn('PiliDeskApplicationDataDirectory()', main)
        self.assertNotIn('DartProject project(L"data")', main)
        self.assertLess(main.index('PiliDeskConfigureDllSearch()'), main.index('flutter::DartProject'))
        preload = main.index('if (!PiliDeskPreloadWindowApi())')
        self.assertLess(main.index('PiliDeskConfigureDllSearch()'), preload)
        self.assertLess(preload, main.index('flutter::DartProject'))
        self.assertIn('/DEPENDENTLOADFLAG:0xA00', link)

    def test_shortcuts_and_postinstall_start_in_the_application_directory(self):
        section = ''
        icons = 0
        runs = 0
        for line in INSTALLER.read_text(encoding='utf-8-sig').splitlines():
            line = line.strip()
            if line.startswith('['):
                section = line
            if section in ('[Icons]', '[Run]') and 'Filename:' in line and '{#DeskExe}' in line:
                self.assertIn('WorkingDir: "{app}"', line)
                if section == '[Icons]': icons += 1
                else: runs += 1
        self.assertEqual(icons, 3)
        self.assertEqual(runs, 1)


if __name__ == '__main__':
    unittest.main()
