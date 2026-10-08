import Foundation
import SwiftUI

extension Notification.Name {
    /// AppDelegate / Service post lên khi cần mở archives trong tab.
    static let openArchiveURLs = Notification.Name("ZipBrowser.openArchiveURLs")
}

/// Chế độ xem (kiểu Finder).
enum ViewMode: String, CaseIterable, Identifiable {
    case columns = "Cột"
    case list = "Danh sách"
    case gallery = "Lưới"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .columns: return "rectangle.split.3x1"
        case .list: return "list.bullet"
        case .gallery: return "square.grid.2x2"
        }
    }
}

/// Một tab = một archive đang mở, giữ state riêng (điều hướng, sort, tìm kiếm, chọn).
@Observable
class ArchiveTab: Identifiable {
    let id = UUID()
    var model = ArchiveModel()
    var selectedFolder: String? = ""
    var sortOrder = [KeyPathComparator(\ArchiveEntry.name)]
    var viewMode = ViewMode(rawValue: UserDefaults.standard.string(forKey: "defaultViewMode") ?? "") ?? .list
    var inspectorSection = InspectorSection.preview
    private var backPaths: [String] = []
    private var forwardPaths: [String] = []
    var canGoBack: Bool { !backPaths.isEmpty }
    var canGoForward: Bool { !forwardPaths.isEmpty }
    /// File đang mở/chờ mở ở tab (kể cả khi load chưa xong) — để chống trùng tab.
    var openingURL: URL?
    /// Chuỗi thư mục từ gốc tới cột đang xem, ví dụ ["", "docs", "docs/sub"].
    var columnPath: [String] = [""]
    /// Index cột đang focus (điều hướng phím).
    var columnFocus = 0

    var title: String {
        model.isArchiveOpen ? model.archiveName : "Tab mới"
    }

    /// Dựng chuỗi cột từ gốc tới 1 thư mục.
    static func chain(for path: String) -> [String] {
        var result = [""]
        var acc = ""
        for comp in path.split(separator: "/").map(String.init) {
            acc = acc.isEmpty ? comp : acc + "/" + comp
            result.append(acc)
        }
        return result
    }

    /// Hiển thị 1 thư mục (đồng bộ sidebar + cột + model).
    func showFolder(_ path: String) {
        guard path != model.currentPath else { return }
        backPaths.append(model.currentPath)
        forwardPaths = []
        model.searchText = ""
        applyFolder(path)
    }

    func goBack() {
        guard let path = backPaths.popLast() else { return }
        forwardPaths.append(model.currentPath)
        model.searchText = ""
        applyFolder(path)
    }

    func goForward() {
        guard let path = forwardPaths.popLast() else { return }
        backPaths.append(model.currentPath)
        model.searchText = ""
        applyFolder(path)
    }

    private func applyFolder(_ path: String) {
        model.navigate(to: path)
        selectedFolder = path
        columnPath = Self.chain(for: path)
        columnFocus = max(0, columnPath.count - 1)
    }

    func open(url: URL) {
        openingURL = url
        backPaths = []
        forwardPaths = []
        model.open(url: url)
        selectedFolder = ""
        columnPath = [""]
        columnFocus = 0
        sortOrder = [KeyPathComparator(\ArchiveEntry.name)]
    }
}

/// Workspace: tập tab trong cửa sổ.
@Observable
class Workspace {
    var tabs: [ArchiveTab] = [ArchiveTab()]
    var selectedID: UUID?
    var showPreview = UserDefaults.standard.object(forKey: "showPreviewDefault") as? Bool ?? true
    var viewMode: ViewMode {
        get { selectedTab?.viewMode ?? .list }
        set { selectedTab?.viewMode = newValue }
    }
    var showSidebar = true
    var sidebarWidth = UserDefaults.standard.object(forKey: "browserSidebarWidth") as? Double ?? 200 {
        didSet { UserDefaults.standard.set(sidebarWidth, forKey: "browserSidebarWidth") }
    }
    var previewWidth: Double? = UserDefaults.standard.object(forKey: "browserPreviewWidth") as? Double {
        didSet {
            if let previewWidth { UserDefaults.standard.set(previewWidth, forKey: "browserPreviewWidth") }
            else { UserDefaults.standard.removeObject(forKey: "browserPreviewWidth") }
        }
    }
    var columnPreviewWidth: Double? = UserDefaults.standard.object(forKey: "columnPreviewWidth") as? Double {
        didSet {
            if let columnPreviewWidth { UserDefaults.standard.set(columnPreviewWidth, forKey: "columnPreviewWidth") }
            else { UserDefaults.standard.removeObject(forKey: "columnPreviewWidth") }
        }
    }

