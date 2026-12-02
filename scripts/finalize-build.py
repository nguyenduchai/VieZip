#!/usr/bin/env python3
"""Chốt build VieZip: cài bản mới vào /Applications, dọn bản cũ, đẩy mã lên GitHub, phát hành DMG.

    python3 scripts/finalize-build.py             # chốt build đầy đủ
    python3 scripts/finalize-build.py --dry-run   # chỉ build, ký và kiểm tra trong TMPDIR; không cài, không đẩy

Mỗi bước dừng lại nếu không đạt; bản đang dùng chỉ bị thay sau khi bản mới qua kiểm tra.
 1. Cổng: cây Git sạch và đã đẩy; có docs/verification/*/release-validation.json PASS cho đúng
    phiên bản/build trong dự án, mã nguồn khớp final-source-sha256.json.
 2. Build Release vào build/DerivedData, chép ra TMPDIR (thư mục dự án đồng bộ iCloud gắn lại
    FinderInfo làm hỏng chữ ký), ký ad-hoc extension rồi app, kiểm tra chữ ký và phiên bản.
 3. Thay /Applications/VieZip.app; bản cũ vào Thùng rác kèm restore-map.json.
    Bước 2–3 được bỏ qua nếu bản cài đã đúng phiên bản/build (chạy lại sau khi bước sau lỗi).
 4. scripts/package-handoff.py: gói bàn giao mới, dọn mọi bản cũ và DerivedData.
 5. scripts/push-github.py: commit bản ghi bàn giao, đẩy nhánh làm việc và main.
 6. scripts/release-dmg.py --publish: DMG mới nhất lên GitHub Releases, DMG cũ vào Thùng rác.
"""
import argparse
import datetime
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

BASE = Path(__file__).resolve().parents[1]
SCRIPTS = BASE / 'scripts'
INSTALL_DIR = Path('/Applications')
APP_NAME = 'VieZip.app'
APPEX = 'Contents/PlugIns/QuickExtractFinderSync.appex'
DERIVED = BASE / 'build' / 'DerivedData'
PRODUCT = DERIVED / 'Build/Products/Release' / APP_NAME
GET_TASK_ALLOW = 'com.apple.security.get-task-allow'


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


dmg = load('release_dmg', 'release-dmg.py')
pusher = load('push_github', 'push-github.py')


def run(*args, capture=True, **kwargs):
    result = subprocess.run(args, text=True, capture_output=capture, **kwargs)
    if result.returncode:
        detail = (result.stderr or result.stdout or '').strip() if capture else ''
        raise AssertionError(f'{Path(args[0]).name} lỗi ({result.returncode}): {detail[-2000:]}')
    return result.stdout.strip() if capture else ''


def step(text):
    print(f'\n== {text}', flush=True)


def project_version():
    project = (BASE / 'VieZip.xcodeproj/project.pbxproj').read_text()
    versions = set(re.findall(r'MARKETING_VERSION = ([\d.]+);', project))
    builds = set(re.findall(r'CURRENT_PROJECT_VERSION = (\d+);', project))
    assert len(versions) == 1 and len(builds) == 1, f'Phiên bản trong dự án không thống nhất: {versions} {builds}'
    return versions.pop(), builds.pop()


def bundle_version(app):
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    assert info.get('CFBundleIdentifier') == dmg.BUNDLE_ID, f'Không phải VieZip: {app}'
    return info['CFBundleShortVersionString'], info['CFBundleVersion']


def check_git_ready():
    pending = pusher.pending_files()
    assert not pending, f'Còn {len(pending)} thay đổi chưa commit ({pending[:3]}); chạy push-github.py trước'
    pusher.sync([])


def entitlements(bundle):
    """Entitlements đã ký của bundle, hoặc None nếu không đọc được."""
    result = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(bundle)], capture_output=True)
    return plistlib.loads(result.stdout) if result.returncode == 0 and result.stdout.strip() else None


def wanted_entitlements():
    """Lấy từ dự án (FinderSync.entitlements) và thêm get-task-allow như các bản đã cài trước đây."""
    extension = plistlib.loads((BASE / 'FinderSync/FinderSync.entitlements').read_bytes())
    wanted = {'app': {GET_TASK_ALLOW: True}, 'appex': {**extension, GET_TASK_ALLOW: True}}
    installed = INSTALL_DIR / APP_NAME
    if installed.is_dir():
        current = {'app': entitlements(installed), 'appex': entitlements(installed / APPEX)}
        for part, value in wanted.items():
            if current[part] is not None and current[part] != value:
                print(f'CẢNH BÁO entitlements {part} khác bản đang cài:\n  cài: {current[part]}\n  mới: {value}')
    return wanted


