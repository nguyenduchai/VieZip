#!/usr/bin/env python3
"""Đóng gói bản VieZip chính thức thành DMG và (tùy chọn) phát hành lên GitHub Releases.

    python3 scripts/release-dmg.py             # tạo và kiểm tra DMG trong build/release/
    python3 scripts/release-dmg.py --publish   # thêm: gắn tag, đẩy tag, tạo/cập nhật GitHub Release

DMG lấy đúng /Applications/VieZip.app (bản đã qua kiểm tra và đóng gói bàn giao), không build lại.
App ký ad-hoc, chưa notarize: người tải về phải cho phép mở lần đầu (hướng dẫn nằm trong ghi chú phát hành).
Chỉ giữ DMG của phiên bản mới nhất; DMG cũ được chuyển vào Thùng rác.
"""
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
import sys
import tempfile

BASE = Path(__file__).resolve().parents[1]
APP = Path('/Applications/VieZip.app')
BUNDLE_ID = 'com.example.VieZip'
OUTPUT = BASE / 'build' / 'release'
REPO_URL = 'https://github.com/nguyenduchai/VieZip'

FIRST_OPEN_VI = """\
1. Kéo VieZip vào thư mục Applications.
2. Mở VieZip. macOS báo “Không thể xác minh nhà phát triển” → bấm Xong.
3. Mở Cài đặt hệ thống → Quyền riêng tư & Bảo mật, cuộn xuống, bấm “Vẫn mở” cạnh dòng VieZip, xác nhận bằng mật khẩu.
   Hoặc chạy trong Terminal:  xattr -dr com.apple.quarantine /Applications/VieZip.app
4. Từ lần sau mở bình thường.
Menu Finder: bật VieZip tại Cài đặt hệ thống → Chung → Mục đăng nhập & Tiện ích mở rộng → Finder.
"""

FIRST_OPEN_EN = """\
1. Drag VieZip into the Applications folder.
2. Open VieZip. macOS says it cannot verify the developer → click Done.
3. Open System Settings → Privacy & Security, scroll down, click “Open Anyway” next to VieZip and confirm.
   Or run in Terminal:  xattr -dr com.apple.quarantine /Applications/VieZip.app
4. From then on it opens normally.
Finder menu: enable VieZip in System Settings → General → Login Items & Extensions → Finder.
"""


def run(*args, capture=False, check=True, cwd=None):
    result = subprocess.run(args, check=check, text=True, cwd=cwd,
                            stdout=subprocess.PIPE if capture else None,
                            stderr=subprocess.PIPE if capture else None)
    return result.stdout.strip() if capture else result


