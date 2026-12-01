#!/usr/bin/env python3
"""Small, synthetic native-UI fixtures; no user documents are read."""
from pathlib import Path
import zipfile,unicodedata,hashlib,json
base=Path(__file__).resolve().parents[1]
out=base/'build/compact-tabs-fixtures';out.mkdir(parents=True,exist_ok=True)
items=[]
for n in range(1,13):
 name=f'{n:02d}. Biểu mẫu tổng hợp và tài liệu kiểm thử giao diện tên rất dài năm 2026.zip'
 if n==1:name='01. Biểu mẫu tố tụng 2026.zip'
 if n==4:name=unicodedata.normalize('NFD',name)
 path=out/name
 with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED) as z:
  z.writestr(f'Chỉ thuộc tab {n:02d}.txt',f'Nội dung riêng của tab {n:02d}. Tiếng Việt có dấu.\n')
  z.writestr('Hồ sơ/Đề nghị.txt','Đề nghị kiểm tra Unicode và giải nén.\n')
  z.writestr('Hồ sơ/Báo cáo.txt','Báo cáo mẫu, không có thông tin cá nhân.\n')
 items.append({'file':name,'sha256':hashlib.file_digest(path.open('rb'),'sha256').hexdigest()})
(out/'manifest.json').write_text(json.dumps(items,ensure_ascii=False,indent=2)+'\n')
print(f'Created {len(items)} synthetic archives')