def build(log):
    shutil.rmtree(DERIVED, ignore_errors=True)
    with log.open('w') as stream:
        result = subprocess.run(['xcodebuild', '-project', 'VieZip.xcodeproj', '-scheme', 'VieZip',
                                 '-configuration', 'Release', '-derivedDataPath', str(DERIVED),
                                 'CODE_SIGNING_ALLOWED=NO', 'build'],
                                cwd=BASE, stdout=stream, stderr=subprocess.STDOUT)
    assert result.returncode == 0, f'xcodebuild lỗi; xem {log}'
    assert PRODUCT.is_dir(), f'Không thấy sản phẩm build: {PRODUCT}'


def sign(product, workdir, version, build_number):
    staged = workdir / APP_NAME
    run('ditto', '--noextattr', '--noqtn', str(product), str(staged))
    run('xattr', '-cr', str(staged))
    for bundle in (staged, staged / APPEX):
        run('SetFile', '-a', 'b', str(bundle))  # Bỏ cờ bundle của Finder do iCloud gắn vào.
    wanted = wanted_entitlements()
    for part, bundle in (('appex', staged / APPEX), ('app', staged)):
        plist = workdir / f'{part}.entitlements'
        plist.write_bytes(plistlib.dumps(wanted[part]))
        run('codesign', '--force', '--sign', '-', '--timestamp=none', '--entitlements', str(plist), str(bundle))
    dmg.verify_signature(staged)
    for part, bundle in (('appex', staged / APPEX), ('app', staged)):
        assert entitlements(bundle) == wanted[part], f'Entitlements sau khi ký không đúng: {part}'
    assert bundle_version(staged) == (version, build_number), 'Phiên bản của bản build khác dự án'
    architectures = run('lipo', '-archs', str(staged / 'Contents/MacOS/VieZip')).split()
    assert 'arm64' in architectures, f'Thiếu arm64: {architectures}'
    return staged


def is_running():
    return subprocess.run(['pgrep', '-x', 'VieZip'], capture_output=True).returncode == 0


def trash(folder):
    """Chuyển cả thư mục vào Thùng rác (trong sandbox, `trash` chỉ nhận thư mục)."""
    tool = shutil.which('trash')
    if tool:
        run(tool, str(folder))
    else:
        shutil.move(str(folder), Path.home() / '.Trash' / folder.name)


ICLOUD_DUPLICATE = re.compile(r'^VieZip-[\d.]+-build\d+(-macOS|-source|-SHA256SUMS|-notes|)( \d+)(\.zip|\.txt|\.md|\.dmg|\.dmg\.sha256)$')


def retire_icloud_duplicates():
    """iCloud giữ bản cũ thành “… 2.zip” khi gói bàn giao bị ghi đè; đó là bản cũ, chuyển vào Thùng rác."""
    duplicates = [path for folder in (BASE / 'build', BASE / 'build/release') if folder.is_dir()
                  for path in sorted(folder.iterdir()) if path.is_file() and ICLOUD_DUPLICATE.match(path.name)]
    if not duplicates:
        return []
    holder = Path(tempfile.gettempdir()) / f'VieZip-icloud-duplicates-{datetime.datetime.now():%Y%m%d-%H%M%S}'
    holder.mkdir()
    restore = []
    for path in duplicates:
        shutil.move(str(path), holder / path.name)
        restore.append({'source': path.name, 'restoreTo': str(path)})
    (holder / 'restore-map.json').write_text(json.dumps(restore, ensure_ascii=False, indent=2) + '\n')
    trash(holder)
    return [path.name for path in duplicates]


