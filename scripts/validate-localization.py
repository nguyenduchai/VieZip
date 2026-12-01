#!/usr/bin/env python3
"""Validate source catalogs, interpolation contracts and compiler-discovered UI keys."""
import argparse,json,re,subprocess
from pathlib import Path
base=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser();parser.add_argument('--derived-data',default=str(Path(__file__).resolve().parents[1]/'build/DerivedData'));parser.add_argument('--evidence-dir',default='docs/verification/REFINED-20261020');args=parser.parse_args()
evidence=base/args.evidence_dir;evidence.mkdir(parents=True,exist_ok=True)
def catalog(lang):
 return json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(base/'VieZip'/f'{lang}.lproj/Localizable.strings')]))
vi,en=catalog('vi'),catalog('en')
errors=[]
if set(vi)!=set(en):errors.append('Catalog key sets differ')
pattern=re.compile(r'%(?:\d+\$)?(?:[-+#0 ]*\d*(?:\.\d+)?)?(?:lld|llu|ld|lu|@|d|u|f|g|s)')
for key in vi:
 if not en[key].strip():errors.append('Empty English translation: '+key)
 if pattern.findall(vi[key]) != pattern.findall(en[key]):errors.append('Interpolation mismatch: '+key)
root=Path(args.derived_data)/'Build/Intermediates.noindex/VieZip.build/Release/VieZip.build/Objects-normal/arm64'
keys=set()
for path in root.glob('*.stringsdata'):
 for entries in json.loads(path.read_text()).get('tables',{}).values():keys.update(x['key'] for x in entries)
nonlinguistic={"%lld","%lld%%","%lldpt","1.1 · Build 9","1.1 · Build 10","CSV UTF-8","OK","TXT UTF-8","VieZip","“%@”"}
missing=sorted(keys-set(vi)-nonlinguistic)
errors += ['Untranslated compiler-discovered key: '+k for k in missing]
if not keys:errors.append('No compiler localization evidence found')
report={'status':'FAIL' if errors else 'PASS','catalogKeysPerLanguage':len(vi),'compilerDiscoveredKeys':len(keys),'missingVietnameseUIKeys':missing,'interpolationContracts':'PASS' if not any('Interpolation' in e for e in errors) else 'FAIL','errors':errors,'scope':'Compiler-extracted UI strings and catalog contracts; native screenshots separately verify rendered language.'}
(evidence/'localization-results.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(report,ensure_ascii=False,indent=2));raise SystemExit(bool(errors))