def sha256(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def bundle_files(bundle):
    result = {}
    for path in sorted(bundle.rglob('*')):
        name = str(path.relative_to(bundle))
        if path.is_symlink():
            result[name] = {'link': os.readlink(path)}
        elif path.is_file():
            result[name] = {'sha256': sha256(path), 'mode': stat.S_IMODE(path.stat().st_mode)}
    return result


def app_info():
    assert APP.is_dir() and not APP.is_symlink(), f'Không thấy bản chính thức: {APP}'
    info = plistlib.loads((APP / 'Contents/Info.plist').read_bytes())
    assert info.get('CFBundleIdentifier') == BUNDLE_ID, 'Bundle ID không phải VieZip'
    version, build = info['CFBundleShortVersionString'], info['CFBundleVersion']
    project = (BASE / 'VieZip.xcodeproj/project.pbxproj').read_text()
    assert set(re.findall(r'MARKETING_VERSION = ([\d.]+);', project)) == {version}, 'Phiên bản trong dự án khác bản cài'
    assert set(re.findall(r'CURRENT_PROJECT_VERSION = (\d+);', project)) == {build}, 'Số build trong dự án khác bản cài'
    return version, build


def verified_evidence(version, build):
    """Cổng kiểm tra giống package-handoff.py: bản cài phải có bằng chứng PASS và mã nguồn khớp."""
    for path in sorted((BASE / 'docs/verification').rglob('release-validation.json'), reverse=True):
        report = json.loads(path.read_text())
        if report.get('status') != 'PASS' or str(report.get('version')) != version or str(report.get('build')) != build:
            continue
        manifest, automated = path.parent / 'final-source-sha256.json', path.parent / 'automated-summary.json'
        if not manifest.is_file() or not automated.is_file():
            continue
        sources = json.loads(manifest.read_text())
        changed = [name for name, digest in sources.items() if not (BASE / name).is_file() or sha256(BASE / name) != digest]
        assert not changed, f'Mã nguồn khác bản đã kiểm tra: {changed[:5]}'
        assert json.loads(automated.read_text()).get('status') == 'PASS', 'Kiểm thử tự động chưa PASS'
        return path.parent
    raise AssertionError(f'Không có bằng chứng kiểm tra PASS cho {version} build {build}')


def verify_signature(app):
    run('codesign', '--verify', '--deep', '--strict', str(app), capture=True)


def make_dmg(version, build, workdir):
    name = f'VieZip-{version}-build{build}'
    staging = workdir / 'staging'
    staging.mkdir()
    # Thư mục dự án đồng bộ iCloud gắn lại FinderInfo vào bundle, làm hỏng chữ ký; dựng ở TMPDIR.
    run('ditto', '--noextattr', '--noqtn', str(APP), str(staging / 'VieZip.app'))
    run('xattr', '-cr', str(staging / 'VieZip.app'))
    verify_signature(staging / 'VieZip.app')
    (staging / 'Applications').symlink_to('/Applications')
    (staging / 'Mở lần đầu - First launch.txt').write_text(
        f'VieZip {version} (build {build})\n\nTiếng Việt\n{FIRST_OPEN_VI}\nEnglish\n{FIRST_OPEN_EN}')
    dmg = workdir / f'{name}.dmg'
    run('hdiutil', 'create', '-quiet', '-volname', f'VieZip {version}', '-srcfolder', str(staging),
        '-fs', 'HFS+', '-format', 'UDZO', '-imagekey', 'zlib-level=9', '-ov', str(dmg))
    return dmg


def check_dmg(dmg, workdir, expected):
    run('hdiutil', 'verify', '-quiet', str(dmg))
    mount = workdir / 'mount'
    mount.mkdir()
    run('hdiutil', 'attach', '-quiet', '-nobrowse', '-readonly', '-noverify', '-mountpoint', str(mount), str(dmg))
    try:
        mounted = mount / 'VieZip.app'
        assert bundle_files(mounted) == expected, 'App trong DMG khác bản chính thức'
        verify_signature(mounted)
        assert os.readlink(mount / 'Applications') == '/Applications', 'Thiếu lối tắt Applications'
    finally:
        run('hdiutil', 'detach', '-quiet', str(mount))


def retire_old(keep):
    old = [p for p in OUTPUT.iterdir() if p.name.startswith('VieZip-') and p.name not in keep]
    if not old:
        return []
    holder = OUTPUT / f'VieZip-old-dmg-{datetime.datetime.now():%Y%m%d-%H%M%S}'
    holder.mkdir()
    for path in old:
        shutil.move(str(path), holder / path.name)
    trash = shutil.which('trash')
    if trash:
        run(trash, str(holder), capture=True)
    else:
        shutil.move(str(holder), Path.home() / '.Trash' / holder.name)
    return [p.name for p in old]


def release_notes(version, build, dmg_name, digest, size):
    return f"""## VieZip {version} (build {build})

Trình duyệt tệp nén native cho macOS: xem, tìm, kiểm tra và giải nén an toàn, không bao giờ sửa tệp gốc.

**Yêu cầu:** macOS 26 trở lên, máy Mac Apple Silicon (M1 trở lên).

### Cài đặt

Tải **{dmg_name}** ({size / 1_048_576:.1f} MB), mở rồi kéo VieZip vào Applications.

> [!IMPORTANT]
> Ứng dụng được ký ad-hoc, chưa notarize với Apple, nên lần đầu mở macOS sẽ chặn. Cho phép một lần như sau:

{FIRST_OPEN_VI}
### English

Download **{dmg_name}**, open it and drag VieZip into Applications. The app is ad-hoc signed and not notarized, so macOS blocks the first launch:

{FIRST_OPEN_EN}
### Tùy chọn

- Mở RAR: `brew install unar`
- Tạo ZIP AES-256: `brew install sevenzip`

### SHA-256

```
{digest}  {dmg_name}
```
"""


def publish(version, build, files, notes):
    tag = f'v{version}-build{build}'
    assert shutil.which('gh'), 'Cần GitHub CLI (gh)'
    assert run('git', 'remote', 'get-url', 'origin', capture=True, check=False, cwd=BASE), 'Chưa có remote origin'
    dirty = run('git', 'status', '--porcelain', '--untracked-files=no', capture=True, cwd=BASE)
    assert not dirty, 'Còn thay đổi chưa commit; commit trước khi phát hành'
    head = run('git', 'rev-parse', 'HEAD', capture=True, cwd=BASE)
    run('git', 'fetch', '--quiet', 'origin', cwd=BASE)
    assert run('git', 'branch', '-r', '--contains', head, capture=True, cwd=BASE), 'HEAD chưa được đẩy lên origin'
    existing = run('git', 'rev-parse', '--verify', '--quiet', f'{tag}^{{commit}}', capture=True, check=False, cwd=BASE)
    if existing:
        assert existing == head, f'Tag {tag} đã trỏ tới commit khác'
    else:
        run('git', 'tag', '-a', tag, '-m', f'VieZip {version} (build {build})', cwd=BASE)
    run('git', 'push', '--quiet', 'origin', tag, cwd=BASE)
    has_release = subprocess.run(['gh', 'release', 'view', tag], cwd=BASE, capture_output=True).returncode == 0
    if has_release:
        run('gh', 'release', 'upload', tag, *map(str, files), '--clobber', cwd=BASE)
        run('gh', 'release', 'edit', tag, '--notes-file', str(notes), '--latest', cwd=BASE)
    else:
        run('gh', 'release', 'create', tag, *map(str, files), '--verify-tag', '--latest',
            '--title', f'VieZip {version} (build {build})', '--notes-file', str(notes), cwd=BASE)
    return run('gh', 'release', 'view', tag, '--json', 'url', '--jq', '.url', capture=True, cwd=BASE)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--publish', action='store_true', help='Gắn tag, đẩy tag và tạo/cập nhật GitHub Release')
    args = parser.parse_args()

    version, build = app_info()
    evidence = verified_evidence(version, build)
    verify_signature(APP)
    print(f'PASS bản cài {version} build {build}, mã nguồn khớp {evidence.relative_to(BASE)}')

    expected = bundle_files(APP)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='viezip-dmg-') as temporary:
        workdir = Path(temporary)
        built = make_dmg(version, build, workdir)
        check_dmg(built, workdir, expected)
        dmg = OUTPUT / built.name
        shutil.move(str(built), dmg)
    print(f'PASS DMG: app trùng từng byte với bản chính thức, chữ ký hợp lệ, có lối tắt Applications')

    digest = sha256(dmg)
    checksum = OUTPUT / f'{dmg.name}.sha256'
    checksum.write_text(f'{digest}  {dmg.name}\n')
    notes = OUTPUT / f'{dmg.stem}-notes.md'
    notes.write_text(release_notes(version, build, dmg.name, digest, dmg.stat().st_size))
    retired = retire_old({dmg.name, checksum.name, notes.name})
    print(f'{digest}  {dmg.relative_to(BASE)}')
    if retired:
        print(f'Đã chuyển vào Thùng rác: {", ".join(retired)}')

    if args.publish:
        url = publish(version, build, [dmg, checksum], notes)
        print(f'PASS GitHub Release: {url}')
    else:
        print(f'Chưa phát hành. Chạy lại với --publish để đưa lên {REPO_URL}/releases')


if __name__ == '__main__':
    try:
        main()
    except (AssertionError, subprocess.CalledProcessError) as error:
        sys.exit(f'FAIL {error}')
