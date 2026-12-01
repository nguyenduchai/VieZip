import Foundation
import SwiftUI
import os
import CryptoKit
import AppKit

/// Các lệnh trình bày hộp thoại được chuyển đến đúng tab, không giữ closure của view cũ.
enum BrowserMenuCommand: CaseIterable, Equatable {
    case open, createZIP, extractAll, extractSelection, verify, hash, exportCatalog, exportResult, archiveInfo, openSelected, quickLook, openWith
}

struct BrowserMenuRequest: Identifiable, Equatable {
    let id = UUID()
    let command: BrowserMenuCommand
    let tabID: UUID
}

private struct ArchiveBrowserFocusKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var isArchiveBrowserWindow: Bool? {
        get { self[ArchiveBrowserFocusKey.self] }
        set { self[ArchiveBrowserFocusKey.self] = newValue }
    }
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
    /// Ghi ở mỗi sự kiện cuộn; không view nào vẽ theo giá trị này nên không theo dõi.
    @ObservationIgnored var scrollPositions: [String: CGPoint] = [:]
    @ObservationIgnored var isActive = false
    var sortOrder = [KeyPathComparator(\ArchiveEntry.name)]
    var viewMode = ViewMode(rawValue: UserDefaults.standard.string(forKey: "defaultViewMode") ?? "") ?? .list
    var inspectorSection = InspectorSection.preview
    private var backPaths: [String] = []
    private var forwardPaths: [String] = []
    var canGoBack: Bool { !backPaths.isEmpty }
    var canGoForward: Bool { !forwardPaths.isEmpty }
    /// File đang mở/chờ mở ở tab (kể cả khi load chưa xong) — để chống trùng tab.
    var openingURL: URL?
    /// Nhánh đang mở của cây thư mục; thuộc về tab nên đổi tab không làm cây thu gọn.
    var expandedFolders: Set<String> = []
    /// Vị trí lần trước (thư mục + tệp đang chọn) chờ áp dụng khi tệp nén tải xong.
    @ObservationIgnored private var pendingResume: ArchiveResumeState?

    init() {
        model.onLoaded = { [weak self] in self?.applyPendingResume() }
    }

    /// "Tiếp tục duyệt": trở lại thư mục và tệp đang chọn lần trước; mục không còn thì về gốc.
    func applyPendingResume() {
        guard let state = pendingResume else { return }
        pendingResume = nil
        let folder = state.folder.isEmpty || model.directoryEntry(for: state.folder) == nil ? "" : state.folder
        if !folder.isEmpty {
            applyFolder(folder)
            revealInTree(folder)
            expandedFolders.insert(folder)
        }
        if let file = state.file, let entry = model.entry(for: file), entry.parentPath == folder {
            model.selection = [entry.id]
        }
    }

    /// Mở các nhánh cha để thư mục đang xem luôn thấy được trong cây (khi điều hướng từ Danh sách/Cột).
    func revealInTree(_ path: String) {
        for ancestor in Self.chain(for: path).dropFirst().dropLast() where !expandedFolders.contains(ancestor) {
            expandedFolders.insert(ancestor)
        }
    }

    /// Chuỗi thư mục từ gốc tới cột đang xem, ví dụ ["", "docs", "docs/sub"].
    var columnPath: [String] = [""]
    /// Index cột đang focus (điều hướng phím).
    var columnFocus = 0

    var title: String {
        model.isArchiveOpen ? model.archiveName : (openingURL?.lastPathComponent ?? L10n.text("Tab mới"))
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

    /// Chế độ Cột kiểu Finder: chọn thư mục thì mở ngay cột con; chọn tệp thì thu các cột về
    /// thư mục chứa nó. Thư mục hiện tại, đường dẫn, cây thư mục và vùng xem trước luôn đồng bộ.
    func selectInColumns(_ entry: ArchiveEntry) {
        let folder = entry.isDirectory ? entry.path : entry.parentPath
        if folder != model.currentPath { showFolder(folder) }
        model.selection = [entry.id]
        if let index = columnPath.firstIndex(of: entry.parentPath) { columnFocus = index }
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

    /// Ghi thư mục và tệp đang chọn để lần sau mở lại đúng chỗ (tôn trọng "Ghi lịch sử mở tệp").
    func saveResumePosition(defaults: UserDefaults = .standard) {
        guard let url = model.archiveURL, !model.isOpeningArchive, pendingResume == nil,
              BrowserPreferences(defaults: defaults).bool("recordRecent") else { return }
        let folder = model.currentPath
        var file: String?
        if model.selection.count == 1, let id = model.selection.first, let entry = model.entry(for: id),
           entry.parentPath == folder { file = entry.path }
        ArchiveResumeStore.save(url: url, folder: folder, file: file, fileCount: model.fileCount, defaults: defaults)
    }

    func open(url: URL, resume: Bool = true, defaults: UserDefaults = .standard) {
        pendingResume = resume && BrowserPreferences(defaults: defaults).bool("resume")
            ? ArchiveResumeStore.state(for: url, defaults: defaults) : nil
        openingURL = url
        backPaths = []
        forwardPaths = []
        model.open(url: url)
        selectedFolder = ""
        columnPath = [""]
        columnFocus = 0
        expandedFolders = []
        sortOrder = [KeyPathComparator(\ArchiveEntry.name)]
    }
}

/// Workspace: tập tab trong cửa sổ.
@Observable
class Workspace {
    private let defaults: UserDefaults
    private var receivedExternalOpen = false
    private var didRestoreSession = false
    var tabs: [ArchiveTab] = [ArchiveTab()]
    var selectedID: UUID? {
        didSet {
            for tab in tabs { tab.isActive = tab.id == selectedID }
            if selectedID != oldValue, !BrowserPreferences(defaults: defaults).bool("rememberFolder"), let tab=selectedTab { tab.showFolder(""); tab.scrollPositions=[:] }
            if let request = menuRequest, request.tabID != selectedID { menuRequest = nil }
        }
    }
    private(set) var menuRequest: BrowserMenuRequest?
    var dialogTabID: UUID?
    private(set) var recentArchiveURLs: [URL] = []
    var showPreview = UserDefaults.standard.object(forKey: "showPreviewDefault") as? Bool ?? true
    var viewMode: ViewMode {
        get { selectedTab?.viewMode ?? .list }
        set { selectedTab?.viewMode = newValue }
    }
    var showSidebar = true
    // Độ rộng cây thư mục / vùng xem trước đo từ cột hệ thống khi người dùng kéo; chỉ lưu sau khi ngừng kéo,
    // và dùng làm độ rộng ban đầu ở lần mở sau.
    // Không theo dõi (ObservationIgnored): nếu ghi số đo làm khung cửa sổ dựng lại, hệ thống áp lại độ rộng
    // "ideal" cũ và cột bật về ngay khi đang kéo, nên người dùng không kéo rộng/hẹp được.
    @ObservationIgnored var sidebarWidth = UserDefaults.standard.object(forKey: "browserSidebarWidth") as? Double ?? 200 {
        didSet { scheduleLayoutSave() }
    }
    @ObservationIgnored var previewWidth: Double? = UserDefaults.standard.object(forKey: "browserPreviewWidth") as? Double {
        didSet { scheduleLayoutSave() }
    }
    @ObservationIgnored private var layoutSave: DispatchWorkItem?

    private func scheduleLayoutSave() {
        layoutSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveLayout() }
        layoutSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    /// Lưu độ rộng vùng ngay (gọi khi thoát hoặc sau khi ngừng kéo).
    func saveLayout() {
        layoutSave?.cancel()
        layoutSave = nil
        let store = UserDefaults.standard
        func put(_ value: Double?, _ key: String) {
            if let value { if store.object(forKey: key) as? Double != value { store.set(value, forKey: key) } }
            else if store.object(forKey: key) != nil { store.removeObject(forKey: key) }
        }
        put(sidebarWidth, "browserSidebarWidth")
        put(previewWidth, "browserPreviewWidth")
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedID = tabs.first?.id
        tabs.first?.isActive=true
        refreshRecentArchives()
    }

    var selectedTab: ArchiveTab? {
        tabs.first(where: { $0.id == selectedID })
    }

    var isTabBarVisible: Bool {
        tabs.count > 1 || selectedTab?.openingURL != nil || selectedTab?.model.isArchiveOpen == true
    }

    private(set) var searchFocusRequest = UUID()

    @discardableResult
    func requestSearchFocus() -> Bool {
        guard canBrowse else { return false }
        searchFocusRequest = UUID()
        return true
    }

    var windowTitle: String {
        guard tabs.count == 1, let tab = selectedTab,
              tab.openingURL != nil || tab.model.isArchiveOpen else { return "VieZip" }
        return tab.title
    }

    var canUseArchiveCommands: Bool {
        canBrowse && selectedTab?.model.isOperationRunning == false
    }

    /// Duyệt, tìm, đổi kiểu xem, xem trước: vẫn được phép khi đang giải nén/kiểm tra.
    var canBrowse: Bool {
        dialogTabID == nil && selectedTab?.model.isArchiveOpen == true && selectedTab?.model.isLoading == false
    }

    var hasValidSelection: Bool {
        guard let model = selectedTab?.model else { return false }
        return model.selection.contains { model.entry(for: $0) != nil }
    }

    var canCloseTab: Bool { dialogTabID == nil && selectedTab?.model.isBusy == false }

    /// Cây thư mục bật/tắt được ở mọi kiểu xem (một nút thu gọn duy nhất của hệ thống).
    var canToggleSidebar: Bool { canBrowse }

    func canPerform(_ command: BrowserMenuCommand) -> Bool {
        guard dialogTabID == nil else { return false }
        switch command {
        case .open: return true
        case .createZIP: return selectedTab?.model.isBusy == false
        case .openSelected, .quickLook, .openWith: return canBrowse && selectedTab?.model.selection.count == 1 && hasValidSelection
        case .extractSelection: return canUseArchiveCommands && hasValidSelection
        case .exportResult: return canUseArchiveCommands && selectedTab?.model.lastOperationReport != nil
        default: return canUseArchiveCommands
        }
    }

    @discardableResult
    func requestMenuCommand(_ command: BrowserMenuCommand) -> Bool {
        Logger(subsystem: "com.example.VieZip", category: "Menu").debug("Request \(String(describing: command), privacy: .public)")
        guard menuRequest == nil, canPerform(command), let selectedID else { return false }
        menuRequest = BrowserMenuRequest(command: command, tabID: selectedID)
        return true
    }

    func takeMenuCommand(for tabID: UUID) -> BrowserMenuCommand? {
        guard let request = menuRequest, request.tabID == tabID else { return nil }
        menuRequest = nil
        Logger(subsystem: "com.example.VieZip", category: "Menu").debug("Consume \(String(describing: request.command), privacy: .public)")
        guard selectedID == tabID, canPerform(request.command) else { return nil }
        return request.command
    }

    func refreshRecentArchives() {
        let urls = Self.recentArchives()
        if urls != recentArchiveURLs { recentArchiveURLs = urls }
    }

    /// Nhận tệp ngay, không đợi tab đang chọn tải xong. Mỗi tab tự tải độc lập.
    @discardableResult
    func openExternal(urls: [URL]) -> Bool {
        let archives = urls.filter { url in
            guard url.isFileURL, ArchiveFormat(url: url) != nil else { return false }
            var isDirectory: ObjCBool = false
            _ = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            return !isDirectory.boolValue
        }
        guard !archives.isEmpty else { return false }
        receivedExternalOpen = true
        open(urls: archives, forceFocus:true)
        return true
    }

    /// Chạy một lần sau sự kiện khởi động; tệp Finder có ưu tiên hơn phiên cũ.
    func restoreSessionIfNeeded() {
        guard !didRestoreSession else { return }
        didRestoreSession = true
        guard !receivedExternalOpen,
              defaults.object(forKey: "restoreSession") as? Bool ?? true,
              tabs.count == 1, let tab = selectedTab,
              tab.openingURL == nil, !tab.model.isLoading else { return }
        let urls = (defaults.stringArray(forKey: "sessionArchives") ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        openExternalSession(urls)
    }

    private func openExternalSession(_ urls: [URL]) {
        let archives = urls.filter {
            $0.isFileURL && ArchiveFormat(url: $0) != nil &&
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        var seen=Set<String>()
        let unique=archives.filter { seen.insert(canonical($0)).inserted }
        let limit=Int(BrowserPreferences(defaults:defaults).number("restoreLimit"))
        if !unique.isEmpty { open(urls:Array(unique.prefix(limit)),forceFocus:true) }
    }

    /// Mở archives: tab đang chọn nếu còn trống thì dùng luôn, còn lại tạo tab mới.
    func open(urls: [URL], forceFocus: Bool = false, resume: Bool = true) {
        let preferences=BrowserPreferences(defaults:defaults)
        let previousID=selectedID
        var openedNewTab=false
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
            if let tab = selectedTab, tab.openingURL == nil,
               !tab.model.isArchiveOpen, !tab.model.isLoading {
                tab.open(url: url, resume: resume, defaults: defaults)
            } else {
                let tab = ArchiveTab()
                openedNewTab=true
                tab.open(url: url, resume: resume, defaults: defaults)
                if preferences["newTabPosition"] == "after", let index=tabs.firstIndex(where:{$0.id == selectedID}) { tabs.insert(tab,at:index+1) } else { tabs.append(tab) }
                selectedID = tab.id
            }
        }
        if openedNewTab, !forceFocus, !preferences.bool("focusNew"), let previousID, tabs.contains(where:{$0.id == previousID}) { selectedID=previousID }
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
        defaults.set(paths, forKey: "sessionArchives")
    }

    /// Hủy lượt mở của một tab; tab chưa có tệp nào trở về màn hình bắt đầu và không còn trong phiên.
    @MainActor func cancelOpening(_ tab: ArchiveTab) {
        tab.model.cancelOpen()
        if !tab.model.isArchiveOpen { tab.openingURL = nil }
        persistSession()
    }

    func close(id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        if menuRequest?.tabID == id { menuRequest = nil }
        if dialogTabID == id { dialogTabID = nil }
        tabs[idx].saveResumePosition()
        tabs[idx].model.discardTemporaryFiles()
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

    /// Thời điểm mở gần nhất của từng tệp trong danh sách gần đây (đường dẫn → giây kể từ 1970),
    /// để màn hình bắt đầu hiện "Hôm nay, 14:50". Chỉ giữ cho các đường dẫn còn trong danh sách.
    static let recentDatesKey = "recentArchiveDates"

    static func recordRecent(_ url: URL,defaults:UserDefaults = .standard,now:Date = Date()) {
        let preferences=BrowserPreferences(defaults:defaults)
        guard preferences.bool("recordRecent") else { return }
        var list = defaults.stringArray(forKey: "recentArchives") ?? []
        list.removeAll(where: { $0 == url.path })
        list.insert(url.path, at: 0)
        let kept = Array(list.prefix(Int(preferences.number("recents"))))
        defaults.set(kept, forKey: "recentArchives")
        var dates = defaults.dictionary(forKey: recentDatesKey) as? [String: Double] ?? [:]
        dates[url.path] = now.timeIntervalSince1970
        defaults.set(dates.filter { kept.contains($0.key) }, forKey: recentDatesKey)
    }

    static func recentArchives() -> [URL] {
        let list = UserDefaults.standard.stringArray(forKey: "recentArchives") ?? []
        return list.prefix(Int(BrowserPreferences.current.number("recents"))).map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Lần mở gần nhất; tệp ghi từ trước build 32 chưa có mốc này.
    static func recentOpenDate(_ url: URL,defaults:UserDefaults = .standard) -> Date? {
        (defaults.dictionary(forKey: recentDatesKey)?[url.path] as? Double).map(Date.init(timeIntervalSince1970:))
    }

    static func removeRecent(_ url: URL,defaults:UserDefaults = .standard) {
        var list = defaults.stringArray(forKey: "recentArchives") ?? []
        list.removeAll(where: { $0 == url.path })
        defaults.set(list, forKey: "recentArchives")
        var dates = defaults.dictionary(forKey: recentDatesKey) as? [String: Double] ?? [:]
        if dates.removeValue(forKey: url.path) != nil { defaults.set(dates, forKey: recentDatesKey) }
        ArchiveResumeStore.remove(url, defaults: defaults)
    }

    static func clearRecents(defaults:UserDefaults = .standard) {
        defaults.removeObject(forKey: "recentArchives")
        defaults.removeObject(forKey: recentDatesKey)
        ArchiveResumeStore.clear(defaults: defaults)
    }

    func moveTab(_ delta: Int) {
        guard dialogTabID == nil, let index=tabs.firstIndex(where:{$0.id == selectedID}), !tabs.isEmpty else { return }
        selectedID=tabs[(index+delta+tabs.count)%tabs.count].id
    }

    @MainActor @discardableResult func closeOthers(except id: UUID,confirmation:((Int)->Bool)? = nil)->Bool {
        guard tabs.contains(where:{$0.id == id}) else { return false }
        let count=tabs.filter { $0.id != id }.count
        if BrowserActionPolicy.shouldConfirmClosing(count,preferences:BrowserPreferences(defaults:defaults)),
           !(confirmation?(count) ?? BrowserActionPolicy.confirmClosing(count)) { return false }
        if let request = menuRequest, request.tabID != id { menuRequest = nil }
        if dialogTabID != id { dialogTabID = nil }
        for tab in tabs where tab.id != id { tab.saveResumePosition(); tab.model.discardTemporaryFiles() }
        tabs = tabs.filter { $0.id == id }
        if tabs.isEmpty { tabs = [ArchiveTab()] }
        selectedID = tabs.first?.id
        persistSession()
        return true
    }
}

/// Vị trí đã xem trong một tệp nén — giống "Tiếp tục đọc" của trình đọc PDF: thư mục đang mở,
/// tệp đang chọn và ảnh thu nhỏ của tệp đó (nếu đã xem trước), để mở lại đúng chỗ.
struct ArchiveResumeState: Equatable {
    var folder: String
    var file: String?
    var fileCount: Int
    var savedAt: Date
    /// Đường dẫn mục mà ảnh thu nhỏ đã lưu thể hiện; khác `file` thì không dùng ảnh.
    var thumbnailEntry: String?

    var hasThumbnail: Bool { thumbnailEntry != nil && thumbnailEntry == file }
}

enum ArchiveResumeStore {
    static let key = "archiveResumeStates"
    static let limit = 60

    static func state(for url: URL, defaults: UserDefaults = .standard) -> ArchiveResumeState? {
        guard let raw = (defaults.dictionary(forKey: key) as? [String: [String: Any]])?[url.path] else { return nil }
        return ArchiveResumeState(folder: raw["folder"] as? String ?? "", file: raw["file"] as? String,
                                  fileCount: (raw["count"] as? NSNumber)?.intValue ?? 0,
                                  savedAt: Date(timeIntervalSince1970: (raw["time"] as? NSNumber)?.doubleValue ?? 0),
                                  thumbnailEntry: raw["thumb"] as? String)
    }

    /// Ghi vị trí mới; giữ ảnh thu nhỏ cũ nếu vẫn đúng tệp. Chỉ giữ `limit` tệp dùng gần nhất.
    static func save(url: URL, folder: String, file: String?, fileCount: Int,
                     defaults: UserDefaults = .standard, now: Date = Date()) {
        var all = defaults.dictionary(forKey: key) as? [String: [String: Any]] ?? [:]
        let old = all[url.path]
        if old?["folder"] as? String == folder, old?["file"] as? String == file,
           (old?["count"] as? NSNumber)?.intValue == fileCount { return }
        var raw: [String: Any] = ["folder": folder, "count": fileCount, "time": now.timeIntervalSince1970]
        if let file { raw["file"] = file }
        if let thumb = old?["thumb"] as? String, thumb == file { raw["thumb"] = thumb }
        all[url.path] = raw
        if all.count > limit {
            let keep = all.sorted { ($0.value["time"] as? Double ?? 0) > ($1.value["time"] as? Double ?? 0) }.prefix(limit)
            let dropped = Set(all.keys).subtracting(keep.map(\.key))
            for path in dropped { removeThumbnail(URL(fileURLWithPath: path)) }
            all = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        defaults.set(all, forKey: key)
    }

    static func remove(_ url: URL, defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: key) as? [String: [String: Any]] ?? [:]
        if all.removeValue(forKey: url.path) != nil { defaults.set(all, forKey: key) }
        removeThumbnail(url)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
        if let dir = thumbnailDirectory { try? FileManager.default.removeItem(at: dir) }
    }

    // MARK: Ảnh thu nhỏ của tệp đang xem (~/Library/Caches/<bundle>.Resume)

    nonisolated(unsafe) static var overrideDirectory: URL?
    static var thumbnailDirectory: URL? {
        if let overrideDirectory { return overrideDirectory }
        let bundle = Bundle.main.bundleIdentifier ?? "com.example.VieZip"
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(bundle + ".Resume", isDirectory: true)
    }

    static func thumbnailURL(for url: URL) -> URL? {
        guard let dir = thumbnailDirectory else { return nil }
        let digest = SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(digest + ".jpg")
    }

    static func removeThumbnail(_ url: URL) {
        if let file = thumbnailURL(for: url) { try? FileManager.default.removeItem(at: file) }
    }

    /// Lưu ảnh đã dựng (JPEG) cho tệp đang chọn rồi đánh dấu trong vị trí đã lưu.
    static func storeThumbnail(_ image: CGImage, archive: URL, entryPath: String, defaults: UserDefaults = .standard) {
        guard let target = thumbnailURL(for: archive) else { return }
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82]),
              (try? data.write(to: target, options: .atomic)) != nil else { return }
        var all = defaults.dictionary(forKey: key) as? [String: [String: Any]] ?? [:]
        // Vị trí được ghi trễ (gộp thao tác), nên ảnh có thể đến trước: tạo bản ghi theo tệp đang chọn.
        let parent = entryPath.split(separator: "/").dropLast().joined(separator: "/")
        var raw = all[archive.path] ?? ["folder": parent, "count": 0, "time": Date().timeIntervalSince1970]
        if raw["file"] == nil { raw["file"] = entryPath; raw["folder"] = parent }
        raw["thumb"] = entryPath
        all[archive.path] = raw
        defaults.set(all, forKey: key)
    }
}

enum InspectorSection: String, CaseIterable, Identifiable {
    case preview = "Xem trước"
    case info = "Thông tin"
    var id: Self { self }
}

/// Bề rộng hàng tab (dùng thẳng bởi `TabStrip`, tách ra để kiểm thử): tab chia đều trong khoảng
/// 140–260 điểm; không đủ chỗ thì giữ 140 và cuộn ngang, kèm menu danh sách tab.
struct TabStripMetrics {
    static let minTabWidth = 140.0
    static let maxTabWidth = 260.0
    static let tabSpacing = 2.0
    static let capsuleHeight = 32.0
    static let itemHeight = 26.0
    static let buttonSize = 32.0
    static let overflowWidth = 44.0
    static let horizontalPadding = 12.0
    static var capsuleInset: Double { (capsuleHeight - itemHeight) / 2 }

    let available: Double
    let tabWidth: Double
    let contentWidth: Double
    let overflows: Bool

    init(width: Double, count rawCount: Int) {
        let count = Double(max(1, rawCount))
        let width = width.isFinite ? max(0, width) : 0
        // Nút + luôn có; nhiều tab thì chừa chỗ cho menu danh sách tab.
        let trailing = rawCount > 1 ? Self.buttonSize + 6 + Self.overflowWidth : Self.buttonSize
        available = max(Self.minTabWidth, width - Self.horizontalPadding * 2 - trailing - 8)
        let natural = (available - Self.capsuleInset * 2 - Self.tabSpacing * (count - 1)) / count
        tabWidth = min(Self.maxTabWidth, max(Self.minTabWidth, natural))
        contentWidth = tabWidth * count + Self.tabSpacing * (count - 1) + Self.capsuleInset * 2
        overflows = contentWidth > available + 0.5
    }

    /// Bề rộng phần nhìn thấy của nhóm tab.
    var visibleWidth: Double { min(contentWidth, available) }
}
