"""Reject workstation paths in staged Windows binaries and documentation."""
from pathlib import Path
import re
import sys
import hashlib
import json

# R5 uses a fixed virtual source root for ANGLE. Its entire DLL is also
# hash-checked in windows_candidate.ps1 before this narrow exception applies.
_ANGLE = b"p:/src/src/angle-native/"
# Ignore opaque binary bytes and single-letter URL fragments. Always detect
# the actual checkout separately, including single-character directories.
_DRIVE = re.compile(rb"(?:file:///[a-z]:/|[a-z]:/(?:users/|[a-z0-9_ .%-]{2,255}/[a-z0-9_ .%-]+/))")
_ROOT = Path(__file__).resolve().parents[1]


def path_leak(name: str, data: bytes, *, angle_sha256: str | None = None) -> bool:
    # The virtual source-root exception belongs to the hash-pinned DLL at
    # the bundle root, not another file with the same basename.
    allow_angle = (
        name.replace("\\", "/").casefold() == "libglesv2.dll"
        and angle_sha256 is not None
        and hashlib.sha256(data).hexdigest() == angle_sha256.casefold()
    )
    for encoding in ("utf-8", "utf-16-le"):
        if b":" + (b"\x00" if encoding == "utf-16-le" else b"") not in data:
            continue
        content = data if encoding == "utf-8" else data.replace(b"\x00", b"")
        content = re.sub(rb"\\+", b"/", content.lower())
        if allow_angle:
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
    lock = json.loads((Path(__file__).parent / "windows_native_candidate.json").read_text(encoding="utf-8-sig"))
    angle_sha256 = next(value for key, value in lock["dlls"].items() if key.casefold() == "libglesv2.dll")
    files = [p for p in root.rglob("*") if p.is_file()]
    leaked = [
        str(p.relative_to(root))
        for p in files
        if path_leak(p.relative_to(root).as_posix(), p.read_bytes(), angle_sha256=angle_sha256)
    ]
    if leaked:
        raise SystemExit("Review absolute build paths: " + ", ".join(leaked))
    print(f"PASS no workstation paths detected in {len(files)} files")


if __name__ == "__main__":
    main()
