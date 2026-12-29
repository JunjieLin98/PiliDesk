"""Reject new analyzer findings without requiring upstream lint cleanup first."""
from collections import Counter
import argparse
import json
from pathlib import Path
import re

ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
DIAGNOSTIC = re.compile(r"^\s*(info|warning|error)\s+-\s*(.*?) - (.+?):\d+:\d+ - (\w+)\s*$")
SUMMARY = re.compile(r"\b(\d+) issues? found\.")


def parse_report(text):
    text = ANSI.sub("", text)
    findings = []
    for line in text.splitlines():
        match = DIAGNOSTIC.match(line)
        if match:
            severity, message, path, rule = match.groups()
            findings.append((severity, path.replace("\\", "/"), rule, message))
    summary = SUMMARY.search(text)
    reported = int(summary.group(1)) if summary else (0 if "No issues found" in text else None)
    if reported is None or reported != len(findings):
        raise ValueError("Analyzer did not produce a complete diagnostic summary")
    return Counter(findings)


def baseline_counter(records):
    return Counter((r["severity"], r["path"], r["rule"], r["message"]) for r in records)


def check_report(text, baseline, exit_code):
    if exit_code not in (0, 1):
        raise ValueError(f"Unexpected analyzer exit {exit_code}")
    present = parse_report(text)
    if exit_code and not present:
        raise ValueError("Analyzer failed without diagnostic evidence")
    unexpected = present - baseline
    if any(item[0] == "error" for item in present):
        raise ValueError("Analyzer reported errors")
    if unexpected:
        raise ValueError("New analyzer findings:\n" + "\n".join(f"{count}x {severity} {path} {rule}: {msg}" for (severity, path, rule, msg), count in sorted(unexpected.items())))
    return sum(present.values())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("--exit-code", required=True, type=int)
    args = parser.parse_args()
    try:
        count = check_report(args.log.read_text(encoding="utf-8-sig"), baseline_counter(json.loads(args.baseline.read_text(encoding="utf-8-sig"))), args.exit_code)
    except (OSError, ValueError, KeyError) as exc:
        parser.exit(1, f"Analyzer gate failed: {exc}\n")
    print(f"PASS analyzer: {count} existing findings, no errors or new findings")


if __name__ == "__main__":
    main()
