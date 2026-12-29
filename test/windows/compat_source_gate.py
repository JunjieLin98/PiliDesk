from pathlib import Path
import importlib.util
import shutil
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('windows_licensed_compat', ROOT / 'tool/windows_licensed_compat.py')
GATE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GATE)


class CompatibilitySourceGate(unittest.TestCase):
    def test_real_checkout(self):
        GATE.verify(ROOT)

    def test_rejects_wrong_lock_override_and_license(self):
        mutations = (
            ('pubspec.lock', 'source: path', 'source: git', 'must resolve locally'),
            ('pubspec.yaml', '  piliplus_share:\n    path: packages/pilidesk_compat',
             '  piliplus_share:\n    path: packages/unverified', 'must point'),
            ('packages/pilidesk_compat/lib/refresh_scroll_physics_mixin.dart',
             'typedef OnDrag', 'typedef ChangedDrag', 'changed without provenance'),
            ('NOTICE.md', 'Copyright (c) 2018 zmtzawqlp', 'Copyright unknown', 'not included'),
        )
        for relative, before, after, reason in mutations:
            with self.subTest(relative=relative), tempfile.TemporaryDirectory(prefix='pilidesk-compat-gate-') as scratch:
                directory = Path(scratch).resolve()
                for name in ('pubspec.yaml', 'pubspec.lock', 'NOTICE.md', '.gitattributes'):
                    shutil.copyfile(ROOT / name, directory / name)
                shutil.copytree(ROOT / GATE.LOCAL, directory / GATE.LOCAL)
                target = directory / relative
                contents = target.read_text(encoding='utf-8')
                # Only edit the compatibility lock entry if future packages also use paths.
                if relative == 'pubspec.lock':
                    start = contents.index('  piliplus_share:\n')
                    contents = contents[:start] + contents[start:].replace(before, after, 1)
                else:
                    self.assertIn(before, contents)
                    contents = contents.replace(before, after, 1)
                target.write_text(contents, encoding='utf-8')
                with self.assertRaisesRegex(ValueError, reason):
                    GATE.verify(directory)


if __name__ == '__main__':
    unittest.main()
