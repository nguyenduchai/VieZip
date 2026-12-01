import Foundation

@main
struct CompactTabsChecks {
    enum Failure: Error { case failed(String) }
    @MainActor
    static func main() async throws {
        var results: [[String:String]] = []
        func check(_ name: String, _ passed: Bool) throws {
            guard passed else { throw Failure.failed(name) }
            results.append(["case":name,"status":"PASS"])
            print("PASS: \(name)")
        }
        // Số đo hàng tab mà TabStrip dùng thật (trước đây kiểm tra CompactTabLayout, một bố cục không còn được dùng).
        // 720 là bề rộng cửa sổ tối thiểu; thêm cửa sổ rất hẹp và rất rộng.
        for width in [0.0, 300, 720, 888, 1240, 1488, 2400] {
            for count in [1, 2, 4, 12, 120] {
                let m = TabStripMetrics(width: width, count: count)
                let edges = TabStripMetrics.horizontalPadding * 2 + (count > 1 ? TabStripMetrics.buttonSize + 6 + TabStripMetrics.overflowWidth : TabStripMetrics.buttonSize) + 8
                try check("Tab strip width \(Int(width)), \(count) tabs: widths bounded, overflow only when needed",
                          m.tabWidth >= TabStripMetrics.minTabWidth && m.tabWidth <= TabStripMetrics.maxTabWidth
                          && m.visibleWidth <= max(TabStripMetrics.minTabWidth, width - edges) + 0.01
                          && m.overflows == (m.contentWidth > m.available + 0.5)
                          && (!m.overflows || m.tabWidth == TabStripMetrics.minTabWidth)
                          && (m.overflows || m.visibleWidth == m.contentWidth))
            }
        }
        let single = TabStripMetrics(width: 1240, count: 1), many = TabStripMetrics(width: 1240, count: 40)
        try check("One tab is capped at the maximum width; many tabs scroll at the minimum width",
                  single.tabWidth == TabStripMetrics.maxTabWidth && !single.overflows && many.overflows && many.tabWidth == TabStripMetrics.minTabWidth)
        let odd = TabStripMetrics(width: .infinity, count: -3)
        try check("Invalid width or count never yields negative or non-finite sizes",
                  odd.tabWidth.isFinite && odd.visibleWidth.isFinite && odd.tabWidth >= TabStripMetrics.minTabWidth)
        let suite = "VieZip.CompactTabs.\(UUID())"
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let workspace = Workspace(defaults:defaults)
        let oldToken = workspace.searchFocusRequest
        try check("Welcome cannot focus unavailable archive search",!workspace.requestSearchFocus() && workspace.searchFocusRequest == oldToken)
        let a = workspace.selectedTab!
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("VieZip-compact-\(UUID()).zip")
        let archive = try Archive(url:temporary,accessMode:.create)
        let bytes = Data("Unicode".utf8)
        try archive.addEntry(with:"Đề nghị.txt",type:.file,uncompressedSize:Int64(bytes.count),compressionMethod:.none) { offset,size in
            bytes.subdata(in:Int(offset)..<min(Int(offset)+size,bytes.count))
        }
        defer { try? FileManager.default.removeItem(at:temporary) }
        a.open(url:temporary)
        for _ in 0..<500 {
            if !a.model.isLoading { break }
            try await Task.sleep(for:.milliseconds(10))
        }
        guard a.model.isArchiveOpen else { throw Failure.failed("Fixture did not open") }
        try check("One archive has a visible tab",workspace.isTabBarVisible)
        try check("Find issues a fresh focus request",workspace.requestSearchFocus() && workspace.searchFocusRequest != oldToken)
        a.model.searchText = "de nghi"
        let b = ArchiveTab();b.open(url:temporary)
        for _ in 0..<500 {
            if !b.model.isLoading { break }
            try await Task.sleep(for:.milliseconds(10))
        }
        guard b.model.isArchiveOpen else { throw Failure.failed("Second fixture did not open") }
        b.model.searchText = "bao cao"
        workspace.tabs.append(b);workspace.selectedID = b.id
        try check("Search query stays with its archive when switching tabs",a.model.searchText == "de nghi" && workspace.selectedTab?.model.searchText == "bao cao")
        workspace.selectedTab?.model.searchText = ""
        try check("Clearing selected query preserves other tab query",a.model.searchText == "de nghi" && b.model.searchText.isEmpty)
        workspace.dialogTabID = b.id
        try check("Modal dialog blocks search focus requests",!workspace.requestSearchFocus())
        workspace.dialogTabID = nil;b.model.isLoading = true
        try check("Busy archive blocks search focus requests",!workspace.requestSearchFocus())
        b.model.isLoading = false
        workspace.tabs = (0..<12).map { _ in ArchiveTab() }
        workspace.selectedID = workspace.tabs.last!.id
        let original = workspace.tabs
        let selectedID = workspace.selectedID!
        workspace.close(id:original[9].id)
        try check("Closing an inactive tab keeps the active tab selected",
                  workspace.selectedID == selectedID && !workspace.tabs.contains { $0.id == original[9].id } && workspace.tabs.count == 11)
        workspace.close(id:selectedID)
        try check("Closing the active last tab selects the surviving neighbour",
                  workspace.selectedID == original[10].id && workspace.tabs.contains { $0.id == workspace.selectedID })
        workspace.closeOthers(except:original[10].id,confirmation:{_ in true})
        try check("Closing other tabs leaves exactly the kept tab",
                  workspace.tabs.map(\.id) == [original[10].id] && workspace.selectedID == original[10].id)
        if let path = ProcessInfo.processInfo.environment["COMPACT_TABS_RESULTS"] {
            try JSONSerialization.data(withJSONObject:["status":"PASS","count":results.count,"cases":results],options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:path))
        }
        print("ALL \(results.count) COMPACT TAB CHECKS PASSED")
    }
}
