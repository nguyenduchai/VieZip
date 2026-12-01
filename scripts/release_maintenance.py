#!/usr/bin/env python3
"""Retain one official VieZip release; move verified obsolete artifacts to Trash."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import tempfile
import uuid
import zipfile

BASE = Path(__file__).resolve().parents[1]
APP = Path('/Applications/VieZip.app')
BUNDLE_ID = 'com.example.VieZip'
# The app was called ZipBrowser up to build 28; its artifacts are obsolete releases of the same app.
LEGACY_APP = Path('/Applications/ZipBrowser.app')
LEGACY_BUNDLE_ID = 'com.example.ZipBrowser'
NAMES = ('VieZip', 'ZipBrowser')


def sha256(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def bundle_files(bundle):
    result = {}
    for path in bundle.rglob('*'):
        name = str(path.relative_to(bundle))
        if path.is_symlink():
            result[name] = {'link': os.readlink(path)}
        elif path.is_file():
            result[name] = {'sha256': sha256(path), 'mode': stat.S_IMODE(path.stat().st_mode)}
    return result


def info_for(app, allow_legacy=False):
    assert not app.is_symlink(), f'Refusing a symlink bundle: {app}'
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    allowed = {BUNDLE_ID, LEGACY_BUNDLE_ID} if allow_legacy else {BUNDLE_ID}
    assert info.get('CFBundleIdentifier') in allowed, f'Foreign bundle: {app}'
    for key in ['CFBundleShortVersionString', 'CFBundleVersion']:
        assert re.fullmatch(r'\d+(?:\.\d+)*', info[key]), f'Invalid {key}'
    return info


def release_names(info):
    stem = f"VieZip-{info['CFBundleShortVersionString']}-build{info['CFBundleVersion']}"
    return [stem + '-macOS.zip', stem + '-source.zip', stem + '-SHA256SUMS.txt']


def release_key(version, build):
    numbers = tuple(int(x) for x in version.split('.'))
    return (numbers + (0,) * max(0, 4 - len(numbers)), int(build))


def assert_not_building(base, roots):
    processes = subprocess.check_output(['ps', '-axo', 'comm=,args='], text=True)
    for line in processes.splitlines():
        parts = line.split(None, 1)
        if len(parts) != 2 or Path(parts[0]).name not in {'xcodebuild', 'swiftc', 'swift-frontend'}:
            continue
        assert not any(str(path) in parts[1] for path in [base, *roots]), 'VieZip is still building'


def inventory(base=BASE, home=None, info=None):
    home = home or Path.home()
    info = info or info_for(APP)
    current = release_key(info['CFBundleShortVersionString'], info['CFBundleVersion'])
    keep = set(release_names(info))
    candidates = []
    skipped = []

    def add(path, kind, app_count=0):
        assert not path.is_symlink(), f'Refusing a symlink artifact: {path}'
        candidates.append({'source': str(path), 'kind': kind, 'appBundles': app_count})

    def check_bundle(path):
        candidate = info_for(path, allow_legacy=True)
        assert release_key(candidate['CFBundleShortVersionString'], candidate['CFBundleVersion']) <= current, f'Found a newer candidate; do not discard it: {path}'

    if LEGACY_APP.exists():
        check_bundle(LEGACY_APP)
        add(LEGACY_APP, 'previous-app-name-zipbrowser', 1)

    build = base / 'build'
    if build.exists():
        package_pattern = re.compile(r'^(?:VieZip|ZipBrowser)-(\d+(?:\.\d+)*)(?:-build(\d+))?-(macOS\.zip|source\.zip|SHA256SUMS\.txt)$')
        legacy = {'ZipBrowser-DuyetNoiDung-source.zip', 'ZipBrowser-NghiepVu-source.zip'}
        for path in sorted(build.iterdir()):
            if path.name in keep:
                continue
            if path.name.startswith(NAMES) and path.suffix == '.app':
                check_bundle(path)
                add(path, 'duplicate-or-previous-app', 1)
            elif path.is_file():
                match = package_pattern.fullmatch(path.name)
                if match:
                    assert release_key(match[1], match[2] or '0') <= current, f'Found a newer package: {path}'
                    add(path, 'previous-package')
                elif path.name in legacy:
                    add(path, 'legacy-source-package')
        snapshot = build / 'refined-before'
        if snapshot.is_dir() and any((snapshot / f'{name}.xcodeproj/project.pbxproj').is_file() for name in NAMES):
            add(snapshot, 'generated-old-source-snapshot')

    for name in NAMES:
        backups = home / f'Library/Application Support/{name}/Backups'
        if not backups.exists():
            continue
        for path in sorted(p for n in NAMES for p in backups.glob(f'*{n}*.app')):
            check_bundle(path)
            add(path, 'previous-installed-backup', 1)

    developer = home / 'Library/Developer'
    roots = [developer / name for name in ['ZipBrowserBuilds', 'ZipBrowserCaseworkBuilds', 'ZipBrowserRefinedBuilds']]
    roots.append(build / 'DerivedData')
    for root in roots:
        if not root.exists():
            continue
        metadata = root / 'info.plist'
        if root.is_symlink() or not metadata.is_file():
            skipped.append(str(root))
            continue
        workspace = Path(plistlib.loads(metadata.read_bytes()).get('WorkspacePath', ''))
        projects = [base / 'VieZip.xcodeproj', base / 'ZipBrowser.xcodeproj', base.parent / 'ZipBrowser/ZipBrowser.xcodeproj']
        if workspace.resolve() not in {path.resolve() for project in projects for path in (project, project / 'project.xcworkspace')}:
            skipped.append(str(root))
            continue
        bundles = [path for name in NAMES for path in root.glob(f'Build/Products/*/{name}.app')]
        for bundle in bundles:
            check_bundle(bundle)
        add(root, 'dedicated-derived-data', len(bundles))

    # Xcode's default DerivedData (opening the project in Xcode creates VieZip-<hash>/ZipBrowser-<hash>).
    # Taken only when it belongs to this project or holds no files at all (an empty log skeleton).
    xcode = developer / 'Xcode/DerivedData'
    projects = [base / 'VieZip.xcodeproj', base / 'ZipBrowser.xcodeproj', base.parent / 'ZipBrowser/ZipBrowser.xcodeproj']
    accepted = {path.resolve() for project in projects for path in (project, project / 'project.xcworkspace')}
    for root in sorted(p for name in NAMES for p in xcode.glob(f'{name}-*') if p.is_dir()):
        if root.is_symlink():
            skipped.append(str(root))
            continue
        metadata = root / 'info.plist'
        if metadata.is_file():
            workspace = Path(plistlib.loads(metadata.read_bytes()).get('WorkspacePath', ''))
            owned = workspace.resolve() in accepted
        else:
            owned = not any(path.is_file() for path in root.rglob('*'))
        if not owned:
            skipped.append(str(root))
            continue
        bundles = [path for name in NAMES for path in root.glob(f'Build/Products/*/{name}.app')]
        for bundle in bundles:
            check_bundle(bundle)
        add(root, 'xcode-derived-data', len(bundles))
    return {'officialApp': str(APP), 'version': info['CFBundleShortVersionString'], 'build': info['CFBundleVersion'],
            'keptPackages': sorted(keep), 'candidates': candidates, 'skippedUnknownRoots': skipped}


def verify_current_packages(base=BASE, app=APP):
    info = info_for(app)
    names = release_names(info)
    output = base / 'build'
    checksum_lines = (output / names[2]).read_text().splitlines()
    expected = dict(line.split('  ', 1)[::-1] for line in checksum_lines)
    assert set(expected) == set(names[:2]), 'Unexpected checksum entries'
    for name in names[:2]:
        assert sha256(output / name) == expected[name], f'Checksum failure: {name}'
        with zipfile.ZipFile(output / name) as archive:
            assert archive.testzip() is None, f'ZIP CRC failure: {name}'
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, capture_output=True)
    with tempfile.TemporaryDirectory(prefix='VieZip-retention-check-') as temporary:
        subprocess.run(['ditto', '-x', '-k', str(output / names[0]), temporary], check=True)
        restored = Path(temporary) / 'VieZip.app'
        assert bundle_files(restored) == bundle_files(app), 'Current app ZIP differs from official app'
        subprocess.run(['codesign', '--verify', '--deep', '--strict', str(restored)], check=True, capture_output=True)
    return info


def move_to_trash(plan, home=None):
    home = home or Path.home()
    stamp = datetime.datetime.now().astimezone().strftime('%Y%m%d-%H%M%S')
    target = home / '.Trash' / f'VieZip-old-releases-{stamp}-{uuid.uuid4().hex[:6]}'
    if not plan['candidates']:
        return {**plan, 'status': 'PASS', 'movedCount': 0, 'movedAppBundles': 0, 'trashFolder': None, 'moved': []}
    target.mkdir(mode=0o700, parents=True)
    result = {**plan, 'status': 'IN_PROGRESS', 'movedCount': 0, 'movedAppBundles': 0, 'trashFolder': str(target), 'moved': []}
    for index, candidate in enumerate(plan['candidates']):
        source = Path(candidate['source'])
        destination = target / f'{index + 1:03d}-{source.name}'
        assert source.exists() and not source.is_symlink()
        shutil.move(str(source), str(destination))
        result['moved'].append({**candidate, 'destination': str(destination)})
        result['movedCount'] += 1
        result['movedAppBundles'] += candidate['appBundles']
        (target / 'restore-map.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    result['status'] = 'PASS'
    (target / 'restore-map.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    return result


def cleanup(base=BASE, home=None):
    info = verify_current_packages(base)
    plan = inventory(base, home, info)
    roots = [Path(x['source']) for x in plan['candidates'] if x['kind'] in {'dedicated-derived-data', 'xcode-derived-data'}]
    assert_not_building(base, roots)
    tracked = subprocess.check_output(['git', 'ls-files', '-z', '--', 'build'], cwd=base).split(b'\0')
    assert not any(tracked), 'Refusing cleanup while build/ contains tracked files'
    return move_to_trash(plan, home)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='Verify current packages, then move obsolete artifacts to Trash')
    parser.add_argument('--report', type=Path, help='Save the cleanup record outside build/')
    args = parser.parse_args()
    result = cleanup() if args.apply else inventory()
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
