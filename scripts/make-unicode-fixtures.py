#!/usr/bin/env python3
"""ZIP filename fixtures with deliberately controlled bytes, flags and extra fields."""
import binascii
import json
from pathlib import Path
import struct
import unicodedata
import zlib

root = Path(__file__).resolve().parents[1] / 'build/unicode-fixtures'
root.mkdir(parents=True, exist_ok=True)
manifest = {}

def unicode_extra(raw, name, *, version=1, wrong_crc=False):
    crc = binascii.crc32(raw) ^ (1 if wrong_crc else 0)
    payload = struct.pack('<BI', version, crc) + name
    return struct.pack('<HH', 0x7075, len(payload)) + payload

def write_zip(filename, items):
    local = bytearray()
    central = bytearray()
    expected = []
    for item in items:
        raw, decoded = item['raw'], item['decoded']
        data = item.get('data', b'Unicode fixture payload') if not decoded.endswith('/') else b''
        flags = item.get('flags', 0)
        local_extra, central_extra = item.get('local', b''), item.get('central', b'')
        method = item.get('method', 0)
        if method == 8:
            stream = zlib.compressobj(wbits=-15)
            packed = stream.compress(data) + stream.flush()
        else:
            packed = data
        crc = binascii.crc32(data)
        offset = len(local)
        local += struct.pack('<4sHHHHHIIIHH', b'PK\x03\x04', 20, flags, method, 0, 0x5d4b,
                             crc, len(packed), len(data), len(raw), len(local_extra))
        local += raw + local_extra + packed
        mode = (0o40755 if decoded.endswith('/') else 0o100644) << 16
        central += struct.pack('<4sHHHHHHIIIHHHHHII', b'PK\x01\x02', (3 << 8) | 20, 20,
                               flags, method, 0, 0x5d4b, crc, len(packed), len(data), len(raw),
                               len(central_extra), 0, 0, 0, mode, offset)
        central += raw + central_extra
        expected.append({'path': decoded.rstrip('/'), 'directory': decoded.endswith('/'), 'dataHex': data.hex()})
    archive = local + central + struct.pack('<4sHHHHIIH', b'PK\x05\x06', 0, 0, len(items), len(items), len(central), len(local), 0)
    (root / filename).write_bytes(archive)
    manifest[filename] = expected

folder = 'Tài liệu tiếng Việt/'
path = folder + 'Báo cáo kiểm tra – Nguyễn Đức Hải 😀.txt'
for form in ['NFC', 'NFD']:
    paths = [unicodedata.normalize(form, folder), unicodedata.normalize(form, path)]
    for flagged in [False, True]:
        write_zip(f'utf8-{form}-{"flagged" if flagged else "unflagged"}.zip',
                  [{'raw': p.encode(), 'decoded': p, 'flags': 0x800 if flagged else 0, 'method': 8} for p in paths])

raw = b'legacy-name.txt'
name = 'Tên thay thế có dấu.txt'
for place in ['central', 'local', 'both']:
    extra = unicode_extra(raw, name.encode())
    write_zip(f'unicode-extra-{place}.zip', [{'raw': raw, 'decoded': name,
                                           'central': extra if place != 'local' else b'',
                                           'local': extra if place != 'central' else b''}])
for label, extra in [
    ('wrong-crc', unicode_extra(raw, name.encode(), wrong_crc=True)),
    ('wrong-version', unicode_extra(raw, name.encode(), version=2)),
    ('invalid-utf8', unicode_extra(raw, b'\xff\xfe')),
    ('empty-name', unicode_extra(raw, b'')),
    ('short', struct.pack('<HH', 0x7075, 1) + b'\x01'),
    ('zero-length', struct.pack('<HH', 0x7075, 0)),
    ('truncated', struct.pack('<HH', 0x7075, 20) + b'\x01')]:
    write_zip(f'extra-{label}.zip', [{'raw': raw, 'decoded': raw.decode(), 'central': extra, 'local': extra}])

legacy = 'Café/Crème brûlée.txt'
write_zip('cp437.zip', [{'raw': legacy.encode('cp437'), 'decoded': legacy}])
mixed = [
    {'raw': path.encode(), 'decoded': path, 'flags': 0x800},
    {'raw': unicodedata.normalize('NFD', 'Hồ sơ khác/Ghi chú.txt').encode(),
     'decoded': unicodedata.normalize('NFD', 'Hồ sơ khác/Ghi chú.txt')},
    {'raw': legacy.encode('cp437'), 'decoded': legacy}]
write_zip('mixed-encodings.zip', mixed)
# Metadata-only flag fixture: payload is deliberately not ciphertext. It tests
# the central-directory encryption name scan, not password/decryption support.
write_zip('encrypted-filename-metadata.zip', [
    {'raw': legacy.encode('cp437'), 'decoded': legacy, 'flags': 1},
    {'raw': unicodedata.normalize('NFD', 'Tên mã hóa.txt').encode(),
     'decoded': unicodedata.normalize('NFD', 'Tên mã hóa.txt'), 'flags': 1},
    {'raw': raw, 'decoded': name, 'flags': 1, 'central': unicode_extra(raw, name.encode())}])
write_zip('central-invalid-local-valid.zip', [{'raw': raw, 'decoded': name,
    'central': unicode_extra(raw, name.encode(), wrong_crc=True), 'local': unicode_extra(raw, name.encode())}])
write_zip('malformed-before-valid.zip', [{'raw': raw, 'decoded': name,
    'central': struct.pack('<HH', 0x7075, 1) + b'\x01' + unicode_extra(raw, name.encode())}])
write_zip('unsafe-unicode-extra.zip', [{'raw': raw, 'decoded': '../escaped.txt',
                                       'central': unicode_extra(raw, b'../escaped.txt')}])
write_zip('invalid-flagged.zip', [{'raw': b'bad-\xff.txt', 'decoded': 'placeholder.txt', 'flags': 0x800}])

# Exact reproduction of macOS-style decomposed Vietnamese names with EFS unset.
paths = ['Hồ sơ thử Unicode/', 'Hồ sơ thử Unicode/Báo cáo tổng hợp/',
         'Hồ sơ thử Unicode/Báo cáo tổng hợp/Quyết định kiểm tra.txt',
         'Hồ sơ thử Unicode/Tài liệu thu thập/', 'Hồ sơ thử Unicode/Tài liệu thu thập/Ghi chú.txt']
write_zip('macos-vietnamese.zip', [{'raw': unicodedata.normalize('NFD', p).encode(),
                                   'decoded': unicodedata.normalize('NFD', p)} for p in paths])
(root / 'expected.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
print('Prepared', len(manifest), 'controlled ZIP encoding fixtures')
