#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
evidence_dir="$PWD/docs/verification/PERFORMANCE-20261012"
mkdir -p "$evidence_dir" build/open-benchmark
if [[ ! -f build/open-fixtures/expected.json ]]; then
  python3 scripts/make-open-fixtures.py
fi
label="${1:-after}"
xcrun swiftc -O -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/OpenPerformance.swift -o "build/open-benchmark/$label"
"build/open-benchmark/$label" "$PWD/build/open-fixtures" "$evidence_dir/$label.json"
