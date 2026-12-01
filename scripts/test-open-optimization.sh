#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
evidence_dir="${OPEN_EVIDENCE_DIR:-$PWD/docs/verification/PERFORMANCE-20261012}"
mkdir -p "$evidence_dir" build/open-checks
# Bản biên dịch kiểm thử chỉ dùng trong lần chạy này; xóa khi xong để không để lại bản build cũ.
trap 'rm -rf build/open-checks' EXIT
if [[ ! -f build/open-fixtures/expected.json ]]; then
  python3 scripts/make-open-fixtures.py
fi
xcrun swiftc -O -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/OpenOptimizationChecks.swift -o build/open-checks/checks
build/open-checks/checks "$PWD/build/open-fixtures" "$evidence_dir/open-results.json"