def install(staged, version, build_number):
    target = INSTALL_DIR / APP_NAME
    expected = dmg.bundle_files(staged)
    holder = None
    if target.exists():
        assert not target.is_symlink(), f'Từ chối thay symlink: {target}'
        assert not is_running(), 'VieZip đang mở; hãy thoát ứng dụng rồi chạy lại (không đóng cưỡng bức)'
        _, old_build = bundle_version(target)
        stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
        holder = Path(tempfile.gettempdir()) / f'VieZip-build{old_build}-replaced-{stamp}'
        holder.mkdir()
        shutil.move(str(target), holder / APP_NAME)
        (holder / 'restore-map.json').write_text(json.dumps(
            {'source': f'{holder.name}/{APP_NAME}', 'restoreTo': str(target), 'build': old_build,
             'replacedBy': f'{version} build {build_number}', 'at': stamp}, ensure_ascii=False, indent=2) + '\n')
    try:
        run('ditto', '--noextattr', '--noqtn', str(staged), str(target))
        assert dmg.bundle_files(target) == expected, 'Bản cài khác bản đã ký'
        dmg.verify_signature(target)
        assert bundle_version(target) == (version, build_number)
    except BaseException:
        shutil.rmtree(target, ignore_errors=True)
        if holder:
            shutil.move(str(holder / APP_NAME), target)
            shutil.rmtree(holder, ignore_errors=True)
        raise
    if holder:
        trash(holder)
    return holder.name if holder else None


def write_installation(evidence, version, build_number, replaced):
    record = {
        'status': 'PASS', 'version': version, 'build': build_number, 'installed': str(INSTALL_DIR / APP_NAME),
        'installedEqualsSignedBuildBytesModesLinks': True, 'deepStrictSignature': 'PASS',
        'signing': 'local ad-hoc; not notarized', 'architecture': 'arm64',
        'previousBuild': f'moved to Trash with restore-map.json (~/.Trash/{replaced})' if replaced else None,
        'tool': 'scripts/finalize-build.py', 'at': datetime.datetime.now().isoformat(timespec='seconds'),
    }
    (evidence / 'installation-results.json').write_text(json.dumps(record, ensure_ascii=False, indent=2) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--dry-run', action='store_true', help='Build, ký và kiểm tra trong TMPDIR; không cài, không đẩy')
    parser.add_argument('-m', '--message', action='append', default=[],
                        help='Đoạn thêm vào cuối commit bản ghi bàn giao (lặp lại được)')
    args = parser.parse_args()

    version, build_number = project_version()
    step(f'1. Cổng kiểm tra VieZip {version} build {build_number}')
    evidence = dmg.verified_evidence(version, build_number)
    print(f'PASS bằng chứng kiểm tra: {evidence.relative_to(BASE)}')
    if not args.dry_run:
        check_git_ready()

    installed = INSTALL_DIR / APP_NAME
    current = bundle_version(installed) if installed.is_dir() else None
    if current == (version, build_number) and not args.dry_run:
        print(f'Bản cài đã là {version} build {build_number}; bỏ qua build và cài đặt')
    else:
        step('2. Build Release và ký ad-hoc')
        with tempfile.TemporaryDirectory(prefix='viezip-finalize-') as temporary:
            workdir = Path(temporary)
            log = Path(tempfile.gettempdir()) / f'viezip-finalize-build{build_number}.log'
            try:
                build(log)
                staged = sign(PRODUCT, workdir, version, build_number)
            finally:
                shutil.rmtree(DERIVED, ignore_errors=True)
            log.unlink(missing_ok=True)  # Chỉ giữ nhật ký khi build lỗi.
            print('PASS build, chữ ký, entitlements, arm64')
            if args.dry_run:
                print('Chạy thử: không cài, không đóng gói, không đẩy. Đã xóa build/DerivedData và bản ký tạm.')
                return
            step('3. Cài vào /Applications')
            replaced = install(staged, version, build_number)
        write_installation(evidence, version, build_number, replaced)
        print(f'PASS {installed} = build {build_number}' + (f'; bản cũ vào Thùng rác: {replaced}' if replaced else ''))

    step('4. Gói bàn giao và dọn bản cũ')
    run(sys.executable, str(SCRIPTS / 'package-handoff.py'), capture=False, cwd=BASE)
    retired = retire_icloud_duplicates()
    if retired:
        print(f'Đã chuyển bản trùng do iCloud tạo vào Thùng rác: {", ".join(retired)}')

    step('5. Đẩy lên GitHub')
    pusher.sync([f'Finalize VieZip {version} (build {build_number})',
                 'Install record, handoff packages and cleanup receipt from scripts/finalize-build.py.',
                 *args.message])

    step('6. Phát hành DMG')
    run(sys.executable, str(SCRIPTS / 'release-dmg.py'), '--publish', capture=False, cwd=BASE)
    retire_icloud_duplicates()
    print(f'\nPASS chốt build VieZip {version} (build {build_number})')


if __name__ == '__main__':
    try:
        main()
    except (AssertionError, subprocess.CalledProcessError) as error:
        sys.exit(f'FAIL {error}')
