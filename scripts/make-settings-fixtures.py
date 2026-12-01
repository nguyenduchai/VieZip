#!/usr/bin/env python3
"""Create disposable, reproducible Unicode/metadata/Office UI and settings fixtures."""
from pathlib import Path
import argparse,hashlib,json,zipfile
base=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser();parser.add_argument('--output',type=Path,default=base/'build/settings-fixtures');args=parser.parse_args();root=args.output;root.mkdir(parents=True,exist_ok=True)
entries={'Hồ sơ/':'','Hồ sơ/Thư mục con/':'','Hồ sơ/Thư mục con/Ghi chú.txt':'VieZip settings QA: hồ sơ Việt Nam\nunique deep content','Hồ sơ/Tài liệu.txt':'VieZip QA only. Văn bản tiếng Việt.\nAccent test hồ sơ','Hello.txt':'VieZip QA disposable file.\nEnglish content.\n'+'Long line '*80,'__MACOSX/._Hello.txt':b'metadata','.DS_Store':b'metadata','~$Office.docx':b'temporary','.hidden.txt':'hidden'}
entries.update({f'Danh sách dài/Mục {i:03}.txt':f'Item {i}' for i in range(80)})
for name in ['Ho-so-thu-nghiem-tieng-Viet-rat-dai-2026.zip','Second-tab-English-test.zip']:
 with zipfile.ZipFile(root/name,'w') as archive:
  for path,data in entries.items():
   info=zipfile.ZipInfo(path,date_time=(2020,1,2,3,4,6));info.compress_type=zipfile.ZIP_DEFLATED
   if path.endswith('/'):info.external_attr=0o40755 << 16 | 0x10
   archive.writestr(info,data)
(root/'source-sha256.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in root.glob('*.zip')},indent=2)+'\n')
print('Created two reproducible settings fixtures in',root)
