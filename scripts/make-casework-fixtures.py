#!/usr/bin/env python3
"""Synthetic fixtures only; upstream RAR fixture provenance is recorded separately."""
import base64, binascii, hashlib, io, json, pathlib, struct, subprocess, tarfile, urllib.request, zipfile
root = pathlib.Path(__file__).resolve().parent.parent / 'build' / 'casework-fixtures'
root.mkdir(parents=True, exist_ok=True)
payload = root / 'payload'
payload.mkdir(exist_ok=True)
files = {'Hồ sơ/Ghi chú.txt': 'Nội dung hồ sơ có dấu tiếng Việt.\n'.encode(), 'Hồ sơ/Có, "dấu"\nxuống.txt': b'comma quote newline', 'literal[1]?*.txt': b'literal wildcard name', '.ẩn.txt': 'Giữ mục ẩn'.encode(), '__MACOSX/._metadata': b'raw metadata', 'Ảnh.png': base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aU1sAAAAASUVORK5CYII=')}
for name,data in files.items():
 p=payload/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data)
(payload/'Hồ sơ'/'Trống').mkdir(parents=True,exist_ok=True)
for method,label in [(zipfile.ZIP_STORED,'stored'),(zipfile.ZIP_DEFLATED,'deflate')]:
 with zipfile.ZipFile(root/f'{label}.zip','w',compression=method) as z:
  z.writestr('Hồ sơ/Trống/',b'')
  for name,data in files.items():z.writestr(name,data)
with zipfile.ZipFile(root/'empty.zip','w'): pass
with zipfile.ZipFile(root/'duplicate.zip','w') as z:
 z.writestr('same.txt',b'first');z.writestr('same.txt',b'second')
for label,path in [('traversal','../escaped.txt'),('absolute','/tmp/escaped.txt'),('nul','bad\x00name.txt')]:
 with zipfile.ZipFile(root/f'{label}.zip','w') as z:z.writestr(path,b'unsafe')
with zipfile.ZipFile(root/'symlink.zip','w') as z:
 item=zipfile.ZipInfo('link');item.create_system=3;item.external_attr=(0o120777<<16);z.writestr(item,b'../outside')
with zipfile.ZipFile(root/'zip64-entry.zip','w') as z:
 with z.open('ZIP64.txt','w',force_zip64=True) as f:f.write(b'ZIP64 content')
# CRC-only corruption of stored data leaves the central directory readable.
raw=bytearray((root/'stored.zip').read_bytes())
with zipfile.ZipFile(root/'stored.zip') as z:
 item=z.getinfo('Hồ sơ/Ghi chú.txt');off=item.header_offset
 name_len,extra_len=struct.unpack_from('<HH',raw,off+26)
 raw[off+30+name_len+extra_len]^=0x55
(root/'corrupt.zip').write_bytes(raw)
(root/'truncated.zip').write_bytes(raw[:80])
(root/'not-archive.zip').write_text('not a zip',encoding='utf-8')
for ext,mode in [('tar','w'),('tgz','w:gz'),('tar.bz2','w:bz2'),('tar.xz','w:xz')]:
 with tarfile.open(root/f'payload.{ext}',mode) as t:
  for p in sorted(payload.iterdir()):t.add(p,arcname=p.name)
with tarfile.open(root/'unsafe.tar','w') as t:
 item=tarfile.TarInfo('../escaped.txt');item.size=6;t.addfile(item,io.BytesIO(b'unsafe'))
with tarfile.open(root/'link.tar','w') as t:
 item=tarfile.TarInfo('link');item.type=tarfile.SYMTYPE;item.linkname='../outside';t.addfile(item)
# An incompressible file enables meaningful streaming cancellation.
large = root / 'large.bin'
if not large.exists():
 import random
 rng=random.Random(571)
 with large.open('wb') as f:
  for _ in range(64):f.write(rng.randbytes(1024*1024))
with zipfile.ZipFile(root/'large.zip','w',compression=zipfile.ZIP_STORED) as z:z.write(large,'large.bin')
for label,args in [('aes.zip',['a','-tzip','-mem=AES256','-pFixture-MatKhau-2026']),('legacy.zip',['a','-tzip','-mem=ZipCrypto','-pFixture-MatKhau-2026']),('payload.7z',['a','-t7z','-ms=on'])]:
 target=root/label
 if target.exists():target.unlink()
 subprocess.run(['/opt/homebrew/bin/7zz',*args,'-bd','-y',str(target),'.'],cwd=payload,check=True,stdout=subprocess.DEVNULL)
for name in ['stored.zip','aes.zip']:
 raw=(root/name).read_bytes();e=raw.rfind(b'PK\x05\x06')
 disk,cd_disk,n_disk,n,size,offset,comment=struct.unpack_from('<HHHHIIH',raw,e+4)
 record=struct.pack('<4sQHHIIQQQQ',b'PK\x06\x06',44,45,45,0,0,n,n,size,offset)
 locator=struct.pack('<4sIQI',b'PK\x06\x07',0,e,1)
 end=struct.pack('<4sHHHHIIH',b'PK\x05\x06',0,0,65535,65535,4294967295,4294967295,0)
 (root/('zip64-'+name)).write_bytes(raw[:e]+record+locator+end)
# Official libarchive RAR test archives, pin to a commit for reproducible fixture provenance.
commit='bfcf2a5bd241a4d4ccc814e16a618d188746cb88'
provenance=[]
for name in ['test_read_format_rar5_multiple_files.rar','test_read_format_rar5_multiple_files_solid.rar','test_read_format_rar_compress_normal.rar','test_read_format_rar5_encrypted.rar']:
 url=f'https://raw.githubusercontent.com/libarchive/libarchive/{commit}/libarchive/test/{name}.uu'
 data=urllib.request.urlopen(url).read().splitlines()
 begun=False;out=bytearray()
 for line in data:
  if line.startswith(b'begin '):begun=True;continue
  if not begun:continue
  if line==b'end':break
  if line:out.extend(binascii.a2b_uu(line))
 (root/name).write_bytes(out)
 provenance.append({'file':name,'url':url,'sha256':hashlib.sha256(out).hexdigest()})
(root/'provenance.json').write_text(json.dumps(provenance,indent=2),encoding='utf-8')
(root/'expected.json').write_text(json.dumps({name:hashlib.sha256(data).hexdigest() for name,data in files.items()},ensure_ascii=False,indent=2),encoding='utf-8')
print(f'Fixtures prepared: {root}')
