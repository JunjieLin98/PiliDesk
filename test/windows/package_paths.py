"""Exercise the Windows distribution path gate without a Flutter install."""
from pathlib import Path
import hashlib
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tool"))
from windows_paths import path_leak


class PathTests(unittest.TestCase):
    def test_relative_and_package_uris(self):
        self.assertFalse(path_leak("app.so", b"package:pilidesk_generated/dart_plugin_registrant.dart"))
        self.assertFalse(path_leak("LICENSE", b"https://www.gnu.org/licenses/gpl-3.0.html"))

    def test_leaks_do_not_depend_on_the_current_checkout(self):
        cases = (r"F:\Users\builder\project\foo.h", "file:///D:/ci/runner/p/.dart_tool/r.dart",
                 "file:///E:/build%20here/.dart_tool/flutter_build/dart_plugin_registrant.dart",
                 "z:/src/build/windows/packages/wil/resource.h")
        for path in cases:
            for encoding in ("utf-8", "utf-16-le"):
                with self.subTest(path=path, encoding=encoding):
                    self.assertTrue(path_leak("plugin.dll", b"\x01"+path.encode(encoding)))

    def test_only_pinned_angle_source_prefix_is_expected(self):
        line = b"P:\\src\\src\\angle-native\\src\\libANGLE\\renderer.cpp"
        pinned = hashlib.sha256(line).hexdigest()
        self.assertTrue(path_leak("libGLESv2.dll", line))
        self.assertFalse(path_leak("libGLESv2.dll", line, angle_sha256=pinned))
        self.assertFalse(path_leak("libglesv2.DLL", line, angle_sha256=pinned))
        changed = line + b"\x00Z:\\work\\app\\project.cpp"
        self.assertTrue(path_leak("libGLESv2.dll", changed, angle_sha256=pinned))
        self.assertTrue(path_leak("libGLESv2.dll", changed,
                                  angle_sha256=hashlib.sha256(changed).hexdigest()))
        self.assertTrue(path_leak("nested/libGLESv2.dll", line, angle_sha256=pinned))
        self.assertTrue(path_leak("another.dll", line, angle_sha256=pinned))



if __name__ == "__main__":
    unittest.main()
