"""Prepare the pinned Windows x64 media runtime and its source/relink companion.
Offline by default. The export is an input to CI, never a public release.
"""
import argparse
import hashlib
import json
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
LOCAL = ROOT / '.pilidesk'
NQ = LOCAL / 'native-qualification'
STAGE = LOCAL / 'windows-r5'
LOCK = json.loads((ROOT / 'tool/windows_native_candidate.json').read_text(encoding='utf8'))
KIT = '6632828816113391805bcf94cf0549a24f169a23b6946f09382d9c53537be10d'
APP = 'ac31bd7cc29ea4dd4b4578e7b7355f90b92cb1e8a68b164740559ecdfbeb827d'
SOURCE = 'c5e52a82395ae79b92d3caccb5021c645282e9c64ab2a33b3faadb3faa185f18'
BUNDLE = 'd0b5f5d4730d22910b4be6f006ecdda1609bd3b67e33f1f9c3f49113fc63dfff'
RELINK = 'r3/sabaru-local-relink/'
README = """PiliDesk Windows x64 native source and relink materials (R5)
For local review. The corresponding application tree and its own GPL-3.0
license must accompany the final release. Keep all third-party notices.

Extract under a fresh .pilidesk/native-qualification in a short path.
Use CPython 3.13 x64, Git for Windows, VS 2022 Build Tools, MSVC 14.44 and
the Windows 10.0.26100 SDK. Host tool versions/digests are pinned. To avoid
embedding a workstation path, only the host_tools keys have been shortened
to filenames. Tool digests, input records, recipe bytes and all 19 output
hashes are unchanged. The output lock references this portable input lock.

Review the HTTPS URLs and hashes in verified-inputs-r5.lock.json. The cache
contains corresponding source and patches. Supply missing build tools via
the exact archives from the lock or run python replay3.py fetch. Then run
python replay3.py verify and python replay3.py rbuild. Do not use Python -O.
The recipe checks all 70 inputs, all 8 scripts and all 19 DLLs. This process
uses toolchain binaries. It does not bootstrap a compiler from source.

For relinking with compatible replacements, copy relink/ to a scratch path.
Check inputs.json before modifications. Replace the relevant .dll.a or
object files, run the pinned LLVM-MinGW clang.exe @mpv.rsp in relink/mpv.
For ANGLE use a VS x64 developer shell, create lib and bin subdirectories
in relink/angle and run the three commands in commands.json there in order,
adapting only the compiler/SDK locations to your installation. Shared DLLs
are ordinary app-local files. Back up your application before replacing
one, and preserve its dependent DLLs and import ABI. Package hash checks
are build-time checks only. See licenses/ and app-notices/ for the notices.
"""


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def encoded(obj):
    return (json.dumps(obj, sort_keys=True, indent=2) + '\n').encode()


def put(z, name, data):
    info = ZipInfo(name, date_time=(2026, 12, 27, 0, 0, 0))
    info.create_system = 0
    info.external_attr = 32
    z.writestr(info, data)


def release_files():
    files = {'bin/' + k: v for k, v in LOCK['dlls'].items()}
    files.update({'native-notices/' + k: v for k, v in LOCK['notices'].items()})
    files.update({'app-notices/' + k: v for k, v in LOCK['app_notices'].items()})
    files['app-notices/APP-NOTICES.json'] = APP
    files['native-source.zip'] = SOURCE
    return files


