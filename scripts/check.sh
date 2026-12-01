#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
# Cấu trúc giao diện (khung cửa sổ, nút trùng, menu trùng) phải đúng trước khi chạy hồi quy.
python3 -I scripts/check-ui-structure.py
check_dir="${TMPDIR:-/tmp}/viezip-check-build"
mkdir -p "$check_dir"
# Bản biên dịch kiểm thử chỉ dùng trong lần chạy này; xóa khi xong để không để lại bản build cũ.
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/RegressionChecks.swift -o "$check_dir/regression-checks"
"$check_dir/regression-checks"
