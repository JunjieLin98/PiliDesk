"""Reject workstation paths in staged Windows binaries and documentation."""
from pathlib import Path
import re
import sys

# R5 uses a fixed virtual source root for ANGLE. Its entire DLL is also
# hash-checked in windows_candidate.ps1 before this narrow exception applies.
_ANGLE = b"p:/src/src/angle-native/"
# Ignore opaque binary bytes and single-letter URL fragments. Always detect
# the actual checkout separately, including single-character directories.
_DRIVE = re.compile(rb"(?:file:///[a-z]:/|[a-z]:/(?:users/|[a-z0-9_ .%-]{2,255}/[a-z0-9_ .%-]+/))")
_ROOT = Path(__file__).resolve().parents[1]


def path_leak(name: str, data: bytes) -> bool:
    for encoding in ("utf-8", "utf-16-le"):
        if b":" + (b"\x00" if encoding == "utf-16-le" else b"") not in data:
            continue
        content = data if encoding == "utf-8" else data.replace(b"\x00", b"")
        content = content.lower().replace(b"\\", b"/")
        if name == "libGLESv2.dll":
            content = content.replace(_ANGLE, b"")
        if _DRIVE.search(content):
            return True
        for prefix in (_ROOT.as_posix(), _ROOT.as_uri()):
            if (prefix.lower() + "/").encode() in content:
                return True
    return False


def main():
    root = Path(sys.argv[1]).resolve(strict=True)
    if not (root / "data/app.so").is_file():
        raise SystemExit("Missing Windows AOT application")
    files = [p for p in root.rglob("*") if p.is_file()]
    leaked = [str(p.relative_to(root)) for p in files if path_leak(p.name, p.read_bytes())]
    if leaked:
        raise SystemExit("Review absolute build paths: " + ", ".join(leaked))
    print(f"PASS no workstation paths detected in {len(files)} files")


if __name__ == "__main__":
    main()
