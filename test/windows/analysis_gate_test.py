from collections import Counter
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tool"))
from windows_analysis_gate import check_report, parse_report


class AnalyzerGateTest(unittest.TestCase):
    old = "info - Existing lint - lib\\example.dart:10:2 - old_lint\n1 issue found."
    moved = "info - Existing lint - lib/example.dart:20:3 - old_lint\n1 issue found."
    baseline = parse_report(old)

    def test_moved_or_removed_existing_diagnostic(self):
        self.assertEqual(check_report(self.moved, self.baseline, 1), 1)
        self.assertEqual(check_report("No issues found!", self.baseline, 0), 0)

    def test_new_or_incomplete_diagnostic_rejected(self):
        for text in ("warning - New issue - lib/example.dart:1:1 - new_lint\n1 issue found.", self.old.replace("1 issue", "2 issues"), "network failure", "error - New error - lib/example.dart:1:1 - bad\n1 issue found."):
            with self.subTest(text=text):
                with self.assertRaises(ValueError):
                    check_report(text, self.baseline, 1)

    def test_duplicate_is_new(self):
        with self.assertRaises(ValueError):
            check_report(self.old.splitlines()[0] + "\n" + self.moved.replace("1 issue", "2 issues"), self.baseline, 1)


if __name__ == "__main__":
    unittest.main()