def assemble(stage):
    kit = NQ / 'materials/sabaru-source-relink-R5-LOCAL.zip'
    notices = NQ / 'app-notices-r5-LOCAL'
    require(digest(kit) == KIT and digest(notices / 'APP-NOTICES.json') == APP,
            'Missing or changed independently verified inputs')
    with ZipFile(kit) as z:
        require(len(z.namelist()) == len(set(z.namelist())) == 1200, 'Unexpected source kit')
        rows = z.read('CONTENTS.sha256').decode('utf-8-sig').splitlines()
        require(len(rows) == 1199, 'Incomplete source kit')
        manifest = {n: h.lower() for h, n in (row.split('  ', 1) for row in rows)}
        require(set(manifest) == set(z.namelist()) - {'CONTENTS.sha256'}, 'Source inventory')
        for name, h in manifest.items():
            with z.open(name) as f:
                require(hashlib.file_digest(f, 'sha256').hexdigest() == h, name)
        cfg = json.loads(z.read('verified-inputs-r5.lock.json'))
        seal = json.loads(z.read('verified-outputs-r5.lock.json'))
        require(seal['inputs'] == manifest['verified-inputs-r5.lock.json'], 'R5 lock mismatch')
        require(seal['dlls'] == LOCK['dlls'] and len(cfg['inputs']) == 70, 'Invalid R5 closure')
        for name, h in cfg['scripts'].items():
            require(manifest['recipe3/' + name] == h, name)
        for name, h in seal['dlls'].items():
            lib = NQ / 'r7verify' / cfg['locations'][name]
            require(digest(lib) == h and digest(NQ / 'r5/candidate' / name) == h, name)
            target = stage / 'bin' / name
            target.parent.mkdir(exist_ok=True)
            shutil.copyfile(lib, target)
        objects = json.loads(z.read(RELINK + 'inputs.json'))
        require(len(objects) == 676, 'Relink inventory')
        for name, h in objects.items():
            require(manifest[RELINK + name] == h, name)
        cfg['host_tools'] = {Path(n).name: h for n, h in cfg['host_tools'].items()}
        seal['inputs'] = hashlib.sha256(encoded(cfg)).hexdigest()
        extras = {'README.txt': README.encode(), 'verified-inputs-r5.lock.json': encoded(cfg),
                  'verified-outputs-r5.lock.json': encoded(seal)}
        for name, h in LOCK['notices'].items():
            require(manifest['licenses/' + name] == h, name)
            target = stage / 'native-notices' / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(z.read('licenses/' + name))
        for name in [*LOCK['app_notices'], 'APP-NOTICES.json']:
            target = stage / 'app-notices' / name
            target.parent.mkdir(exist_ok=True)
            target.write_bytes((notices / name).read_bytes())
            extras['app-notices/' + name] = target.read_bytes()
        # Exclude local build logs, absolute workspace paths and superseded recipes.
        with ZipFile(stage / 'native-source.zip', 'x') as out:
            for name in sorted(manifest):
                if name.startswith(('cache/', 'licenses/', 'recipe3/', RELINK)) or name in ('replay3.py', 'notices.lock.json'):
                    put(out, name.replace(RELINK, 'relink/'), z.read(name))
            for name in sorted(extras):
                put(out, name, extras[name])
    print('Verified all 1199 local material records and 676 relink inputs')


def verify(stage):
    files = release_files()
    actual = {p.relative_to(stage).as_posix() for p in stage.rglob('*') if p.is_file()}
    require(actual == set(files), 'Unexpected staged R5 inventory')
    for name, h in files.items():
        require(digest(stage / name) == h.lower(), 'Unexpected R5 file: ' + name)


def prepare(archive=None):
    if archive:
        require(digest(archive) == BUNDLE, 'Unrecognized R5 archive')
    if STAGE.exists():
        verify(STAGE)
    else:
        LOCAL.mkdir(exist_ok=True)
        with TemporaryDirectory(dir=LOCAL) as td:
            stage = Path(td) / 'stage'
            stage.mkdir()
            if archive:
                with ZipFile(archive) as z:
                    files = release_files()
                    require(sorted(z.namelist()) == sorted(files), 'Unexpected R5 archive entries')
                    for name in files:
                        dest = stage / name
                        dest.parent.mkdir(parents=True, exist_ok=True)
                        with z.open(name) as src, dest.open('xb') as out:
                            shutil.copyfileobj(src, out)
            else:
                assemble(stage)
            verify(stage)
            stage.rename(STAGE)
    print('PASS R5 media runtime, application notices and native source archive')


def export(stage, dest):
    verify(stage)
    with ZipFile(dest, 'x') as out:
        for name in sorted(release_files()):
            put(out, name, (stage / name).read_bytes())
    require(digest(dest) == BUNDLE, 'Export digest mismatch')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--archive', type=Path, help='Use a sealed offline R5 input archive')
    parser.add_argument('--export', type=Path, help='Export a verified input for a fresh checkout')
    args = parser.parse_args()
    prepare(args.archive)
    if args.export:
        export(STAGE, args.export)
