#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
check_dir="${TMPDIR:-/tmp}/viezip-compact-tabs-build"
mkdir -p "$check_dir"
# Bản biên dịch kiểm thử chỉ dùng trong lần chạy này; xóa khi xong để không để lại bản build cũ.
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/CompactTabsChecks.swift -o "$check_dir/compact-tabs-checks"
"$check_dir/compact-tabs-checks"
