#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
evidence_dir="${CASEWORK_EVIDENCE_DIR:-$PWD/docs/verification/CASEWORK-20261010}"
mkdir -p "$evidence_dir"
if [[ ! -f build/casework-fixtures/expected.json ]]; then
  python3 scripts/make-casework-fixtures.py
fi
check_dir="${TMPDIR:-/tmp}/viezip-casework-build"
mkdir -p "$check_dir"
# Bản biên dịch kiểm thử chỉ dùng trong lần chạy này; xóa khi xong để không để lại bản build cũ.
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/CaseworkChecks.swift -o "$check_dir/casework-checks"
"$check_dir/casework-checks" "$PWD/build/casework-fixtures" "$evidence_dir"