    init() {
        selectedID = tabs.first?.id
    }

    var selectedTab: ArchiveTab? {
        tabs.first(where: { $0.id == selectedID })
    }

    /// Mở archives: tab đang chọn nếu còn trống thì dùng luôn, còn lại tạo tab mới.
    func open(urls: [URL]) {
        // Bỏ trùng trong cùng đợt mở (so chuẩn hoá: /tmp ≈ /private/tmp).
        var seen = Set<String>()
        let unique = urls.filter { seen.insert(canonical($0)).inserted }
        for url in unique {
            // File đã mở (kể cả đang load) → chuyển tới tab đó, không tạo tab mới.
            if let existing = tabs.first(where: { tabTargets($0, url: url) }) {
                selectedID = existing.id
                continue
            }
            // Tab trống THẬT SỰ (chưa mở và không đang load) mới tái dùng —
            // nếu không, mở nhiều file cùng lúc sẽ dồn chung 1 tab do load bất đồng bộ.
            if let tab = selectedTab, !tab.model.isArchiveOpen, !tab.model.isLoading {
                tab.open(url: url)
            } else {
                let tab = ArchiveTab()
                tab.open(url: url)
                tabs.append(tab)
                selectedID = tab.id
            }
        }
        persistSession()
    }

    /// Tab này có đang giữ/mở file url không (so chuẩn hoá symlink).
    private func tabTargets(_ tab: ArchiveTab, url: URL) -> Bool {
        let want = canonical(url)
        if let current = tab.model.archiveURL, canonical(current) == want { return true }
        if let opening = tab.openingURL, canonical(opening) == want { return true }
        return false
    }

    private func canonical(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardized.path
    }

    private func persistSession() {
        let paths = tabs.compactMap { ($0.model.archiveURL ?? $0.openingURL)?.path }
        UserDefaults.standard.set(paths, forKey: "sessionArchives")
    }

    func close(id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: idx)
        if tabs.isEmpty {
            let tab = ArchiveTab()
            tabs.append(tab)
            selectedID = tab.id
        } else if selectedID == id {
            selectedID = tabs[min(idx, tabs.count - 1)].id
        }
        persistSession()
    }

    static func recordRecent(_ url: URL) {
        var list = UserDefaults.standard.stringArray(forKey: "recentArchives") ?? []
        list.removeAll(where: { $0 == url.path })
        list.insert(url.path, at: 0)
        UserDefaults.standard.set(Array(list.prefix(10)), forKey: "recentArchives")
    }

    static func recentArchives() -> [URL] {
        let list = UserDefaults.standard.stringArray(forKey: "recentArchives") ?? []
        return list.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func removeRecent(_ url: URL) {
        var list = UserDefaults.standard.stringArray(forKey: "recentArchives") ?? []
        list.removeAll(where: { $0 == url.path })
        UserDefaults.standard.set(list, forKey: "recentArchives")
    }

    static func clearRecents() {
        UserDefaults.standard.removeObject(forKey: "recentArchives")
    }

    func closeOthers(except id: UUID) {
        tabs = tabs.filter { $0.id == id }
        if tabs.isEmpty { tabs = [ArchiveTab()] }
        selectedID = tabs.first?.id
        persistSession()
    }
}

enum InspectorSection: String, CaseIterable, Identifiable {
    case preview = "Xem trước"
    case info = "Thông tin"
    var id: Self { self }
}
