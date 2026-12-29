"""Fail closed if the unlicensed remote UI helper re-enters the resolved build."""
from pathlib import Path
import hashlib
import re

ROOT = Path(__file__).resolve().parents[1]
LOCAL = 'packages/pilidesk_compat'
HISTORICAL_REFRESH_SHA256 = '16584e2f5836389934eadb14f5ff3e093b484e93c8813033568826b66ea11bc3'
REQUIRED = (
    'pubspec.yaml', 'LICENSE', 'NOTICE.md',
    'LICENSES/MIT-extended_nested_scroll_view.txt',
    'lib/refresh_scroll_physics_mixin.dart', 'lib/video_box_constraints.dart',
    'lib/image_layout/image_layout.dart', 'lib/image_layout/fade_image_layout.dart',
    'lib/resize_image/image.dart', 'lib/resize_image/resize_image_mixin.dart',
)


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def verify(root):
    root = Path(root)
    pubspec = (root / 'pubspec.yaml').read_text(encoding='utf-8')
    resolved = (root / 'pubspec.lock').read_text(encoding='utf-8')
    # Generated lock YAML has one space-quoted relative path, not a Git identity.
    entry = re.findall(r'(?ms)^  piliplus_share:\n(.*?)(?=^  [\w-]+:|^sdks:|\Z)', resolved)
    require(len(entry) == 1, 'Expected one compatibility-package lock entry')
    lock = entry[0]
    require(bool(re.search(r'(?m)^    source: path$', lock)), 'Compatibility helper must resolve locally')
    require(bool(re.search(r'(?m)^      path: "?packages/pilidesk_compat"?$', lock)) and
            bool(re.search(r'(?m)^      relative: true$', lock)), 'Unexpected compatibility source path')
    require(not re.search(r'(?m)^      (url|resolved-ref|ref):', lock), 'Remote compatibility dependency is forbidden')
    sections = {}
    for name in ('dependencies', 'dependency_overrides'):
        match = re.search(rf'(?ms)^{name}:\n(.*?)(?=^\w|\Z)', pubspec)
        require(match is not None, f'Missing {name}')
        sections[name] = match.group(1)
        matches = re.findall(r'(?ms)^  piliplus_share:\n(.*?)(?=^  [\w-]+:|\Z)', sections[name])
        require(len(matches) == 1 and matches[0].strip() == f'path: {LOCAL}',
                f'{name} must point the compatibility helper at its local source')
    require('github.com/bggRGjQaUbCoE/piliplus_share' not in pubspec, 'Remote compatibility source present')
    package = root / LOCAL
    for name in REQUIRED:
        file = package / name
        require(file.is_file() and not file.is_symlink() and file.stat().st_size > 0,
                f'Missing local compatibility source or license: {name}')
    require('name: piliplus_share' in (package / 'pubspec.yaml').read_text(encoding='utf-8'),
            'Unexpected local package identity')
    attributes = (root / '.gitattributes').read_text(encoding='utf-8').splitlines()
    require(f'{LOCAL}/lib/refresh_scroll_physics_mixin.dart text eol=lf' in attributes,
            'Historical MIT source must preserve its LF byte identity on checkout')
    require('pubspec.lock text eol=lf' in attributes, 'Lockfile must preserve canonical LF format')
    refresh = (package / 'lib/refresh_scroll_physics_mixin.dart').read_bytes()
    require(hashlib.sha256(refresh).hexdigest() == HISTORICAL_REFRESH_SHA256,
            'Historical MIT refresh source changed without provenance review')
    mit = (package / 'LICENSES/MIT-extended_nested_scroll_view.txt').read_text(encoding='utf-8').strip()
    require('MIT License' in mit and 'Copyright (c) 2018 zmtzawqlp' in mit,
            'Historical MIT license missing')
    notice = (root / 'NOTICE.md').read_text(encoding='utf-8')
    require(mit in notice, 'Historical MIT license not included in packaged NOTICE.md')
    require(HISTORICAL_REFRESH_SHA256 in (package / 'NOTICE.md').read_text(encoding='utf-8'),
            'Historical refresh provenance digest missing')


if __name__ == '__main__':
    try:
        verify(ROOT)
    except (ValueError, OSError) as exc:
        raise SystemExit(f'FAIL licensed compatibility source: {exc}')
    print('PASS locally licensed compatibility dependency, exact historical source and package notice')
