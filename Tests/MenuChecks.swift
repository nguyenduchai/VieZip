import AppKit
import Foundation

@main
struct MenuChecks {
    enum Failure: Error { case failed(String) }
    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("VieZip-menu-\(UUID())")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let suite = "VieZip.MenuChecks.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = Workspace(defaults: defaults)
        var results: [[String: String]] = []
        func check(_ name: String, _ value: @autoclosure () -> Bool) throws {
            guard value() else { throw Failure.failed(name) }
            results.append(["case": name, "status": "PASS"])
            print("PASS: \(name)")
        }
        func fixture(_ name: String) throws -> URL {
            let url = base.appendingPathComponent(name)
            let archive = try Archive(url: url, accessMode: .create)
            let bytes = Data("Nội dung mẫu Unicode".utf8)
            try archive.addEntry(with: "Hồ sơ/Đề nghị.txt", type: .file,
                                 uncompressedSize: Int64(bytes.count), compressionMethod: .none) { offset, size in
                bytes.subdata(in: Int(offset)..<min(Int(offset) + size, bytes.count))
            }
            return url
        }
        func settle() async throws {
            for _ in 0..<500 {
                if workspace.tabs.allSatisfy({ !$0.model.isLoading }) { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw Failure.failed("Load timeout")
        }
        try check("Empty workspace hides tab strip and uses app title", !workspace.isTabBarVisible && workspace.windowTitle == "VieZip")
        try check("Empty workspace enables Open and Create", workspace.canPerform(.open) && workspace.canPerform(.createZIP))
        try check("Empty workspace disables archive-only commands", BrowserMenuCommand.allCases.filter { $0 != .open && $0 != .createZIP }.allSatisfy { !workspace.canPerform($0) })
        let emptyID = workspace.selectedID!
        try check("Open request accepted without a visible tab strip", workspace.requestMenuCommand(.open))
        try check("Repeated shortcut cannot queue a second dialog", !workspace.requestMenuCommand(.createZIP))
        try check("Request delivered exactly once to selected tab", workspace.takeMenuCommand(for: emptyID) == .open && workspace.takeMenuCommand(for: emptyID) == nil)
        workspace.dialogTabID = emptyID
        try check("Presented dialog disables every menu action and tab close", BrowserMenuCommand.allCases.allSatisfy { !workspace.canPerform($0) } && !workspace.canCloseTab)
        workspace.dialogTabID = nil
        let a = try fixture("Hồ sơ A.zip"), b = try fixture("Hồ sơ B.zip")
        let before = try [a, b].map { try Data(contentsOf: $0) }
        workspace.open(urls: [a])
        try check("Loading file uses filename title and shows single tab", workspace.windowTitle == a.lastPathComponent && workspace.isTabBarVisible)
        try check("Loading disables archive actions but permits another Open", !workspace.canPerform(.verify) && !workspace.canPerform(.createZIP) && workspace.canPerform(.open) && !workspace.canCloseTab)
        try await settle()
        let aTab = workspace.selectedTab!
        try check("Loaded archive enables core tools and extract all", [.verify, .hash, .exportCatalog, .archiveInfo, .extractAll].allSatisfy(workspace.canPerform))
        try check("Selection extraction disabled before selection", !workspace.canPerform(.extractSelection))
        aTab.model.selection = ["missing.txt"]
        try check("Stale selection cannot enable extraction", !workspace.canPerform(.extractSelection))
        aTab.model.selection = ["Hồ sơ/Đề nghị.txt"]
        try check("Valid Unicode selection enables extraction", workspace.canPerform(.extractSelection))
        try check("Result export disabled until extraction has a report", !workspace.canPerform(.exportResult))
        aTab.model.lastOperationReport = OperationReport(archiveURL: a, scope: "Mẫu", outcome: "Hoàn tất", items: [])
        try check("Result export enabled for completed report", workspace.canPerform(.exportResult))
        // Quy tắc 12/11/2026: cây thư mục bật/tắt được ở mọi kiểu xem, để chỉ có một nút thu gọn
        // (nút hệ thống, không ẩn được theo kiểu xem) và nút đó luôn có tác dụng.
        workspace.viewMode = .columns
        try check("Columns keeps the single sidebar toggle usable", workspace.canToggleSidebar)
        aTab.model.searchText = "de nghi"
        try check("Search in columns keeps sidebar available", workspace.canToggleSidebar)
        aTab.model.searchText = ""
        workspace.viewMode = .gallery
        workspace.open(urls: [b])
        try await settle()
        let bTab = workspace.selectedTab!
        try check("Two archives show tab strip and neutral window title", workspace.isTabBarVisible && workspace.windowTitle == "VieZip")
        try check("New tab has independent selection and operation report", !workspace.canPerform(.extractSelection) && !workspace.canPerform(.exportResult))
        try check("Selected tab accepts command", workspace.requestMenuCommand(.hash))
        try check("Wrong tab cannot take command", workspace.takeMenuCommand(for: aTab.id) == nil)
        workspace.selectedID = aTab.id
        try check("Tab switch cancels stale queued command", workspace.menuRequest == nil && workspace.takeMenuCommand(for: bTab.id) == nil)
        try check("Returning tab retains view, selection and report", workspace.viewMode == .gallery && workspace.canPerform(.extractSelection) && workspace.canPerform(.exportResult))
        _ = workspace.requestMenuCommand(.verify)
        aTab.model.isLoading = true
        try check("Busy state is revalidated when command is consumed", workspace.takeMenuCommand(for: aTab.id) == nil)
        aTab.model.isLoading = false
        _ = workspace.requestMenuCommand(.hash)
        workspace.close(id: aTab.id)
        try check("Closing command owner clears pending action and keeps remaining tab", workspace.menuRequest == nil && workspace.isTabBarVisible && workspace.selectedID == bTab.id)
        workspace.close(id: bTab.id)
        try check("Last file close returns to clean welcome workspace", workspace.tabs.count == 1 && workspace.selectedTab?.openingURL == nil && !workspace.isTabBarVisible && workspace.windowTitle == "VieZip" && !workspace.canPerform(.verify))
        let after = try [a, b].map { try Data(contentsOf: $0) }
        try check("Menu operations preserve source bytes", before == after)
        if let path = ProcessInfo.processInfo.environment["MENU_RESULTS"] {
            try JSONSerialization.data(withJSONObject: ["status": "PASS", "count": results.count, "cases": results], options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: path))
        }
        print("ALL \(results.count) MENU CHECKS PASSED")
    }
}
