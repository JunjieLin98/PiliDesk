import pathlib, sys, tempfile, unittest
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "tool"))
from windows_build_inputs import verify_file, verify_extracted, stage_file, digest


class PinnedInputsTest(unittest.TestCase):
    def test_file_and_existing_stage_reject_wrong_bytes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            archive = root / "archive"
            archive.write_bytes(b"pinned")
            record = {"size": 6, "sha256": digest(archive)}
            output = root / "output"
            stage_file(record, output, archive)
            verify_file(output, record)
            output.write_bytes(b"wrong!")
            with self.assertRaises(ValueError):
                stage_file(record, output, archive)
            self.assertEqual(output.read_bytes(), b"wrong!")
            with self.assertRaises(ValueError):
                verify_file(root / "missing", record)

    def test_extracted_inventory_and_content(self):
        with tempfile.TemporaryDirectory() as tmp:
            build = pathlib.Path(tmp)
            folder = build / "package"
            folder.mkdir()
            header = folder / "header.h"
            header.write_bytes(b"pinned")
            artifacts = [{"destination": "package", "files": {"header.h": digest(header)}}]
            verify_extracted(build, artifacts)
            extra = folder / "unexpected.lib"
            extra.write_bytes(b"extra")
            with self.assertRaises(ValueError):
                verify_extracted(build, artifacts)
            extra.unlink()
            header.write_bytes(b"wrong!")
            with self.assertRaises(ValueError):
                verify_extracted(build, artifacts)
            header.unlink()
            with self.assertRaises(ValueError):
                verify_extracted(build, artifacts)


if __name__ == "__main__":
    unittest.main()
