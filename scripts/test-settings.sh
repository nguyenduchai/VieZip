#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if [[ ! -f build/settings-fixtures/Ho-so-thu-nghiem-tieng-Viet-rat-dai-2026.zip ]]; then
  python3 scripts/make-settings-fixtures.py
fi
settings_evidence="${SETTINGS_EVIDENCE_DIR:-$PWD/docs/verification/REFINED-20261020}"
mkdir -p "$settings_evidence"
check_dir="${TMPDIR:-/tmp}/viezip-settings-build"
mkdir -p "$check_dir"
# Bản biên dịch kiểm thử chỉ dùng trong lần chạy này; xóa khi xong để không để lại bản build cũ.
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
  VieZip/ZipFoundation/*.swift \
  VieZip/ThumbCache.swift VieZip/BrowserPreferences.swift VieZip/ArchiveEntry.swift VieZip/ArchiveReader.swift \
  VieZip/ArchiveModel.swift VieZip/Workspace.swift \
  VieZip/QuickExtractor.swift VieZip/ExtractionService.swift \
  VieZip/CaseworkServices.swift VieZip/LibArchiveReader.swift \
  Tests/SettingsChecks.swift -o "$check_dir/settings-checks"
"$check_dir/settings-checks" "$PWD/build/settings-fixtures/Ho-so-thu-nghiem-tieng-Viet-rat-dai-2026.zip" "$settings_evidence/settings-results.json"
