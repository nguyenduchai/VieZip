#!/usr/bin/env python3
"""Controlled ZIPs for open-time measurements; no user documents."""
import json
from pathlib import Path
import unicodedata
import zipfile

base = Path(__file__).resolve().parents[1] / 'build/open-fixtures'
base.mkdir(parents=True, exist_ok=True)
fixtures = [('small.zip', 100, 10, False), ('many-files.zip', 20000, 200, False),
            ('many-folders.zip', 4000, 4000, False), ('long-comment.zip', 100, 10, True)]
expected = []
for name, count, folders, comment in fixtures:
    target = base / name
    with zipfile.ZipFile(target, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
        for n in range(count):
            path = unicodedata.normalize('NFD', f'Hồ sơ {n % folders:05d}/Tài liệu {n:05d}.txt')
            archive.writestr(path, f'Open fixture {n}\n'.encode(), compress_type=zipfile.ZIP_DEFLATED)
        if comment:
            archive.comment = b'C' * 65000
    expected.append({'file': name, 'count': count, 'folders': folders})
(base / 'expected.json').write_text(json.dumps(expected, indent=2) + '\n')
print('Created', len(expected), 'open-time fixtures')
