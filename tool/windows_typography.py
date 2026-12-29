"""Check the licensed badge font and reject stale Windows font assets."""
import hashlib
import json
from pathlib import Path
import sys

FAMILY = "PiliDeskNumbers"
TYPE = Path("assets/typography")
RETIRED = (b"custom_icon", b"digital_id_num")
LICENSED = {
    "Roboto-Bold.ttf": "7d0b991ee3e0be7af01ad7ea8cd2beea6c00a25e679a0226b6737f079aafff86",
    "Apache-2.0.txt": "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30",
    "Material-CC-BY-4.0.txt": "be698262aecd042c0de6f886cc0af622f8def446462026992cc530275d8a9e74",
}
NUMBER = {"asset": "assets/typography/Roboto-Bold.ttf", "weight": 700}
MATERIAL = {"asset": "fonts/MaterialIcons-Regular.otf"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_text(root):
    for name, digest in LICENSED.items():
        path = root / TYPE / name
        require(path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == digest,
                f"Missing or changed font material: {name}")
    notice = root / TYPE / "NOTICE.txt"
    terms = notice.read_text(encoding="utf8") if notice.is_file() else ""
    for term in ("Roboto Bold", "Google Inc.", "Google LLC", "Material Icons",
                 "Apache-2.0.txt", "Material-CC-BY-4.0.txt", LICENSED["Roboto-Bold.ttf"]):
        require(term in terms, f"Missing font attribution: {term}")


def check_retired(path):
    data = path.read_bytes()
    require(not any(name in data for name in RETIRED), f"Stale font in {path.name}")
    return data


def validate_source(root):
    spec = check_retired(root / "pubspec.yaml")
    require(b"assets/fonts/" not in spec, "Legacy font folder exposed")
    require(("family: " + FAMILY).encode() in spec, "Missing badge family")
    for name in [*LICENSED, "NOTICE.txt"]:
        require((TYPE / name).as_posix().encode() in spec, f"Unregistered asset: {name}")
    check_text(root)


def validate_assets(data):
    root = data / "flutter_assets"
    manifest = json.loads(check_retired(root / "FontManifest.json"))
    registrations = {entry["family"]: entry["fonts"] for entry in manifest}
    require(len(registrations) == len(manifest), "Duplicate font family")
    require(registrations.get(FAMILY) == [NUMBER], "Unexpected badge font")
    require(registrations.get("MaterialIcons") == [MATERIAL], "Missing Material Icons")
    binary = check_retired(root / "AssetManifest.bin")
    aot = check_retired(data / "app.so")
    require(FAMILY.encode() in aot, "Missing badge style in release app")
    check_text(root)
    for name in [*LICENSED, "NOTICE.txt"]:
        require((TYPE / name).as_posix().encode() in binary, f"Missing in asset manifest: {name}")
    declared = {f["asset"] for group in registrations.values() for f in group}
    bundled = {p.relative_to(root).as_posix() for p in root.rglob("*")
               if p.is_file() and p.suffix.lower() in {".ttf", ".otf", ".ttc", ".woff", ".woff2"}}
    require(declared == bundled, "Font file inventory differs from FontManifest.json")
    for name in bundled:
        require(name in (NUMBER["asset"], MATERIAL["asset"]) or name.startswith("packages/"),
                f"Unreviewed application font: {name}")


if __name__ == "__main__":
    validate_source(Path(__file__).resolve().parents[1])
    if len(sys.argv) > 1:
        validate_assets(Path(sys.argv[1]))
    print("PASS badge face, symbol font registration and font notices")
