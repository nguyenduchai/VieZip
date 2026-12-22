import AppKit
import Foundation

/// State trung tâm của app: mở archive, điều hướng thư mục, tìm kiếm, giải nén, mở file.
@Observable
class ArchiveModel {
    var archiveURL: URL?
    var archiveName = ""
    var format: ArchiveFormat?
    var allEntries: [ArchiveEntry] = []
    var currentPath = ""
    var searchText = ""
    var selection = Set<String>()
    /// Đang mở/đọc archive (khóa cả tab).
    var isLoading = false
    /// Đang giải nén/kiểm tra: vẫn duyệt được, chỉ khóa thao tác ghi và đóng tab.
    var isOperationRunning = false
    var isBusy: Bool { isLoading || isOperationRunning }
    var errorMessage: String?
    /// Hiện file/thư mục ẩn (tên bắt đầu bằng "."). Đồng bộ từ Cài đặt.
    var showHiddenFiles = false
    var hideMacMetadata = true
    var hideOfficeTemporary = true
    var accentInsensitiveSearch = true
    @ObservationIgnored private var displayedTree: (String,[FolderNode])?
    /// Gọi ngay sau khi tệp nén tải xong (tab dùng để trở lại vị trí đã xem lần trước).
    @ObservationIgnored var onLoaded: (() -> Void)?
    init() { applyPreferences() }
    func applyPreferences() {
        let p=BrowserPreferences.current
        syncDisplayPreferences(p)
        let scope: ArchiveSearchScope = p["searchScope"] == "folder" ? .folder : .all
        if searchScope != scope { searchScope = scope }
        if searchInContent != p.bool("content") { searchInContent = p.bool("content") }
    }

    /// Chỉ gán khi khác: mỗi lần gán thuộc tính @Observable đều làm giao diện vẽ lại.
    func syncDisplayPreferences(_ p: BrowserPreferences = .current) {
        if showHiddenFiles != p.bool("hidden") { showHiddenFiles = p.bool("hidden") }
        if hideMacMetadata != p.bool("hideMac") { hideMacMetadata = p.bool("hideMac") }
        if hideOfficeTemporary != p.bool("hideOffice") { hideOfficeTemporary = p.bool("hideOffice") }
        if accentInsensitiveSearch != p.bool("accent") { accentInsensitiveSearch = p.bool("accent") }
    }

    // MARK: - Mật khẩu

    /// Mật khẩu của phiên mở hiện tại (chỉ giữ trong RAM).
    var password: String?
    /// Archive đang đòi mật khẩu → hiện sheet nhập.
    var needsPassword = false
    /// Mật khẩu vừa nhập bị từ chối.
    var passwordRejected = false
    /// URL chờ mở lại khi archive mã hóa cả tên file (mở lần đầu thất bại).
    var authPendingURL: URL?
    /// Tăng mỗi lần nhập mật khẩu đúng → preview tự load lại.
    var previewEpoch = 0

    // MARK: - Tìm kiếm nâng cao

    var searchKind: SearchKindFilter = .all
    var searchSize: SearchSizeFilter = .all
    var searchDate: SearchDateFilter = .all
    var searchScope = ArchiveSearchScope.all
    var searchInContent = false
    var contentMatches = Set<String>() { didSet { contentMatchesVersion &+= 1 } }
    /// Đổi khi kết quả tìm nội dung đổi; khóa của bộ nhớ danh sách hiển thị.
    private(set) var contentMatchesVersion = 0
    var contentSnippets = [String: String]()
    var isContentSearching = false
    /// true khi archive vượt ngân sách quét (kết quả có thể chưa đủ).
    var contentTruncated = false
    private var contentTask: Task<Void, Never>?
    private var contentCancellation = WorkCancellation()
    /// Tệp văn bản đã giải nén cho tìm nội dung; dùng lại giữa các từ khóa của cùng lần mở.
    private var contentCacheDir: URL?
    /// Số tệp đang được chuẩn bị để mở/chia sẻ (không chặn giao diện).
    var preparingFileCount = 0

    private var reader: ArchiveReader?
    private var cacheDir: URL?
    /// mtime của archive lúc mở (khóa cache ảnh thu nhỏ).
    private(set) var archiveModifiedTime: Double = 0

    // MARK: - Index O(1) (dựng 1 lần khi mở, tra cứu hằng số)

    /// Con trực tiếp của từng thư mục, đã sắp xếp (thư mục trước, tên A→Z).
    private var childrenIndex: [String: [ArchiveEntry]] = [:]
    private var entryMap: [String: ArchiveEntry] = [:]
    private var dirEntryMap: [String: ArchiveEntry] = [:]
    private var cachedDirectoryPaths: Set<String> = []
    private var cachedFolderTree: [FolderNode] = []
    private var cachedVisibleFolderTree: [FolderNode] = []
    /// Path gộp dấu sẵn, thẳng hàng với `allEntries` (tìm không dấu không fold lại mỗi lần gõ).
    private var foldedPaths: [String] = []
    /// Tổng hợp hậu duệ của từng thư mục ("" = cả tệp nén).
    private var directoryStatsMap: [String: DirectoryStats] = [:]
    private var fileCountsByMask = [Int](repeating: 0, count: 8)
    private var folderCountsByMask = [Int](repeating: 0, count: 8)
    private var cachedTotalUncompressed: UInt64 = 0
    /// Tăng mỗi lần thay chỉ mục; được theo dõi nên giao diện vẽ lại khi chỉ mục đổi.
    private(set) var indexGeneration = 0

    // MARK: - Bộ nhớ kết quả hiển thị (một lần vẽ có thể đọc nhiều lần)

    private struct VisibleKey: Equatable {
        let generation: Int, path: String, query: String
        let kind: SearchKindFilter, size: SearchSizeFilter, date: SearchDateFilter, scope: ArchiveSearchScope
        let hidden: Bool, mac: Bool, office: Bool, accent: Bool, content: Int
    }
    @ObservationIgnored private var visibleCache: (key: VisibleKey, entries: [ArchiveEntry])?
    @ObservationIgnored private var sortedCache: (key: VisibleKey, order: [KeyPathComparator<ArchiveEntry>], entries: [ArchiveEntry])?
    @ObservationIgnored private var childrenCache: [String: [ArchiveEntry]] = [:]
    @ObservationIgnored private var childrenCacheKey = ""
    /// Bộ nhớ dùng chung cho tính toán bố cục theo thư mục (ví dụ độ rộng cột).
    @ObservationIgnored var layoutCache: [String: Double] = [:]
    @ObservationIgnored private var layoutCacheKey = ""

    // MARK: - Tiến trình giải nén

    /// File đã xong / tổng số (nil = không hiện thanh tiến trình).
    var progressDone: Int?
    var progressTotal: Int = 0
    var workCancellation = WorkCancellation()
    var cancelRequested = false { didSet { if cancelRequested { workCancellation.cancel() } } }
    var lastOperationReport: OperationReport?
    var sourceSHA256: String?

    private var openGeneration = 0

    var isArchiveOpen: Bool { archiveURL != nil }

    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Ẩn file/thư mục có tên bắt đầu bằng "." (gồm cả file `._` của macOS).
    func isVisible(_ entry: ArchiveEntry) -> Bool { isVisible(mask: entry.visibilityMask) }
    private func isVisiblePath(_ path: String) -> Bool { isVisible(mask: ArchiveEntry.mask(for: path)) }
    private func isVisible(mask: UInt8) -> Bool {
        Self.isVisible(mask: mask, hidden: showHiddenFiles, mac: hideMacMetadata, office: hideOfficeTemporary)
    }
    nonisolated static func isVisible(mask: UInt8, hidden: Bool, mac: Bool, office: Bool) -> Bool {
        if !hidden && mask & ArchiveEntry.dotHidden != 0 { return false }
        if mac && mask & ArchiveEntry.macMetadata != 0 { return false }
        if office && mask & ArchiveEntry.officeTemporary != 0 { return false }
        return true
    }
    func isVisibleDir(_ path: String) -> Bool { isVisiblePath(path) }

