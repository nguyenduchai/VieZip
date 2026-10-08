#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
check_dir="${TMPDIR:-/tmp}/zipbrowser-check-build"
mkdir -p "$check_dir"
xcrun swiftc -swift-version 5 -parse-as-library \
  ZipBrowser/ZipFoundation/*.swift \
  ZipBrowser/ArchiveEntry.swift ZipBrowser/ArchiveReader.swift \
  ZipBrowser/ArchiveModel.swift ZipBrowser/Workspace.swift \
  ZipBrowser/QuickExtractor.swift ZipBrowser/ExtractionService.swift \
  Tests/RegressionChecks.swift -o "$check_dir/regression-checks"
"$check_dir/regression-checks"
