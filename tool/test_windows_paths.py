import unittest
import hashlib
from pathlib import Path
from windows_paths import path_leak, _ANGLE

class WindowsPathTests(unittest.TestCase):
    def test_escaped_windows_path_detected(self):
        self.assertTrue(path_leak('assets/example.txt', rb'C:\\Users\\fixture\\checkout\\secret.txt'))
    def test_real_path_never_ignored(self):
        self.assertTrue(path_leak('libglesv2.dll', rb'C:\Users\fixture\checkout\secret.txt'))
    def test_plain_or_escaped_utf16_path(self):
        for s in ('C:\\Users\\fixture\\checkout\\secret.txt', r'C:\\Users\\fixture\\checkout\\secret.txt'):
            self.assertTrue(path_leak('assets/example.bin', s.encode('utf-16-le')))
    def test_no_bare_filename_exception(self):
        self.assertTrue(path_leak('libGLESv2.dll', _ANGLE+b'file.cpp'))
        self.assertTrue(path_leak('data/libGLESv2.dll', _ANGLE+b'file.cpp'))
    def test_exact_root_verified_hash_only(self):
        data=_ANGLE+b'file.cpp'
        expected=hashlib.sha256(data).hexdigest()
        self.assertFalse(path_leak('libglesv2.dll',data,angle_sha256=expected))
        self.assertFalse(path_leak('libGLESv2.dll',data,angle_sha256=expected))
        self.assertTrue(path_leak('data/libglesv2.dll',data,angle_sha256=expected))
        self.assertTrue(path_leak('libglesv2.dll',data+b'changed',angle_sha256=expected))
        self.assertTrue(path_leak('libglesv2.dll',data+rb'C:\Users\fixture\secret.txt',angle_sha256=hashlib.sha256(data+rb'C:\Users\fixture\secret.txt').hexdigest()))
    def test_normal_url_not_path(self):
        self.assertFalse(path_leak('assets/site.txt',b'https://example.com/video/test'))

if __name__ == '__main__':
    unittest.main()