    // MARK: - Folder structure (đọc từ index)

    /// Mọi đường dẫn thư mục (kể cả suy ra từ path của file).
    var directoryPaths: Set<String> { cachedDirectoryPaths }

    /// Cây dựng sẵn cùng chỉ mục ở nền, dùng lại khi giao diện cập nhật.
    var folderTree: [FolderNode] {
        let key="\(showHiddenFiles)|\(hideMacMetadata)|\(hideOfficeTemporary)"
        if let cached=displayedTree,cached.0 == key { return cached.1 }
        func visible(_ nodes:[FolderNode])->[FolderNode] { nodes.compactMap { n in
            guard isVisibleDir(n.id) else { return nil }; return FolderNode(id:n.id,name:n.name,children:visible(n.children))
        } }
        let result=visible(showHiddenFiles ? cachedFolderTree : cachedVisibleFolderTree)
        displayedTree=(key,result)
        return result
    }

    /// Breadcrumb từ gốc tới thư mục hiện tại.
    var breadcrumbs: [(name: String, path: String)] {
        var crumbs: [(String, String)] = []
        var acc = ""
        for comp in currentPath.split(separator: "/").map(String.init) {
            acc = acc.isEmpty ? comp : acc + "/" + comp
            crumbs.append((comp, acc))
        }
        return crumbs
    }

    /// Entry cho 1 thư mục (thật hoặc suy ra) — O(1).
    func directoryEntry(for path: String) -> ArchiveEntry? {
        dirEntryMap[path]
    }

    /// Các mục con trực tiếp của 1 thư mục — O(1) nhờ index.
    func children(of dirPath: String) -> [ArchiveEntry] {
        let key = "\(indexGeneration)|\(showHiddenFiles)|\(hideMacMetadata)|\(hideOfficeTemporary)"
        if key != childrenCacheKey { childrenCache = [:]; childrenCacheKey = key }
        if let cached = childrenCache[dirPath] { return cached }
        let list = (childrenIndex[dirPath] ?? []).filter { isVisible($0) }
        childrenCache[dirPath] = list
        return list
    }

    /// Giá trị bố cục nhớ theo khóa; tự xóa khi chỉ mục hoặc bộ lọc hiển thị đổi.
    func cachedLayoutValue(_ key: String, compute: () -> Double) -> Double {
        let scope = "\(indexGeneration)|\(showHiddenFiles)|\(hideMacMetadata)|\(hideOfficeTemporary)"
        if scope != layoutCacheKey { layoutCache = [:]; layoutCacheKey = scope }
        if let value = layoutCache[key] { return value }
        let value = compute()
        layoutCache[key] = value
        return value
    }

    private var visibleKey: VisibleKey {
        VisibleKey(generation: indexGeneration, path: currentPath, query: searchText,
                   kind: searchKind, size: searchSize, date: searchDate, scope: searchScope,
                   hidden: showHiddenFiles, mac: hideMacMetadata, office: hideOfficeTemporary,
                   accent: accentInsensitiveSearch, content: contentMatchesVersion)
    }

    /// Danh sách hiển thị: khi search thì tìm toàn cục (+lọc loại/dung lượng/nội dung), theo thứ tự trong tệp nén.
    /// Nhớ theo mọi điều kiện ảnh hưởng: chọn hàng hay vẽ lại không lọc lại.
    /// Giao diện dùng `presentedEntries` (tìm ở nền); thuộc tính này giữ cho lệnh và kiểm thử cần kết quả ngay.
    var visibleEntries: [ArchiveEntry] {
        let key = visibleKey
        if let cached = visibleCache, cached.key == key { return cached.entries }
        let result: [ArchiveEntry]
        if isSearching {
            result = Self.filter(snapshot: searchSnapshot(), request: searchRequest(order: []))
        } else {
            result = children(of: currentPath)
        }
        visibleCache = (key, result)
        return result
    }

    // MARK: - Tìm theo tên ở nền

    /// Mọi điều kiện quyết định kết quả tìm; đổi bất kỳ điều kiện nào thì tìm lại.
    struct SearchRequest: Equatable, Sendable {
        let generation: Int, query: String, scopePath: String?
        let kind: SearchKindFilter, size: SearchSizeFilter, date: SearchDateFilter
        let hidden: Bool, mac: Bool, office: Bool, accent: Bool, content: Int
        let order: [KeyPathComparator<ArchiveEntry>]
    }

    /// Dữ liệu bất biến cho lượt tìm ở nền (copy-on-write, không chép mảng).
    struct SearchSnapshot: Sendable {
        let entries: [ArchiveEntry]
        let folded: [String]
        let contentMatches: Set<String>
        /// Mọi thư mục (thật và suy ra từ đường dẫn tệp) cho loại "Thư mục".
        var directories: [ArchiveEntry] = []
    }

    /// Kết quả tìm gần nhất đã sắp xếp theo cột; giữ hiển thị trong lúc lượt tìm mới đang chạy.
    private(set) var searchResults: (request: SearchRequest, entries: [ArchiveEntry])?
    /// Đang lọc tên ở nền (chỉ báo nhỏ, không khóa giao diện).
    private(set) var isFilteringNames = false

    func searchRequest(order: [KeyPathComparator<ArchiveEntry>]) -> SearchRequest {
        SearchRequest(generation: indexGeneration, query: searchText.trimmingCharacters(in: .whitespaces),
                      scopePath: searchScope == .folder && !currentPath.isEmpty ? currentPath : nil,
                      kind: searchKind, size: searchSize, date: searchDate,
                      hidden: showHiddenFiles, mac: hideMacMetadata, office: hideOfficeTemporary,
                      accent: accentInsensitiveSearch, content: contentMatchesVersion, order: order)
    }

    private func searchSnapshot() -> SearchSnapshot {
        SearchSnapshot(entries: allEntries, folded: foldedPaths, contentMatches: contentMatches,
                       directories: searchKind == .folder ? Array(dirEntryMap.values) : [])
    }

    /// Lọc tuần tự trên mảng thẳng hàng; kiểm tra hủy theo lô.
    nonisolated static func filter(snapshot: SearchSnapshot, request: SearchRequest,
                                   cancellation: WorkCancellation? = nil) -> [ArchiveEntry] {
        let query = request.accent ? foldVietnamese(request.query) : request.query.lowercased()
        let prefix = request.scopePath.map { $0 + "/" }
        let aligned = snapshot.folded.count == snapshot.entries.count
        var result: [ArchiveEntry] = []
        // Thư mục: so theo tên của chính thư mục (thư mục con của thư mục khớp không bị kéo theo).
        if request.kind == .folder {
            for (index, d) in snapshot.directories.enumerated() {
                if index & 4095 == 0, cancellation?.isCancelled == true { return [] }
                guard isVisible(mask: d.visibilityMask, hidden: request.hidden, mac: request.mac, office: request.office),
                      prefix.map({ d.path.hasPrefix($0) }) ?? true, request.date.matches(d.modifiedDate)
                else { continue }
                let name = request.accent ? foldVietnamese(d.name) : d.name.lowercased()
                if request.accent ? foldedContains(name, query) : name.contains(query) { result.append(d) }
            }
            return ArchiveEntry.finderSorted(result, by: \.path)
        }
        for (index, e) in snapshot.entries.enumerated() {
            if index & 4095 == 0, cancellation?.isCancelled == true { return [] }
            // Các loại khác "Thư mục" chỉ tìm tệp.
            guard !e.isDirectory,
                  isVisible(mask: e.visibilityMask, hidden: request.hidden, mac: request.mac, office: request.office),
                  prefix.map({ e.path.hasPrefix($0) }) ?? true,
                  request.kind.matches(e), request.size.matches(size: e.size),
                  request.date.matches(e.modifiedDate) else { continue }
            let haystack = request.accent ? (aligned ? snapshot.folded[index] : foldVietnamese(e.path)) : e.path.lowercased()
            if (request.accent ? foldedContains(haystack, query) : haystack.contains(query)) || snapshot.contentMatches.contains(e.id) { result.append(e) }
        }
        return result
    }

