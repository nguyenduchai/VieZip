#!/usr/bin/env python3
"""Package the verified local app and current source; verify every delivered byte."""
import hashlib
import atexit
import json
import os
from pathlib import Path
import plistlib
import stat
import shutil
import subprocess
import tempfile
import zipfile
from release_maintenance import cleanup, info_for, release_names

base = Path(__file__).resolve().parents[1]
app = Path('/Applications/VieZip.app')
output = base / 'build'
info = info_for(app)
version, build = info['CFBundleShortVersionString'], info['CFBundleVersion']
app_name, source_name, checksums_name = release_names(info)
evidence = base / 'docs/verification' / f'RELEASE-{version}-build{build}'
output.mkdir(exist_ok=True)
staging = Path(tempfile.mkdtemp(prefix='.VieZip-package-', dir=output))
atexit.register(shutil.rmtree, staging, ignore_errors=True)
source_zip = staging / source_name
app_zip = staging / app_name
record_path = evidence / 'handoff-results.json'

def sha256(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def paths():
    raw = subprocess.run(['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'], cwd=base, capture_output=True, check=True).stdout
    result = []
    for name in raw.split(b'\0'):
        if not name:
            continue
        path = Path(name.decode())
        if path.parts[0] in ('build', 'source-review', '.git') or 'xcuserdata' in path.parts:
            continue
        if path.parts[:2] == ('docs', 'verification') and 'outputs' in path.parts:
            continue
        if path == record_path.parent.relative_to(base) / 'handoff.log':
            continue  # This log is being written by the packaging process itself.
        full = base / path
        if full.is_file() and not full.is_symlink():
            result.append(path)
    return sorted(result)

def write_source(files):
    with zipfile.ZipFile(source_zip, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path in files:
            archive.write(base / path, 'VieZip/' + str(path))

def verify_source(files):
    with zipfile.ZipFile(source_zip) as archive:
        assert archive.testzip() is None, 'Source ZIP CRC failure'
        assert set(archive.namelist()) == {'VieZip/' + str(path) for path in files}
        for path in files:
            assert archive.read('VieZip/' + str(path)) == (base / path).read_bytes(), path

def bundle_files(bundle):
    result = {}
    for path in bundle.rglob('*'):
        name = str(path.relative_to(bundle))
        if path.is_symlink():
            result[name] = {'link': os.readlink(path)}
        elif path.is_file():
            result[name] = {'sha256': sha256(path), 'mode': stat.S_IMODE(path.stat().st_mode)}
    return result

def validation_directory():
    """Retain the runtime QA gate before replacing packages or cleaning older builds."""
    for path in sorted((base / 'docs/verification').rglob('release-validation.json'), reverse=True):
        report = json.loads(path.read_text())
        if report.get('status') != 'PASS' or str(report.get('version')) != version or str(report.get('build')) != build:
            continue
        manifest = path.parent / 'final-source-sha256.json'
        automated = path.parent / 'automated-summary.json'
        if not manifest.is_file() or not automated.is_file():
            continue
        sources = json.loads(manifest.read_text())
        assert sources and all((base / name).is_file() and sha256(base / name) == digest for name, digest in sources.items()), 'Runtime source differs from verified build'
        assert json.loads(automated.read_text()).get('status') == 'PASS', 'Automated verification is not PASS'
        return path.parent
    raise AssertionError('No matching verified release/source/test evidence for the installed build')

def publish_packages():
    checksums = '\n'.join(sha256(path) + '  ' + path.name for path in [app_zip, source_zip]) + '\n'
    (staging / checksums_name).write_text(checksums)
    # Publish the checksum companion last; obsolete versions are still untouched here.
    for path in [app_zip, source_zip, staging / checksums_name]:
        os.replace(path, output / path.name)
    return checksums

evidence.mkdir(parents=True, exist_ok=True)
verified = validation_directory()
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, capture_output=True)
subprocess.run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(app), str(app_zip)], check=True)
with zipfile.ZipFile(app_zip) as archive:
    assert archive.testzip() is None, 'App ZIP CRC failure'
with tempfile.TemporaryDirectory(prefix='VieZip-handoff-') as temporary:
    subprocess.run(['ditto', '-x', '-k', str(app_zip), temporary], check=True)
    restored = Path(temporary) / 'VieZip.app'
    assert bundle_files(restored) == bundle_files(app), 'App bundle byte/mode mismatch'
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(restored)], check=True, capture_output=True)

# Publish a verified current pair before any cleanup; retain only this release.
files = [path for path in paths() if base / path != record_path]
write_source(files)
verify_source(files)
publish_packages()
cleaned = cleanup(base)
cleanup_receipt = evidence / 'cleanup-results.json'
if cleaned['movedCount'] or not cleanup_receipt.exists():
    cleanup_receipt.write_text(json.dumps(cleaned, ensure_ascii=False, indent=2) + '\n')
recorded_cleanup = json.loads(cleanup_receipt.read_text())
app_zip = output / app_name
# The final source includes the cleanup receipt and final handoff receipt.
source_zip = staging / source_name
files = [path for path in paths() if base / path != record_path]
record = {
    'status': 'PASS', 'version': version, 'build': build,
    'appPackage': str(output / app_name), 'sourcePackage': str(output / source_name),
    'appArchitecture': 'arm64', 'appCRC': 'PASS', 'appRestoredBundleBytesAndModes': 'PASS',
    'appRestoredDeepStrictSignature': 'PASS', 'sourceCRC': 'PASS', 'sourceFileBytes': 'PASS',
    'sourceFilesExcludingThisRecord': len(files),
    'sourceFileManifestSHA256': hashlib.sha256(json.dumps({str(path): sha256(base / path) for path in files}, sort_keys=True).encode()).hexdigest(),
    'excluded': ['build', 'source-review', '.git', 'xcuserdata', 'generated extraction output trees', 'active handoff log'],
    'archiveSHA256Companion': str(output / checksums_name),
    'runtimeVerificationEvidence': str(verified),
    'singleOfficialRelease': True,
    'obsoleteArtifactsMovedToTrash': recorded_cleanup['movedCount'],
    'cleanupMovedThisRun': cleaned['movedCount'],
    'cleanupReceipt': str(evidence / 'cleanup-results.json'),
    'note': 'ZIP checksums are outside the source ZIP to avoid a self-referential checksum.'
}
record_path.write_text(json.dumps(record, ensure_ascii=False, indent=2) + '\n')
files = paths()
assert record_path.relative_to(base) in files
write_source(files)
verify_source(files)
checksums = '\n'.join(sha256(path) + '  ' + path.name for path in [app_zip, source_zip]) + '\n'
(staging / checksums_name).write_text(checksums)
os.replace(source_zip, output / source_name)
os.replace(staging / checksums_name, output / checksums_name)
staging.rmdir()
print('PASS app ZIP CRC, bundle bytes/modes and restored signature')
print('PASS source ZIP CRC and', len(files), 'files byte-for-byte')
print('PASS one official release; obsolete artifacts moved to Trash:', cleaned['movedCount'])
print(checksums, end='')
