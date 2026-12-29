"""Pin the pre-link Windows third-party archives and all extracted inputs.

R5 separately verifies the replacement redistributable media payload. This
gate protects the older plugin headers/import libs and legacy build inputs,
which otherwise would be downloaded by upstream CMake using MD5 or NuGet IDs.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify_file(path, record):
    if (not path.is_file() or path.is_symlink()
            or path.stat().st_size != record["size"]
            or digest(path) != record["sha256"]):
        raise ValueError(f"Missing or mismatched pinned build input: {path}")


def stage_file(record, path, source=None):
    if path.exists():
        verify_file(path, record)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="input-", dir=path.parent) as temp:
        candidate = Path(temp) / path.name
        if source is None:
            subprocess.run(
                ["curl.exe", "--fail", "--silent", "--show-error", "--location",
                 "--proto", "=https", "--proto-redir", "=https", "--retry", "2",
                 "--max-time", "180", "--max-filesize", str(record["size"]),
                 "--output", str(candidate), record["url"]], check=True
            )
        else:
            verify_file(source, record)
            shutil.copyfile(source, candidate)
        verify_file(candidate, record)
        # Never replace a concurrently created, unverified file.
        if path.exists():
            verify_file(path, record)
        else:
            os.rename(candidate, path)


def staged_path(root, build, record):
    if record["filename"].endswith(".nupkg"):
        return root / ".pilidesk/pinned-build-inputs/nuget" / record["filename"]
    return build / record["filename"]


def stage(root, build, artifacts):
    for record in artifacts:
        destination = staged_path(root, build, record)
        cache = root / ".pilidesk/pinned-build-inputs/archives" / record["filename"]
        if record["filename"].endswith(".nupkg"):
            stage_file(record, destination)
        else:
            stage_file(record, cache)
            stage_file(record, destination, cache)


def verify_staged(root, build, artifacts):
    for record in artifacts:
        verify_file(staged_path(root, build, record), record)


def verify_extracted(build, artifacts):
    for record in artifacts:
        folder = build / record["destination"]
        expected = record["files"]
        actual = {p.relative_to(folder).as_posix(): p
                  for p in folder.rglob("*") if p.is_file()}
        if set(actual) != set(expected):
            missing, extra = set(expected) - set(actual), set(actual) - set(expected)
            raise ValueError(f"{record['destination']} inventory mismatch: "
                             f"missing={sorted(missing)}, extra={sorted(extra)}")
        for name, path in actual.items():
            if path.is_symlink() or digest(path) != expected[name]:
                raise ValueError(f"Unverified extracted build input: {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("stage", "verify-staged", "verify-extracted"))
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--build", type=Path)
    args = parser.parse_args()
    root = args.root.resolve()
    build = args.build.resolve() if args.build else root / "build/windows/x64"
    manifest = json.loads(Path(__file__).with_suffix(".json").read_text(encoding="utf-8"))
    if manifest["schema"] != 1:
        raise ValueError("Unexpected Windows input manifest schema")
    artifacts = manifest["artifacts"]
    if args.operation == "stage":
        stage(root, build, artifacts)
    verify_staged(root, build, artifacts)
    if args.operation == "verify-extracted":
        verify_extracted(build, artifacts)
    count = sum(len(a["files"]) for a in artifacts)
    print(f"PASS Windows {args.operation}: {len(artifacts)} pinned artifacts"
          + (f", {count} extracted files" if args.operation == "verify-extracted" else ""))


if __name__ == "__main__":
    main()