    /// Kết quả đang hiển thị: khi tìm là kết quả nền gần nhất (có thể của từ khóa trước trong lúc chờ),
    /// khi duyệt là nội dung thư mục theo cột sắp xếp.
    func presentedEntries(sortedBy order: [KeyPathComparator<ArchiveEntry>]) -> [ArchiveEntry] {
        isSearching ? (searchResults?.entries ?? []) : displayedEntries(sortedBy: order)
    }

    /// Mã các mục đang hiển thị (Chọn tất cả).
    var presentedIDs: Set<String> {
        Set((isSearching ? (searchResults?.entries ?? []) : children(of: currentPath)).map(\.id))
    }

    /// Chạy từ `.task(id:)` của giao diện: debounce, lọc và sắp xếp ở nền; task bị hủy khi điều kiện đổi.
    @MainActor func refreshSearchResults(_ request: SearchRequest?) async {
        guard let request, !request.query.isEmpty else {
            searchResults = nil
            isFilteringNames = false
            return
        }
        if searchResults?.request == request { isFilteringNames = false; return }
        isFilteringNames = true
        // Gõ liên tục: chỉ lượt cuối được chạy.
        try? await Task.sleep(nanoseconds: 120_000_000)
        guard !Task.isCancelled else { return }
        let snapshot = searchSnapshot()
        let cancellation = WorkCancellation()
        let entries = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { () -> [ArchiveEntry]? in
                let found = Self.filter(snapshot: snapshot, request: request, cancellation: cancellation)
                guard !cancellation.isCancelled else { return nil }
                return Self.sorted(found, by: request.order)
            }.value
        } onCancel: {
            cancellation.cancel()
        }
        guard !Task.isCancelled, let entries else { return }
        searchResults = (request, entries)
        isFilteringNames = false
    }

    /// Danh sách hiển thị theo thứ tự cột của bảng; nhớ kết quả sắp xếp.
    func displayedEntries(sortedBy order: [KeyPathComparator<ArchiveEntry>]) -> [ArchiveEntry] {
        let list = visibleEntries
        guard let first = order.first else { return list }
        let isDefault = first.keyPath == \ArchiveEntry.name && first.order == .forward
            && order.count == 1 && !isSearching
        if isDefault { return list }
        let key = visibleKey
        if let cached = sortedCache, cached.key == key, cached.order == order { return cached.entries }
        let sorted = Self.sorted(list, by: order)
        sortedCache = (key, order, sorted)
        return sorted
    }

    /// Số liệu lựa chọn (nil = cả tệp nén), cùng kết quả với `ExtractionPlan.expandedEntries`
    /// nhưng đọc từ tổng hợp tính sẵn: O(số mục chọn × độ sâu), dùng được ngay trong giao diện.
    func selectionStats(_ selectedPaths: Set<String>?) -> SelectionStats {
        Self.selectionStats(selectedPaths, stats: directoryStatsMap, entries: entryMap, directories: dirEntryMap)
    }

    nonisolated static func selectionStats(_ selectedPaths: Set<String>?, stats: [String: DirectoryStats],
                                           entries: [String: ArchiveEntry],
                                           directories: [String: ArchiveEntry]) -> SelectionStats {
        func parent(_ path: String) -> String {
            if let known = directories[path] ?? entries[path] { return known.parentPath }
            let p = (path as NSString).deletingLastPathComponent
            return p == "." ? "" : p
        }
        guard let selectedPaths else {
            let root = stats[""] ?? DirectoryStats()
            return SelectionStats(files: root.files, directories: root.directories, bytes: root.bytes)
        }
        var result = SelectionStats()
        var ancestors = Set<String>()
        func add(_ bytes: UInt64) {
            let sum = result.bytes.addingReportingOverflow(bytes)
            result.bytes = sum.overflow ? .max : sum.partialValue
        }
        for path in selectedPaths {
            // Đã nằm trong một thư mục được chọn khác: tính ở đó.
            var cursor = parent(path), covered = false
            while !cursor.isEmpty {
                if selectedPaths.contains(cursor) { covered = true; break }
                cursor = parent(cursor)
            }
            if covered { continue }
            if let sub = stats[path] {
                result.files += sub.files
                result.directories += sub.directories
                add(sub.bytes)
                if let entry = entries[path], !entry.isDirectory { result.files += 1; add(entry.size) }
                else { result.directories += 1 }
            } else if let entry = entries[path] {
                if entry.isDirectory { result.directories += 1 } else { result.files += 1; add(entry.size) }
            } else {
                continue
            }
            var ancestor = parent(path)
            while !ancestor.isEmpty, ancestors.insert(ancestor).inserted { ancestor = parent(ancestor) }
        }
        result.directories += ancestors.count
        return result
    }

    func isWithinSearchScope(_ entry: ArchiveEntry) -> Bool {
        searchScope == .all || currentPath.isEmpty || entry.path.hasPrefix(currentPath + "/")
    }

    var totalUncompressed: UInt64 { cachedTotalUncompressed }

    /// Số tệp/thư mục đang hiển thị theo cả ba bộ lọc (tệp ẩn, metadata macOS, tệp tạm Office),
    /// cùng quy tắc với cây và danh sách.
    var fileCount: Int { visibleCount(fileCountsByMask) }
    var folderCount: Int { visibleCount(folderCountsByMask) }

    private func visibleCount(_ buckets: [Int]) -> Int {
        buckets.indices.reduce(0) { $0 + (isVisible(mask: UInt8($1)) ? buckets[$1] : 0) }
    }

    func entry(for id: String) -> ArchiveEntry? {
        entryMap[id] ?? dirEntryMap[id]
    }

    /// Chuẩn bị độc lập với model để không dựng/sắp xếp chỉ mục trên MainActor.
    /// Phần tốn CPU (gộp dấu, sắp xếp từng thư mục) chạy song song trên các nhân.
    static func prepareIndex(from normalized: [ArchiveEntry], cancellation: WorkCancellation? = nil) throws -> ArchiveBrowserIndex {
        let folded = try foldedPaths(for: normalized, cancellation: cancellation)
        var idx: [String: [ArchiveEntry]] = [:]
        var emap: [String: ArchiveEntry] = [:]
        var dirs = Set<String>()
        emap.reserveCapacity(normalized.count)
        var files = 0
        var fileBuckets = [Int](repeating: 0, count: 8)
        var total: UInt64 = 0
        var lastParent: String?
        var bucketParent = ""
        var bucket: [ArchiveEntry] = []
        for (offset, e) in normalized.enumerated() {
            if offset & 1023 == 0 { try cancellation?.check() }
            if !e.isDirectory {
                files += 1
                let sum = total.addingReportingOverflow(e.size)
                total = sum.overflow ? UInt64.max : sum.partialValue
                fileBuckets[Int(e.visibilityMask & 7)] += 1
            }
            // Mục liền nhau trong tệp nén thường chung thư mục cha: so chuỗi rẻ hơn băm lại (tên tiếng Việt).
            if e.isDirectory || e.parentPath != lastParent {
                var parent = e.isDirectory ? e.path : e.parentPath
                while !parent.isEmpty && parent != "." {
                    // Cha đã có nghĩa là các tổ tiên của nó đã được thêm.
                    guard dirs.insert(parent).inserted else { break }
                    parent = ArchiveEntry.parentPath(of: parent)
                }
                if !e.isDirectory { lastParent = e.parentPath }
            }
            // Mục trùng đường dẫn: giữ mục đầu tiên (một lần băm cho trường hợp thường gặp).
            if let first = emap.updateValue(e, forKey: e.path) {
                emap[e.path] = first
                continue
            }
            if e.parentPath != bucketParent {
                if !bucket.isEmpty { idx[bucketParent, default: []].append(contentsOf: bucket) }
                bucket.removeAll(keepingCapacity: true)
                bucketParent = e.parentPath
            }
            bucket.append(e)
        }
        if !bucket.isEmpty { idx[bucketParent, default: []].append(contentsOf: bucket) }
        var dmap: [String: ArchiveEntry] = [:]
        dmap.reserveCapacity(dirs.count)
        for d in dirs {
            try cancellation?.check()
            if let real = emap[d], real.isDirectory {
                dmap[d] = real
            } else {
                let synth = ArchiveEntry(path: d, isDirectory: true, size: 0, compressedSize: 0)
                dmap[d] = synth
                if emap[d] == nil { idx[synth.parentPath, default: []].append(synth) }
            }
        }
        idx = try sortedChildren(idx, cancellation: cancellation)
        var folderBuckets = [Int](repeating: 0, count: 8)
        for directory in dmap.values { folderBuckets[Int(directory.visibilityMask & 7)] += 1 }
        let stats = try directoryStats(children: idx, directories: dmap, cancellation: cancellation)
        // Cây bên trái cùng thứ tự với danh sách: "Hồ sơ 2" trước "Hồ sơ 10".
        var directoryChildren: [String: [String]] = [:]
        for directory in ArchiveEntry.finderSorted(Array(dmap.values)) {
            directoryChildren[directory.parentPath, default: []].append(directory.path)
        }
        func tree(_ parent: String, visibleOnly: Bool) throws -> [FolderNode] {
            try cancellation?.check()
            return try (directoryChildren[parent] ?? []).compactMap { path in
                let name = dmap[path]!.name
                if visibleOnly && name.hasPrefix(".") { return nil }
                return FolderNode(id: path, name: name, children: try tree(path, visibleOnly: visibleOnly))
            }
        }
        return ArchiveBrowserIndex(children: idx, entries: emap, directories: dmap,
            foldedPaths: folded, directoryStats: stats, directoryPaths: dirs, fileCount: files,
            fileCountsByMask: fileBuckets, folderCountsByMask: folderBuckets,
            totalUncompressed: total, folderTree: try tree("", visibleOnly: false),
            visibleFolderTree: try tree("", visibleOnly: true))
    }

    /// Tổng hợp hậu duệ của mọi thư mục (gốc "" là cả tệp nén): đếm trực tiếp theo danh sách con
    /// rồi cộng dồn từ thư mục sâu nhất lên — mỗi thư mục tra bảng vài lần, không lặp theo từng tệp × độ sâu.
    static func directoryStats(children: [String: [ArchiveEntry]], directories: [String: ArchiveEntry],
                               cancellation: WorkCancellation?) throws -> [String: DirectoryStats] {
        func adding(_ a: UInt64, _ b: UInt64) -> UInt64 {
            let sum = a.addingReportingOverflow(b)
            return sum.overflow ? .max : sum.partialValue
        }
        var stats: [String: DirectoryStats] = [:]
        stats.reserveCapacity(directories.count + 1)
        stats[""] = DirectoryStats()
        for path in directories.keys { stats[path] = DirectoryStats() }
        for (parent, list) in children {
            var direct = stats[parent] ?? DirectoryStats()
            for entry in list where !entry.isDirectory {
                direct.files += 1
                direct.bytes = adding(direct.bytes, entry.size)
            }
            stats[parent] = direct
        }
        try cancellation?.check()
        // Mọi thư mục (thật hoặc suy ra), kể cả khi trùng tên với một tệp, được tính là thư mục con.
        let deepestFirst = directories.values.map { ($0, $0.path.utf8.reduce(0) { $1 == UInt8(ascii: "/") ? $0 + 1 : $0 }) }
            .sorted { $0.1 > $1.1 }
        for (directory, _) in deepestFirst {
            let own = stats[directory.path] ?? DirectoryStats()
            var parent = stats[directory.parentPath] ?? DirectoryStats()
            parent.files += own.files
            parent.directories += own.directories + 1
            parent.bytes = adding(parent.bytes, own.bytes)
            stats[directory.parentPath] = parent
        }
        return stats
    }

    /// Số luồng cho phần dựng chỉ mục song song.
    private static var indexWorkers: Int { max(1, min(8, ProcessInfo.processInfo.activeProcessorCount)) }

    /// Gộp dấu đường dẫn của mọi mục, song song theo cụm; kết quả thẳng hàng với `entries`.
    static func foldedPaths(for entries: [ArchiveEntry], cancellation: WorkCancellation?) throws -> [String] {
        let count = entries.count
        guard count >= 4096 else {
            try cancellation?.check()
            return entries.map { foldVietnamese($0.path) }
        }
        var result = [String](repeating: "", count: count)
        let chunk = (count + indexWorkers * 4 - 1) / (indexWorkers * 4)
        let chunks = (count + chunk - 1) / chunk
        result.withUnsafeMutableBufferPointer { output in
            let output = output
            DispatchQueue.concurrentPerform(iterations: chunks) { part in
                guard cancellation?.isCancelled != true else { return }
                for i in part * chunk..<min(count, (part + 1) * chunk) { output[i] = foldVietnamese(entries[i].path) }
            }
        }
        try cancellation?.check()
        return result
    }

    /// Sắp xếp danh sách con của từng thư mục (thư mục trước, tên theo Finder).
    /// Chạy tuần tự: so sánh theo ngôn ngữ dùng chung khóa của hệ thống, chạy song song còn chậm hơn (đã đo).
    static func sortedChildren(_ lists: [String: [ArchiveEntry]], cancellation: WorkCancellation?) throws -> [String: [ArchiveEntry]] {
        var result = lists
        for key in lists.keys {
            try cancellation?.check()
            let list = lists[key]!
            result[key] = ArchiveEntry.finderSorted(list) { a, b in
                list[a].isDirectory == list[b].isDirectory ? nil : list[a].isDirectory
            }
        }
        return result
    }

    /// Sắp xếp kết quả theo cột. Cột Tên dùng thẳng `localizedStandardCompare` (cùng thứ tự với
    /// `KeyPathComparator` cho chuỗi nhưng nhanh hơn nhiều lần); cột khác dùng bộ so sánh của bảng.
    /// Thư mục luôn đứng trước tệp ở mọi cột và mọi chiều sắp xếp (như cây và chế độ Cột).
    nonisolated static func sorted(_ entries: [ArchiveEntry], by order: [KeyPathComparator<ArchiveEntry>]) -> [ArchiveEntry] {
        guard !order.isEmpty else { return entries }
        let folders = entries.filter(\.isDirectory)
        guard !folders.isEmpty, folders.count < entries.count else { return sortedWithinGroup(entries, by: order) }
        return sortedWithinGroup(folders, by: order) + sortedWithinGroup(entries.filter { !$0.isDirectory }, by: order)
    }

    nonisolated private static func sortedWithinGroup(_ entries: [ArchiveEntry], by order: [KeyPathComparator<ArchiveEntry>]) -> [ArchiveEntry] {
        guard let first = order.first else { return entries }
        if order.count == 1, first.keyPath == \ArchiveEntry.name {
            return ArchiveEntry.finderSorted(entries, ascending: first.order == .forward)
        }
        return entries.sorted(using: order)
    }

    private func applyIndex(_ index: ArchiveBrowserIndex) {
        displayedTree=nil
        indexGeneration &+= 1
        childrenIndex = index.children
        entryMap = index.entries
        dirEntryMap = index.directories
        foldedPaths = index.foldedPaths
        directoryStatsMap = index.directoryStats
        cachedDirectoryPaths = index.directoryPaths
        fileCountsByMask = index.fileCountsByMask
        folderCountsByMask = index.folderCountsByMask
        cachedTotalUncompressed = index.totalUncompressed
        cachedFolderTree = index.folderTree
        cachedVisibleFolderTree = index.visibleFolderTree
    }

    private func clearIndex() {
        displayedTree=nil
        indexGeneration &+= 1
        childrenIndex = [:]
        entryMap = [:]
        dirEntryMap = [:]
        foldedPaths = []
        directoryStatsMap = [:]
        searchResults = nil
        cachedDirectoryPaths = []
        cachedFolderTree = []
        cachedVisibleFolderTree = []
        fileCountsByMask = [Int](repeating: 0, count: 8)
        folderCountsByMask = [Int](repeating: 0, count: 8)
        cachedTotalUncompressed = 0
    }

    // MARK: - Open (bất đồng bộ + cache)

    private var loadTask: Task<Void, Never>?
    private var openCancellation = WorkCancellation()

    /// Mở archive không block UI: reader rẻ được tạo nền, list dùng cache nếu còn hạn.
    func open(url: URL, password pw: String? = nil, restorePath: String? = nil) {
        loadTask?.cancel()
        openCancellation.cancel()
        let openingCancellation = WorkCancellation()
        openCancellation = openingCancellation
        openGeneration += 1
        let gen = openGeneration
        isLoading = true
        isOpeningArchive = true
        errorMessage = nil
        contentTask?.cancel()
        contentMatches = []
        contentSnippets = [:]
        authPendingURL = url
        loadTask = Task {
            do {
                // Reader, danh mục, chuẩn hóa và cây/chỉ mục đều chạy trong nền.
                let loaded = try await Task.detached(priority: .userInitiated) {
                    let reader = try makeArchiveReader(for: url, password: pw)
                    try openingCancellation.check()
                    let hit: ArchiveOpenCache.Hit
                    if let cached = ArchiveOpenCache.lookup(url: url) {
                        hit = cached
                    } else {
                        // Chỉ dùng cache nếu metadata nguồn ổn định suốt lần đọc.
                        let key = ArchiveOpenCache.key(url: url)
                        let entries = Self.normalize(try reader.listEntries())
                        try openingCancellation.check()
                        let index = try Self.prepareIndex(from: entries, cancellation: openingCancellation)
                        hit = ArchiveOpenCache.Hit(entries: entries, format: ArchiveFormat(url: url), index: index)
                        if let key, ArchiveOpenCache.key(url: url) == key {
                            ArchiveOpenCache.store(url: url, hit: hit, expectedKey: key)
                        }
                    }
                    try openingCancellation.check()
                    return (reader, hit)
                }.value
                if Task.isCancelled { return }
                await MainActor.run {
                    guard gen == self.openGeneration else { return }
                    self.applyLoaded(url: url, password: pw, entries: loaded.1.entries,
                                     index: loaded.1.index, format: loaded.1.format, reader: loaded.0,
                                     restorePath: restorePath)
                }
            } catch {
                await MainActor.run {
                    guard gen == self.openGeneration else { return }
                    self.applyFailure(url: url, password: pw, error: error)
                }
            }
        }
    }

    /// Chuẩn hoá path (bỏ "/" cuối thư mục zip, "./" đầu) + lọc rác. Giữ thứ tự trong tệp nén:
    /// cây và từng thư mục được sắp xếp khi dựng chỉ mục, kết quả tìm sắp theo cột hiển thị —
    /// sắp xếp cả danh mục ở đây chỉ tốn thời gian mở (khoảng 1,7 giây với 100.000 mục).
    static func normalize(_ entries: [ArchiveEntry]) -> [ArchiveEntry] {
        entries.compactMap { e -> ArchiveEntry? in
            var path = e.path
            var changed = false
            if e.isDirectory, path.utf8.last == UInt8(ascii: "/") { path.removeLast(); changed = true }
            if path.utf8.starts(with: "./".utf8) { path.removeFirst(2); changed = true }
            guard !path.isEmpty, !path.utf8.contains(0), path != "." else { return nil }
            guard changed else { return e }
            var copy = e
            copy.path = path
            return copy
        }
    }

    /// Đang đọc danh mục để mở tệp (khác với `isLoading` do thao tác khác như xuất báo cáo bật).
    private(set) var isOpeningArchive = false

    /// Hủy lượt mở đang chạy; tab giữ nguyên nội dung trước đó (nếu có).
    @MainActor func cancelOpen() {
        guard isOpeningArchive else { return }
        loadTask?.cancel()
        openCancellation.cancel()
        openGeneration += 1
        isLoading = false
        isOpeningArchive = false
        authPendingURL = nil
    }

    private func applyLoaded(url: URL, password pw: String?, entries: [ArchiveEntry],
                             index: ArchiveBrowserIndex, format: ArchiveFormat?, reader: (any ArchiveReader)?,
                             restorePath: String?) {
        isLoading = false
        isOpeningArchive = false
        if let reader { self.reader = reader }
        self.allEntries = entries
        applyIndex(index)
        self.archiveURL = url
        self.archiveName = url.lastPathComponent
        self.archiveModifiedTime = ((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSince1970) ?? 0
        self.format = format
        self.password = pw
        self.needsPassword = false
        self.passwordRejected = false
        self.authPendingURL = nil
        self.currentPath = restorePath ?? ""
        self.searchText = ""
        self.searchKind = .all
        self.searchSize = .all
        self.searchDate = .all
        self.selection = []
        self.cacheDir = nil
        discardContentCache()
        self.previewEpoch += 1
        self.sourceSHA256 = nil
        self.lastOperationReport = nil
        Workspace.recordRecent(url)
        onLoaded?()
    }

    private func applyFailure(url: URL, password pw: String?, error: Error) {
        isLoading = false
        isOpeningArchive = false
        if let e = error as? ArchiveReaderError, case .authRequired = e {
            self.needsPassword = true
            self.passwordRejected = (pw != nil && !pw!.isEmpty)
            self.errorMessage = nil
        } else if error is CancellationError {
            // Bị thay thế bởi lần mở mới hơn — im lặng.
        } else {
            self.errorMessage = error.localizedDescription
        }
        self.reader = nil
        self.allEntries = []
        clearIndex()
        self.archiveURL = nil
    }

    /// Nhập mật khẩu từ sheet → mở lại archive.
    func retryWithPassword(_ pw: String) {
        passwordRejected = false
        guard let url = archiveURL ?? authPendingURL else {
            needsPassword = false
            return
        }
        open(url: url, password: pw)
    }

    func cancelPassword() {
        needsPassword = false
        passwordRejected = false
    }

    /// Đọc lại nguồn từ đĩa, giữ thư mục đang xem.
    func refresh() {
        guard let url = archiveURL else { return }
        // Bỏ cache ngay cả khi phần mềm ngoài giữ nguyên ngày sửa/độ dài.
        ArchiveOpenCache.invalidate(url: url)
        open(url: url, password: password, restorePath: currentPath)
    }

    func navigate(to path: String) {
        currentPath = path
        selection = []
    }

    // MARK: - Tìm trong nội dung file

    /// Quét nội dung các file text trong nền:
    /// debounce 0.3s, giải nén 1 lần duy nhất, quét song song theo cụm,
    /// giới hạn ngân sách (số file + tổng bytes) để không treo với archive lớn.
    func runContentSearch(query rawQuery: String) {
        contentTask?.cancel()
        let query = rawQuery.trimmingCharacters(in: .whitespaces)
        guard searchInContent, !query.isEmpty, let reader = readerSnapshot() else {
            contentMatches = []
            contentSnippets = [:]
            contentTruncated = false
            isContentSearching = false
            return
        }
        let maxBytes = UInt64(
            (UserDefaults.standard.object(forKey: "maxTextPreviewMB") as? Double ?? 2) * 1024 * 1024)
        isContentSearching = true
        contentCancellation.cancel()
        let cancellation = WorkCancellation()
        contentCancellation = cancellation
        let cacheDir = contentSearchDirectory()
        let entries = allEntries
        let scopePrefix = searchScope == .folder && !currentPath.isEmpty ? currentPath + "/" : nil
        let accent = accentInsensitiveSearch
        contentTask = Task {
            // Debounce: đợi user ngừng gõ 0.3s (tự hủy khi query đổi); chưa lọc gì trước khi hết chờ.
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            let (candidates, truncated) = await Task.detached(priority: .userInitiated) {
                Self.contentCandidates(entries, scopePrefix: scopePrefix, maxBytes: maxBytes)
            }.value
            if Task.isCancelled { return }
            let scanned = await Self.scanContentBatched(
                reader: reader, candidates: candidates, query: query, accentInsensitive: accent,
                cacheDir: cacheDir, cancellation: cancellation)
            await MainActor.run {
                guard !Task.isCancelled, !cancellation.isCancelled else { return }
                self.contentMatches = scanned.matches
                self.contentSnippets = scanned.snippets
                self.contentTruncated = truncated
                if scanned.hitAuth { self.flagAuth() }
                self.isContentSearching = false
            }
        }
    }

    /// Tệp văn bản được quét, trong ngân sách 3000 tệp / 200 MB; `truncated` khi còn tệp hợp lệ bị bỏ.
    nonisolated static func contentCandidates(_ entries: [ArchiveEntry], scopePrefix: String?, maxBytes: UInt64)
        -> (candidates: [ArchiveEntry], truncated: Bool) {
        var budget = UInt64(200 * 1024 * 1024)
        var kept: [ArchiveEntry] = []
        var eligible = 0
        for e in entries where !e.isDirectory && e.isPreviewableAsText && e.size > 0 && e.size <= maxBytes
            && (scopePrefix.map { e.path.hasPrefix($0) } ?? true) {
            eligible += 1
            if kept.count >= 3000 || e.size > budget { continue }
            budget -= e.size
            kept.append(e)
        }
        return (kept, kept.count < eligible)
    }

    private func contentSearchDirectory() -> URL? {
        if let dir = contentCacheDir, FileManager.default.fileExists(atPath: dir.path) { return dir }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VieZip-search-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return nil }
        contentCacheDir = dir
        return dir
    }

    /// Đóng tab: xóa tệp tạm của tab ở nền; giữ thư mục còn tài liệu đang mở bằng ứng dụng khác.
    func discardTemporaryFiles() {
        discardContentCache()
        guard let dir = cacheDir else { return }
        cacheDir = nil
        Task.detached(priority: .background) {
            guard !TemporaryDocumentLease.isProtected(dir, ignoringCurrentProcess: true) else { return }
            try? FileManager.default.removeItem(at: dir)
        }
    }

    private func discardContentCache() {
        contentTask?.cancel()
        contentCancellation.cancel()
        guard let dir = contentCacheDir else { return }
        contentCacheDir = nil
        Task.detached(priority: .background) { try? FileManager.default.removeItem(at: dir) }
    }

    /// Chỉ giải nén các tệp văn bản cần quét, trong một lượt đọc archive.
    /// Có `cacheDir` thì giữ tệp đã giải nén để từ khóa sau chỉ quét lại, không giải nén lại.
    /// Trả về (matches, snippets, có gặp file đòi mật khẩu).
    nonisolated static func scanContentBatched(reader: any ArchiveReader,
                                               candidates: [ArchiveEntry],
                                               query: String, accentInsensitive: Bool = true,
                                               cacheDir: URL? = nil,
                                               cancellation: WorkCancellation = WorkCancellation()) async
        -> (matches: Set<String>, snippets: [String: String], hitAuth: Bool) {
        let fm = FileManager.default
        let base = cacheDir ?? fm.temporaryDirectory
            .appendingPathComponent("VieZip-search-\(UUID().uuidString)", isDirectory: true)
        let filesDir = base.appendingPathComponent("files", isDirectory: true)
        let staging = base.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: filesDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            return ([], [:], false)
        }
        defer {
            try? fm.removeItem(at: staging)
            if cacheDir == nil { try? fm.removeItem(at: base) }
        }
        func cached(_ entry: ArchiveEntry) -> URL { filesDir.appendingPathComponent(entry.path) }
        // Chỉ chuyển vào cache khi tệp đã ghi xong, nên tệp có mặt luôn đầy đủ.
        func commit(_ entry: ArchiveEntry, _ produced: URL) {
            let target = cached(entry)
            guard !fm.fileExists(atPath: target.path) else { return }
            try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.moveItem(at: produced, to: target)
        }
        let missing = candidates.filter { (try? ExtractionPlan.validate($0.path)) != nil && !fm.fileExists(atPath: cached($0).path) }
        /// Lượt chung lỗi (ví dụ một mục hỏng): thử riêng từng tệp còn thiếu.
        func fallback() {
            for entry in missing where !fm.fileExists(atPath: cached(entry).path) {
                if cancellation.isCancelled { return }
                let work = staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
                guard (try? fm.createDirectory(at: work, withIntermediateDirectories: true)) != nil,
                      let produced = try? reader.extract(entry: entry, to: work, cancellation: cancellation) else { continue }
                commit(entry, produced)
            }
        }
        if !missing.isEmpty {
            do {
                try reader.extractBatch(missing, to: staging, cancellation: cancellation,
                                        willExtract: { _ in try cancellation.check() },
                                        didExtract: { entry, produced in commit(entry, produced) })
            } catch is CancellationError {
                return ([], [:], false)
            } catch let e as ArchiveReaderError {
                if case .authRequired = e { return ([], [:], true) }
                fallback()
            } catch {
                fallback()
            }
        }
        if cancellation.isCancelled { return ([], [:], false) }
        let foldedQuery = accentInsensitive ? foldVietnamese(query) : query.lowercased()
        var matches = Set<String>()
        var snippets = [String: String]()
        // Luôn giữ tối đa 8 tệp đang quét: tệp chậm không giữ chân cả cụm.
        await withTaskGroup(of: (String, String)?.self) { group in
            var pending = candidates.makeIterator()
            func addNext() -> Bool {
                guard !Task.isCancelled, !cancellation.isCancelled, let entry = pending.next() else { return false }
                let url = cached(entry)
                group.addTask {
                    await Self.scanFile(at: url, id: entry.id, foldedQuery: foldedQuery, accentInsensitive: accentInsensitive)
                }
                return true
            }
            for _ in 0..<8 where !addNext() { break }
            while let hit = await group.next() {
                if let (id, snip) = hit {
                    matches.insert(id)
                    snippets[id] = snip
                }
                _ = addNext()
            }
        }
        return (matches, snippets, false)
    }

    /// Đọc 1 file đã giải nén, tìm dòng khớp (không dấu). Chạy trong TaskGroup.
    nonisolated static func scanFile(at url: URL, id: String, foldedQuery: String, accentInsensitive:Bool = true) async
        -> (String, String)? {
        // UTF-8 trước (nhanh, như cũ); chỉ khi không phải UTF-8 mới thử mã có BOM/Windows-1258.
        guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? TextDecoding.read(url) else { return nil }
        func matches(_ part: String) -> Bool {
            accentInsensitive ? foldedContains(foldVietnamese(part), foldedQuery) : part.lowercased().contains(foldedQuery)
        }
        // Phần lớn tệp không khớp: loại bằng một lượt trên cả tệp, chỉ tách dòng khi có kết quả.
        guard matches(text), let line = text.components(separatedBy: .newlines).first(where: matches) else { return nil }
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.count > 120 { s = String(s.prefix(120)) + "…" }
        return (id, s)
    }

    /// Gộp dấu tiếng Việt về ASCII (quyet dinh ~ Quyết định).
    /// `.diacriticInsensitive` của Apple không xử lý được nguyên âm đôi dấu VN.
    /// Dùng bảng map 1-pass (nhanh) thay vì replacingOccurrences nhiều lần.
    private static let foldMap: [Character: Character] = {
        var m: [Character: Character] = [:]
        let table: [(Character, String)] = [
            ("a", "àáạảãâầấậẩẫăằắặẳẵ"),
            ("e", "èéẹẻẽêềếệểễ"),
            ("i", "ìíịỉĩ"),
            ("o", "òóọỏõôồốộổỗơờớợởỡ"),
            ("u", "ùúụủũưừứựửữ"),
            ("y", "ỳýỵỷỹ"),
            ("d", "đ"),
        ]
        for (ascii, chars) in table {
            for ch in chars { m[ch] = ascii }
        }
        return m
    }()

    /// Cùng bảng trên, theo scalar (sau khi gộp NFC): nhanh hơn duyệt từng Character.
    private static let scalarFoldMap: [UInt32: Unicode.Scalar] = {
        var m: [UInt32: Unicode.Scalar] = [:]
        for (ch, ascii) in foldMap {
            let scalars = Array(String(ch).precomposedStringWithCanonicalMapping.unicodeScalars)
            if scalars.count == 1, let target = ascii.unicodeScalars.first { m[scalars[0].value] = target }
        }
        return m
    }()

    /// Bảng thẳng cho Latin, Latin mở rộng và khối dấu tiếng Việt (U+1E00–1EFF): scalar → chữ thường không dấu.
    /// 0 là ký tự cần đi đường đầy đủ (dấu tổ hợp NFD, ký tự đổi thành nhiều scalar, khối chữ khác).
    private static let directFold: [UInt16] = (0..<0x1F00).map { value in
        guard value > 0, value < 0x300 || value >= 0x1E00, let scalar = Unicode.Scalar(UInt32(value)) else { return 0 }
        let folded = foldThroughNormalization(String(scalar)).unicodeScalars
        return folded.count == 1 ? UInt16(exactly: folded.first!.value) ?? 0 : 0
    }

    static func foldVietnamese(_ s: String) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.utf8.count)
        let direct = directFold.withUnsafeBufferPointer { table in
            for scalar in s.unicodeScalars {
                guard scalar.value < 0x1F00 else { return false }
                let folded = table[Int(scalar.value)]
                switch folded {
                case 0: return false
                case ..<0x80: bytes.append(UInt8(folded))
                case ..<0x800: bytes.append(0xC0 | UInt8(folded >> 6)); bytes.append(0x80 | UInt8(folded & 0x3F))
                default:
                    bytes.append(0xE0 | UInt8(folded >> 12))
                    bytes.append(0x80 | UInt8((folded >> 6) & 0x3F))
                    bytes.append(0x80 | UInt8(folded & 0x3F))
                }
            }
            return true
        }
        return direct ? String(decoding: bytes, as: UTF8.self) : foldThroughNormalization(s)
    }

    /// Tìm chuỗi con theo byte. Chỉ dùng khi cả hai vế đã qua `foldVietnamese` (cùng chuẩn NFC, không dấu).
    static func foldedContains(_ haystack: String, _ query: String) -> Bool {
        var haystack = haystack, query = query
        return haystack.withUTF8 { text in
            query.withUTF8 { key in
                key.isEmpty || (text.count >= key.count && memmem(text.baseAddress!, text.count, key.baseAddress!, key.count) != nil)
            }
        }
    }

    static func foldThroughNormalization(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in s.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
            out.append(scalarFoldMap[scalar.value] ?? scalar)
        }
        return String(out)
    }

    // MARK: - Extract & open

    /// Ghi nhận lỗi auth: bật sheet mật khẩu, trả về error thân thiện.
    func flagAuth() {
        needsPassword = true
        passwordRejected = (password != nil && !password!.isEmpty)
    }

    private func mapAuth(_ error: Error) -> Error {
        if let e = error as? ArchiveReaderError, case .authRequired = e {
            flagAuth()
            return ArchiveReaderError.openFailed(String(localized: "Archive này cần mật khẩu để mở.", bundle:L10n.bundle, locale:L10n.locale))
        }
        return error
    }

    private func ensureCacheDir() throws -> URL {
        if let dir = cacheDir, FileManager.default.fileExists(atPath: dir.path) { return dir }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("VieZip", isDirectory: true)
        let folder = (archiveName as NSString).deletingPathExtension + "-" + UUID().uuidString.prefix(8)
        let dir = base.appendingPathComponent(String(folder), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheDir = dir
        TemporaryDocumentLease.protect(dir,application:Bundle.main.bundleURL)
        return dir
    }

    /// Giải nén 1 entry vào cache, trả về URL file thật trên đĩa (dùng cho preview / mở / kéo-thả).
    func extractedURL(for entry: ArchiveEntry) throws -> URL {
        do {
            try ExtractionPlan.validate(entry.path)
            guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không xem trước liên kết/tệp đặc biệt.", bundle:L10n.bundle, locale:L10n.locale)) }
            guard let reader else { throw ArchiveReaderError.openFailed(String(localized: "Chưa mở archive.", bundle:L10n.bundle, locale:L10n.locale)) }
            let dir = try ensureCacheDir()
            // Cache hit: khớp chính xác trước, rồi tương đương chuẩn Unicode (NFC≈NFD
            // vì unar có thể chuẩn hoá tên file tiếng Việt khi ghi đĩa).
            if let hit = ArchiveFileLocator.existing(relativePath: entry.path, in: dir) {
                return hit
            }
            // Giải nén vào thư mục tạm rồi move vào đúng vị trí cache.
            let staging = dir.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }
            let produced = try reader.extract(entry: entry, to: staging)
            let cached = dir.appendingPathComponent(entry.path)
            try FileManager.default.createDirectory(
                at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: cached.path) {
                try FileManager.default.removeItem(at: cached)
            }
            try FileManager.default.moveItem(at: produced, to: cached)
            return cached
        } catch {
            throw mapAuth(error)
        }
    }

    // MARK: - Background extraction (Sendable snapshots, tránh block MainActor)

    /// Snapshot reader (Sendable) để chạy giải nén trong Task.detached.
    func readerSnapshot() -> (any ArchiveReader)? { reader }

    func prepareCache() throws -> URL { try ensureCacheDir() }

    func newStagingDir() throws -> URL {
        let dir = try ensureCacheDir()
        let staging = dir.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        return staging
    }

    func commitStaging(_ produced: URL, for entry: ArchiveEntry) throws -> URL {
        try ExtractionPlan.validate(entry.path)
        guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không xem trước liên kết.", bundle:L10n.bundle, locale:L10n.locale)) }
        let dir = try ensureCacheDir()
        let cached = dir.appendingPathComponent(entry.path)
        try FileManager.default.createDirectory(
            at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: cached.path) {
            try FileManager.default.removeItem(at: cached)
        }
        try FileManager.default.moveItem(at: produced, to: cached)
        return cached
    }

    /// Tệp đã giải nén sẵn trong bộ nhớ đệm của tab (chỉ kiểm tra đường dẫn chính xác, không quét thư mục).
    func cachedExtractedURL(for entry: ArchiveEntry) -> URL? {
        guard let dir = cacheDir, (try? ExtractionPlan.validate(entry.path)) != nil else { return nil }
        let url = dir.appendingPathComponent(entry.path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else { return nil }
        return url
    }

    func discardStaging(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    /// Như `extractedURL` nhưng tra cache và giải nén ở nền: tệp lớn không làm treo giao diện.
    @MainActor func extractedURLAsync(for entry: ArchiveEntry,
                                      cancellation: WorkCancellation = WorkCancellation()) async throws -> URL {
        do {
            try ExtractionPlan.validate(entry.path)
            guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không xem trước liên kết/tệp đặc biệt.", bundle:L10n.bundle, locale:L10n.locale)) }
            guard let reader else { throw ArchiveReaderError.openFailed(String(localized: "Chưa mở archive.", bundle:L10n.bundle, locale:L10n.locale)) }
            let dir = try ensureCacheDir()
            let path = entry.path
            if let hit = await Task.detached(priority: .userInitiated, operation: {
                ArchiveFileLocator.existing(relativePath: path, in: dir)
            }).value {
                return hit
            }
            let staging = try newStagingDir()
            defer { discardStaging(staging) }
            // Task gọi bị hủy (đổi lựa chọn, ô lưới cuộn khỏi màn hình) thì dừng engine giữa chừng.
            let produced = try await withTaskCancellationHandler {
                try await ExtractionGate.shared.run {
                    try reader.extract(entry: entry, to: staging, cancellation: cancellation)
                }
            } onCancel: {
                cancellation.cancel()
            }
            return try commitStaging(produced, for: entry)
        } catch {
            throw mapAuth(error)
        }
    }

    /// Nội dung tệp cho ảnh thu nhỏ: dùng bản đã giải nén trong cache nếu có, không thì đọc vào RAM
    /// (không ghi nguyên ảnh ra đĩa cho mỗi ô lưới). Qua cùng giới hạn đồng thời với giải nén nền.
    @MainActor func extractedDataAsync(for entry: ArchiveEntry,
                                       cancellation: WorkCancellation = WorkCancellation()) async throws -> Data {
        do {
            try ExtractionPlan.validate(entry.path)
            guard !entry.isLink, !entry.isDirectory else { throw ArchiveReaderError.extractionFailed(String(localized: "Không xem trước liên kết/tệp đặc biệt.", bundle:L10n.bundle, locale:L10n.locale)) }
            if let cached = cachedExtractedURL(for: entry) {
                return try await Task.detached(priority: .userInitiated) { try Data(contentsOf: cached) }.value
            }
            guard let reader else { throw ArchiveReaderError.openFailed(String(localized: "Chưa mở archive.", bundle:L10n.bundle, locale:L10n.locale)) }
            return try await withTaskCancellationHandler {
                try await ExtractionGate.shared.run { try reader.extractData(entry: entry, cancellation: cancellation) }
            } onCancel: {
                cancellation.cancel()
            }
        } catch {
            throw mapAuth(error)
        }
    }

    /// TAR/7Z đọc tuần tự: lấy từng ảnh riêng lẻ phải đọc lại từ đầu tệp nén cho mỗi ô.
    /// Giải nén các ảnh của thư mục đang xem trong một lượt vào cache của tab; ô lưới chờ lượt này.
    @ObservationIgnored private var imagePrefetch: (folder: String, task: Task<Void, Never>)?

    var needsSequentialImagePrefetch: Bool { format == .tarball || format == .sevenZip }

    @MainActor func prefetchImages(in folder: String) async {
        guard needsSequentialImagePrefetch, let reader, let dir = try? prepareCache() else { return }
        var budget: UInt64 = 512 * 1024 * 1024
        var wanted: [ArchiveEntry] = []
        for entry in children(of: folder) where entry.isPreviewableAsImage && !entry.isLink
            && entry.size <= 32 * 1024 * 1024 && cachedExtractedURL(for: entry) == nil {
            guard wanted.count < 400, entry.size <= budget else { break }
            budget -= entry.size
            wanted.append(entry)
        }
        guard wanted.count > 1, let staging = try? newStagingDir() else { return }
        let cancellation = WorkCancellation()
        let task = Task.detached(priority: .userInitiated) {
            defer { try? FileManager.default.removeItem(at: staging) }
            try? reader.extractBatch(wanted, to: staging, cancellation: cancellation,
                                     willExtract: { _ in try cancellation.check() },
                                     didExtract: { entry, produced in Self.commit(produced, entry: entry, cacheDir: dir) })
        }
        imagePrefetch = (folder, task)
        await withTaskCancellationHandler { await task.value } onCancel: { cancellation.cancel() }
        if imagePrefetch?.folder == folder { imagePrefetch = nil }
    }

    /// Ô lưới của TAR/7Z chờ lượt giải nén chung của thư mục (nếu đang chạy) trước khi tự lấy ảnh.
    @MainActor func awaitImagePrefetch(for entry: ArchiveEntry) async {
        guard let running = imagePrefetch, running.folder == entry.parentPath else { return }
        await running.task.value
    }

    /// Chuyển tệp vừa giải nén vào đúng vị trí cache (không ghi đè bản đã có).
    nonisolated static func commit(_ produced: URL, entry: ArchiveEntry, cacheDir: URL) {
        guard (try? ExtractionPlan.validate(entry.path)) != nil else { return }
        let fm = FileManager.default
        let target = cacheDir.appendingPathComponent(entry.path)
        guard !fm.fileExists(atPath: target.path) else { return }
        try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.moveItem(at: produced, to: target)
    }

    /// Mở file bằng app mặc định của macOS. Double-click thư mục = điều hướng vào.
    /// Giải nén chạy nền; thanh trạng thái báo "đang chuẩn bị" thay vì khóa cửa sổ.
    @MainActor func openEntry(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            navigate(to: entry.path)
            return
        }
        preparingFileCount += 1
        Task { @MainActor in
            defer { self.preparingFileCount -= 1 }
            do {
                let url = try await self.extractedURLAsync(for: entry)
                guard BrowserActionPolicy.approveOpening(url) else { return }
                guard let application=NSWorkspace.shared.urlForApplication(toOpen:url) else { throw CocoaError(.fileReadUnsupportedScheme) }
                TemporaryDocumentLease.protect(url, application:application)
                let reportOpenError:@MainActor @Sendable (String)->Void = { [weak self] message in self?.errorMessage=message }
                NSWorkspace.shared.open([url],withApplicationAt:application,configuration:NSWorkspace.OpenConfiguration()) { running, error in
                    if error == nil { TemporaryDocumentLease.update(url,running:running) }
                    if let error { Task { @MainActor in reportOpenError(error.localizedDescription) } }
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func extractAll(to directory: URL) throws {
        do {
            guard let reader else { throw ArchiveReaderError.openFailed(String(localized: "Chưa mở archive.", bundle:L10n.bundle, locale:L10n.locale)) }
            try reader.extractAll(to: directory)
        } catch {
            throw mapAuth(error)
        }
    }

    func clearError() { errorMessage = nil }
}

// MARK: - Helpers

/// Đọc tệp văn bản cho xem trước và tìm trong nội dung: UTF-8, rồi mã có BOM/Foundation tự nhận,
/// rồi Windows-1258 (văn bản tiếng Việt cũ trên Windows). Có byte 0 thì coi là nhị phân.
enum TextDecoding {
    static let windowsVietnamese = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.windowsVietnamese.rawValue)))

    static func read(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) { return text }
        let bom = data.prefix(4)
        if bom.starts(with: [0xFF, 0xFE]) || bom.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16) ?? String(data: data, encoding: .utf32)
        }
        guard !data.contains(0) else { return nil }
        return String(data: data, encoding: windowsVietnamese) ?? String(data: data, encoding: .isoLatin1)
    }
}

/// Giới hạn số lần giải nén nền chạy đồng thời (ví dụ lưới ảnh, mở nhiều tệp, RAR gọi unar).
actor ExtractionGate {
    static let shared = ExtractionGate(limit: 4)
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(limit: Int) { self.limit = limit }

    private func acquire() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }

    func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        await acquire()
        defer { release() }
        // Ô lưới đã cuộn khỏi màn hình hoặc yêu cầu đã bị thay: bỏ, không giải nén nữa.
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated, operation: work).value
    }
}

