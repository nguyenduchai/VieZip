#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
python3 scripts/make-unicode-fixtures.py
check_dir="${TMPDIR:-/tmp}/viezip-unicode-build"
evidence_dir="${UNICODE_EVIDENCE_DIR:-$PWD/docs/verification/UNICODE-20261011}"
mkdir -p "$check_dir"
# Bản biên dịch kiểm thử chỉ dùng trong lần chạy này; xóa khi xong để không để lại bản build cũ.
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/UnicodeChecks.swift -o "$check_dir/unicode-checks"
"$check_dir/unicode-checks" "$PWD/build/unicode-fixtures" "$evidence_dir" "$@"
