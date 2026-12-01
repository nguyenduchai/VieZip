import AppKit
import Foundation

@main
struct DirectOpenChecks {
    enum Failure: Error { case failed(String) }
    static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure.failed(message) }
    }
    static func require1<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw Failure.failed(message) }
        return value
    }

    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("VieZip-direct-open-\(UUID())")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        var suites: [String] = []
        defer { for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) } }
        func settings() -> UserDefaults {
            let name = "VieZip.DirectOpenChecks.\(UUID())"
            suites.append(name)
            return UserDefaults(suiteName: name)!
        }
        func fixture(_ name: String, entry: String) throws -> URL {
            let url = base.appendingPathComponent(name)
            let archive = try Archive(url: url, accessMode: .create)
            let data = Data(entry.utf8)
            try archive.addEntry(with: entry, type: .file, uncompressedSize: Int64(data.count),
                                 compressionMethod: .none, provider: { offset, size in
                data.subdata(in: Int(offset)..<min(Int(offset) + size, data.count))
            })
            return url
        }
        func settle(_ workspace: Workspace) async throws {
            for _ in 0..<500 {
                if workspace.tabs.allSatisfy({ !$0.model.isLoading }) { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw Failure.failed("Archive load timed out")
        }
        let a = try fixture("Hồ sơ A.zip", entry: "Chỉ thuộc A.txt")
        let b = try fixture("Hồ sơ B.zip", entry: "Chỉ thuộc B.txt")
        let c = try fixture("Hồ sơ C.zip", entry: "Chỉ thuộc C.txt")
        let sourceBytes = try [a, b, c].map { try Data(contentsOf: $0) }
        var results: [[String: String]] = []
        func pass(_ name: String) {
            results.append(["case": name, "status": "PASS"])
            print("PASS: \(name)")
        }

        let coldDefaults = settings()
        coldDefaults.set([b.path], forKey: "sessionArchives")
        let cold = Workspace(defaults: coldDefaults)
        try require(cold.openExternal(urls: [a]), "Cold-open event rejected")
        cold.restoreSessionIfNeeded()
        try require(cold.tabs.count == 1 && cold.selectedTab?.openingURL == a && cold.selectedTab?.title == a.lastPathComponent,
                    "Cold-open lost to old session or loading tab has wrong title")
        pass("Cold open before UI selects the requested file, overriding old session")

        try require(cold.selectedTab!.model.isLoading, "Fixture did not start asynchronous load")
        _ = cold.openExternal(urls: [b])
        try require(cold.tabs.count == 2 && cold.selectedTab?.openingURL == b && cold.tabs[0].openingURL == a,
                    "Warm-open overwrote loading tab or was deferred")
        pass("Second file opens immediately in another tab while first file loads")
        let aTab = cold.tabs[0]
        _ = cold.openExternal(urls: [a, a])
        try require(cold.tabs.count == 2 && cold.selectedID == aTab.id, "Duplicate loading file creates tab")
        pass("Repeated file during loading selects its existing tab")
        try await settle(cold)
        try require(aTab.model.allEntries.map(\.path) == ["Chỉ thuộc A.txt"] &&
                    cold.tabs[1].model.allEntries.map(\.path) == ["Chỉ thuộc B.txt"], "File contents crossed tabs")
        pass("Each tab reads the exact requested archive contents")
        aTab.model.searchText = "giữ tìm kiếm"
        aTab.viewMode = .gallery
        aTab.model.selection = ["Chỉ thuộc A.txt"]
        _ = cold.openExternal(urls: [b])
        _ = cold.openExternal(urls: [a])
        try require(cold.tabs.count == 2 && cold.selectedID == aTab.id &&
                    aTab.model.searchText == "giữ tìm kiếm" && aTab.viewMode == .gallery &&
                    aTab.model.selection == ["Chỉ thuộc A.txt"], "Reopen resets tab state")
        pass("Reopening an existing file preserves its search, view and selection")
        let alias = base.appendingPathComponent("Bí danh A.zip")
        try fm.createSymbolicLink(at: alias, withDestinationURL: a)
        _ = cold.openExternal(urls: [alias])
        try require(cold.tabs.count == 2 && cold.selectedID == aTab.id, "Symlink alias duplicated tab")
        pass("Symlink path selects the existing source tab")

        let batchDefaults = settings()
        let batch = Workspace(defaults: batchDefaults)
        _ = batch.openExternal(urls: [a, b, b, c, a])
        try require(batch.tabs.count == 3 && batch.selectedTab?.openingURL == c &&
                    batchDefaults.stringArray(forKey: "sessionArchives") == [a.path, b.path, c.path],
                    "Batch tab order, de-duplication or session persistence incorrect")
        pass("Multiple-file request creates ordered unique tabs and selects last new file")
        let folder = base.appendingPathComponent("Thư mục.zip")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let oldSelection = batch.selectedID
        try require(!batch.openExternal(urls: [URL(string: "https://example.com/example.zip")!,
                                                base.appendingPathComponent("document.txt"), folder]) &&
                    batch.tabs.count == 3 && batch.selectedID == oldSelection, "Unsupported request changed tabs")
        pass("Unsupported file, remote URL and directory do not replace the current tab")
        _ = batch.openExternal(urls: [base.appendingPathComponent("document.txt"), a])
        try require(batch.selectedTab?.openingURL == a && batch.tabs.count == 3, "Mixed request loses valid file")
        pass("Mixed request opens the supported archive")
        try await settle(batch)

        let missing = base.appendingPathComponent("Đã bị xóa.zip")
        _ = batch.openExternal(urls: [missing])
        try await settle(batch)
        let failedTab = batch.selectedTab!
        try require(failedTab.model.errorMessage != nil && failedTab.title == missing.lastPathComponent,
                    "Missing archive has no contextual tab error")
        _ = batch.openExternal(urls: [alias])
        try require(batch.tabs.contains { $0.id == failedTab.id } && batch.selectedTab?.openingURL == a,
                    "Opening another file discarded the failed tab")
        pass("Missing file reports error in its own named tab and preserves other tabs")
        let corrupt = base.appendingPathComponent("Hỏng.zip")
        try Data("not an archive".utf8).write(to: corrupt)
        let errors = Workspace(defaults: settings())
        _ = errors.openExternal(urls: [corrupt])
        try await settle(errors)
        let errorID = errors.selectedID
        _ = errors.openExternal(urls: [c])
        try await settle(errors)
        try require(errors.tabs.count == 2 && errors.tabs.first?.id == errorID &&
                    errors.tabs.first?.model.errorMessage != nil && errors.selectedTab?.model.archiveURL == c,
                    "New file overwrote failed archive tab")
        pass("Corrupt archive remains separate when a valid archive is opened next")
        batch.close(id: aTab.id) // Unrelated id must be harmless.
        let closedID = batch.tabs.first { $0.openingURL == b }!.id
        batch.close(id: closedID)
        _ = batch.openExternal(urls: [b])
        try require(batch.selectedTab?.openingURL == b && batch.selectedID != closedID,
                    "Reopening closed file failed")
        pass("Closed file can be reopened in a fresh tab")

        let restoreDefaults = settings()
        restoreDefaults.set([a.path, b.path, missing.path, folder.path, a.path], forKey: "sessionArchives")
        let restored = Workspace(defaults: restoreDefaults)
        restored.restoreSessionIfNeeded()
        restored.restoreSessionIfNeeded()
        try require(restored.tabs.count == 2, "Session restore duplicated or restored missing/directory items")
        _ = restored.openExternal(urls: [c])
        try require(restored.tabs.count == 3 && restored.selectedTab?.openingURL == c,
                    "Finder file lost after restoration")
        pass("Normal launch restores valid files once; subsequent Finder file gets another tab")
        let disabledDefaults = settings()
        disabledDefaults.set(false, forKey: "restoreSession")
        disabledDefaults.set([a.path], forKey: "sessionArchives")
        let disabled = Workspace(defaults: disabledDefaults)
        disabled.restoreSessionIfNeeded()
        try require(disabled.tabs.count == 1 && disabled.selectedTab?.openingURL == nil, "Disabled restore ignored")
        _ = disabled.openExternal(urls: [b])
        disabled.restoreSessionIfNeeded()
        try require(disabled.tabs.count == 1 && disabled.selectedTab?.openingURL == b,
                    "Explicit file blocked by restore preference")
        pass("Restore preference does not block direct file opening")
        try await settle(batch)
        try await settle(restored)
        try await settle(disabled)

        // "Tiếp tục duyệt": mở lại tệp nén ở đúng thư mục và tệp đã chọn lần trước.
        let nested = base.appendingPathComponent("Hồ sơ lồng nhau.zip")
        do {
            let archive = try Archive(url: nested, accessMode: .create)
            for path in ["Hồ sơ/2026/Biên bản.txt", "Hồ sơ/2026/Phụ lục.txt", "Gốc.txt"] {
                let data = Data(path.utf8)
                try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                                     compressionMethod: .none, provider: { offset, size in
                    data.subdata(in: Int(offset)..<min(Int(offset) + size, data.count))
                })
            }
        }
        let resumeDefaults = settings()
        func reopened(resume: Bool = true) async throws -> ArchiveTab {
            let workspace = Workspace(defaults: resumeDefaults)
            workspace.open(urls: [nested], resume: resume)
            try await settle(workspace)
            return workspace.selectedTab!
        }
        let firstVisit = try await reopened()
        let caseFolder = try require1(firstVisit.model.children(of: "").first { $0.isDirectory }, "Nested folder missing")
        let year = try require1(firstVisit.model.children(of: caseFolder.path).first { $0.isDirectory }, "Year folder missing")
        let annex = try require1(firstVisit.model.children(of: year.path).first { $0.name.hasPrefix("Ph") }, "Annex missing")
        try require(firstVisit.model.currentPath == "" && firstVisit.model.selection.isEmpty, "First open did not start at the top level")
        firstVisit.showFolder(year.path)
        firstVisit.model.selection = [annex.id]
        firstVisit.saveResumePosition(defaults: resumeDefaults)
        let saved = ArchiveResumeStore.state(for: nested, defaults: resumeDefaults)
        try require(saved?.folder == year.path && saved?.file == annex.path && saved?.fileCount == 3, "Resume position not saved")
        let secondVisit = try await reopened()
        try require(secondVisit.model.currentPath == year.path && secondVisit.model.selection == [annex.id]
                    && secondVisit.selectedFolder == year.path && secondVisit.columnPath.last == year.path
                    && secondVisit.expandedFolders.contains(caseFolder.path), "Archive did not reopen at the saved folder and file")
        pass("Reopening an archive returns to the saved folder and selected file")
        let atRoot = try await reopened(resume: false)
        try require(atRoot.model.currentPath == "" && atRoot.model.selection.isEmpty, "Open at top level still resumed")
        pass("Open at top level ignores the saved position")
        ArchiveResumeStore.save(url: nested, folder: "Không còn", file: "Không còn/x.txt", fileCount: 3, defaults: resumeDefaults)
        let stale = try await reopened()
        try require(stale.model.currentPath == "" && stale.model.selection.isEmpty, "Missing saved folder was not ignored")
        pass("A saved folder that no longer exists falls back to the top level")
        ArchiveResumeStore.save(url: nested, folder: year.path, file: annex.path, fileCount: 3, defaults: resumeDefaults)
        resumeDefaults.set(false, forKey: "resumeArchivePosition")
        let disabledResume = try await reopened()
        try require(disabledResume.model.currentPath == "", "Resume preference off still resumed")
        resumeDefaults.set(false, forKey: "recordRecentArchives")
        disabledResume.showFolder(caseFolder.path)
        disabledResume.saveResumePosition(defaults: resumeDefaults)
        try require(ArchiveResumeStore.state(for: nested, defaults: resumeDefaults)?.folder == year.path,
                    "Position saved although history recording is off")
        pass("Resume and history preferences are respected")
        Workspace.removeRecent(nested, defaults: resumeDefaults)
        try require(ArchiveResumeStore.state(for: nested, defaults: resumeDefaults) == nil, "Removing a recent archive kept its position")
        pass("Removing an archive from recents forgets its position")
        try require(try [a, b, c].map { try Data(contentsOf: $0) } == sourceBytes,
                    "Direct-open changed source archive bytes")
        pass("All opened source archives remain byte-for-byte unchanged")
        if let path = ProcessInfo.processInfo.environment["DIRECT_OPEN_RESULTS"] {
            let data = try JSONSerialization.data(withJSONObject: ["status": "PASS", "count": results.count, "cases": results],
                                                   options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path))
        }
        print("ALL \(results.count) DIRECT OPEN CHECKS PASSED")
    }
}
