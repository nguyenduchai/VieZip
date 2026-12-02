#!/usr/bin/env python3
"""Commit mọi thay đổi và đẩy lên GitHub; giữ `main` bằng nhánh làm việc.

    python3 scripts/push-github.py -m "Tiêu đề" [-m "Đoạn thân" ...]   # commit (nếu có thay đổi) rồi đẩy
    python3 scripts/push-github.py                                      # chỉ đẩy các commit chưa đẩy

Quy ước (AGENTS.md, 02/12/2026): mỗi thay đổi hoàn chỉnh được commit và đẩy ngay lên origin.
Script đẩy nhánh hiện tại và đưa `main` tới cùng commit (chỉ fast-forward). Nếu origin có commit
mà máy chưa có, script dừng lại thay vì ghi đè. Không bao giờ force-push.
Từ chối commit tệp trông giống bí mật (.env, khóa, chứng chỉ) hoặc tệp lớn hơn 50 MB.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys

BASE = Path(__file__).resolve().parents[1]
MAIN = 'main'
REMOTE = 'origin'
MAX_BYTES = 50 * 1024 * 1024
SECRET = re.compile(
    r'(^|/)(\.env(\..+)?|.*\.(pem|p12|pfx|key|cer|mobileprovision|keychain)|id_(rsa|ecdsa|ed25519)[^/]*'
    r'|credentials[^/]*\.json|[^/]*secret[^/]*|\.claude/settings\.local\.json)$', re.IGNORECASE)


def git(*args, check=True):
    result = subprocess.run(['git', *args], cwd=BASE, text=True, capture_output=True)
    if check and result.returncode:
        raise AssertionError(f'git {" ".join(args)}: {result.stderr.strip() or result.stdout.strip()}')
    return result.stdout.strip() if check else result


def names(*args):
    return [name for name in git(*args, '-z').split('\0') if name]


def pending_files():
    changed = names('diff', 'HEAD', '--name-only') + names('ls-files', '--others', '--exclude-standard')
    return sorted(set(changed))


def check_files(files):
    secrets = [name for name in files if SECRET.search(name)]
    assert not secrets, f'Từ chối commit tệp có thể chứa bí mật: {secrets}'
    large = [name for name in files if (BASE / name).is_file() and (BASE / name).stat().st_size > MAX_BYTES]
    assert not large, f'Tệp lớn hơn 50 MB, không đưa vào Git: {large}'


def remote_ref(branch):
    return git('rev-parse', '--verify', '--quiet', f'refs/remotes/{REMOTE}/{branch}', check=False).stdout.strip()


def is_ancestor(older, newer):
    return git('merge-base', '--is-ancestor', older, newer, check=False).returncode == 0


def sync(messages):
    branch = git('symbolic-ref', '--quiet', '--short', 'HEAD', check=False).stdout.strip()
    assert branch, 'Đang ở detached HEAD; chuyển về nhánh làm việc trước'
    files = pending_files()
    if files:
        assert messages, f'Có {len(files)} thay đổi chưa commit; truyền -m "nội dung commit"'
        check_files(files)
        git('add', '--all')
        git('commit', '--quiet', *[part for message in messages for part in ('-m', message)])
    elif messages:
        print('Không có thay đổi mới để commit')

    git('fetch', '--quiet', REMOTE)
    head = git('rev-parse', 'HEAD')
    for name in {branch, MAIN}:
        remote = remote_ref(name)
        assert not remote or is_ancestor(remote, head), (
            f'{REMOTE}/{name} có commit máy này chưa có; kéo về và hợp nhất trước khi đẩy')
    if branch != MAIN:
        local_main = git('rev-parse', '--verify', '--quiet', f'refs/heads/{MAIN}', check=False).stdout.strip()
        assert not local_main or is_ancestor(local_main, head), f'{MAIN} trên máy đã tách khỏi {branch}'
        git('update-ref', f'refs/heads/{MAIN}', head, *([local_main] if local_main else []))

    refspecs = sorted({f'HEAD:refs/heads/{branch}', f'HEAD:refs/heads/{MAIN}'})
    if all(remote_ref(name) == head for name in {branch, MAIN}):
        print(f'Đã đồng bộ: {REMOTE}/{branch} và {REMOTE}/{MAIN} ở {head[:7]}')
        return head
    git('push', '--atomic', '--quiet', REMOTE, *refspecs)
    git('fetch', '--quiet', REMOTE)
    assert all(remote_ref(name) == head for name in {branch, MAIN}), 'Đẩy xong nhưng origin chưa trỏ đúng commit'
    if not git('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}', check=False).stdout.strip():
        git('branch', '--quiet', f'--set-upstream-to={REMOTE}/{branch}')
    subject = git('log', '-1', '--format=%s')
    print(f'PASS đã đẩy {head[:7]} “{subject}” lên {REMOTE}/{branch}' + (f' và {REMOTE}/{MAIN}' if branch != MAIN else ''))
    return head


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('-m', '--message', action='append', default=[],
                        help='Nội dung commit; lặp lại để thêm đoạn (như git commit -m)')
    sync(parser.parse_args().message)


if __name__ == '__main__':
    try:
        main()
    except AssertionError as error:
        sys.exit(f'FAIL {error}')
