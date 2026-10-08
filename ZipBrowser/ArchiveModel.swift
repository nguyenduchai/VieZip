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
    var isLoading = false
    var errorMessage: String?
    /// Hiện file/thư mục ẩn (tên bắt đầu bằng "."). Đồng bộ từ Cài đặt.
    var showHiddenFiles = false

    // MARK: - Mật khẩu

    /// Mật khẩu của phiên mở hiện tại (chỉ giữ trong RAM).
    var password: String?
    /// Tab có sửa đổi archive (xóa/đổi tên/thêm file) — hiện chấm báo, edits đã lưu ngay.
    var isDirty = false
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
    var contentMatches = Set<String>()
    var contentSnippets = [String: String]()
    var isContentSearching = false
    /// true khi archive vượt ngân sách quét (kết quả có thể chưa đủ).
    var contentTruncated = false
    private var contentTask: Task<Void, Never>?

    private var reader: ArchiveReader?
    private var cacheDir: URL?

    // MARK: - Index O(1) (dựng 1 lần khi mở, tra cứu hằng số)

    /// Con trực tiếp của từng thư mục, đã sắp xếp (thư mục trước, tên A→Z).
    private var childrenIndex: [String: [ArchiveEntry]] = [:]
    private var entryMap: [String: ArchiveEntry] = [:]
    private var dirEntryMap: [String: ArchiveEntry] = [:]
    private var cachedDirectoryPaths: Set<String> = []
    /// Path gộp dấu sẵn (tìm kiếm không dấu nhanh, không fold lại mỗi lần gõ).
    private var foldedPathMap: [String: String] = [:]
    private var cachedFileCount = 0
    private var cachedHiddenFileCount = 0
    private var cachedTotalUncompressed: UInt64 = 0

    // MARK: - Tiến trình giải nén

    /// File đã xong / tổng số (nil = không hiện thanh tiến trình).
    var progressDone: Int?
    var progressTotal: Int = 0
    var cancelRequested = false

    private var openGeneration = 0

    var isArchiveOpen: Bool { archiveURL != nil }

    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Ẩn file/thư mục có tên bắt đầu bằng "." (gồm cả file `._` của macOS).
    func isVisible(_ entry: ArchiveEntry) -> Bool {
        showHiddenFiles || !entry.name.hasPrefix(".")
    }

    func isVisibleDir(_ path: String) -> Bool {
        showHiddenFiles || !((path as NSString).lastPathComponent.hasPrefix("."))
    }

    // MARK: - Folder structure (đọc từ index)

    /// Mọi đường dẫn thư mục (kể cả suy ra từ path của file).
    var directoryPaths: Set<String> { cachedDirectoryPaths }

    /// Cây thư mục cho sidebar.
    var folderTree: [FolderNode] {
        var root: [FolderNode] = []
        // path -> index path trong cây
        func insert(path: String, into nodes: inout [FolderNode]) {
            let comps = path.split(separator: "/").map(String.init)
            insert(components: comps, fullPath: "", into: &nodes)
        }
        func insert(components: [String], fullPath: String, into nodes: inout [FolderNode]) {
            guard let first = components.first else { return }
            let current = fullPath.isEmpty ? first : fullPath + "/" + first
            if let idx = nodes.firstIndex(where: { $0.name == first }) {
                insert(components: Array(components.dropFirst()), fullPath: current, into: &nodes[idx].children)
            } else {
                var node = FolderNode(id: current, name: first)
                insert(components: Array(components.dropFirst()), fullPath: current, into: &node.children)
                nodes.append(node)
            }
        }
        for dir in directoryPaths.filter(isVisibleDir).sorted() { insert(path: dir, into: &root) }
        return root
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
        let list = childrenIndex[dirPath] ?? []
        if showHiddenFiles { return list }
        return list.filter { isVisible($0) }
    }

    /// Danh sách hiển thị: khi search thì tìm toàn cục (+lọc loại/dung lượng/nội dung).
    var visibleEntries: [ArchiveEntry] {
        if isSearching {
            let q = searchText.trimmingCharacters(in: .whitespaces)
            let folded = Self.foldVietnamese(q)
            return allEntries
                .filter { e in
                    guard !e.isDirectory, isVisible(e), isWithinSearchScope(e),
                          searchKind.matches(e), searchSize.matches(size: e.size),
                          searchDate.matches(e.modifiedDate) else { return false }
                    if (foldedPathMap[e.id] ?? Self.foldVietnamese(e.path)).contains(folded) { return true }
                    return contentMatches.contains(e.id)
                }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
        return children(of: currentPath)
    }

    func isWithinSearchScope(_ entry: ArchiveEntry) -> Bool {
        searchScope == .all || currentPath.isEmpty || entry.path.hasPrefix(currentPath + "/")
    }

    var totalUncompressed: UInt64 { cachedTotalUncompressed }

    var fileCount: Int {
        showHiddenFiles ? cachedFileCount : cachedFileCount - cachedHiddenFileCount
    }
    var folderCount: Int { directoryPaths.count }

    func entry(for id: String) -> ArchiveEntry? {
        entryMap[id] ?? dirEntryMap[id]
    }

    /// Dựng index 1 lần sau khi mở: con-trực-tiếp từng thư mục (đã sắp xếp),
    /// map tra cứu, tập thư mục, và các con số thống kê.
    private func buildIndex(from normalized: [ArchiveEntry]) {
        var idx: [String: [ArchiveEntry]] = [:]
        var emap: [String: ArchiveEntry] = [:]
        var dirs = Set<String>()
        var seen = Set<String>()
        var fmap: [String: String] = [:]
        var files = 0, hiddenFiles = 0
        var total: UInt64 = 0
        for e in normalized {
            if !e.isDirectory {
                files += 1
                total += e.size
                if e.name.hasPrefix(".") { hiddenFiles += 1 }
            }
            if e.isDirectory {
                dirs.insert(e.path)
            } else {
                var parent = e.parentPath
                while !parent.isEmpty {
                    dirs.insert(parent)
                    parent = (parent as NSString).deletingLastPathComponent
                    if parent == "." { break }
                }
            }
            // Bỏ trùng path (archive lỗi) — giữ entry đầu tiên.
            guard !seen.contains(e.path) else { continue }
            seen.insert(e.path)
            idx[e.parentPath, default: []].append(e)
            if emap[e.id] == nil { emap[e.id] = e }
            fmap[e.id] = Self.foldVietnamese(e.path)
        }
        var dmap: [String: ArchiveEntry] = [:]
        for d in dirs {
            if let real = emap[d], real.isDirectory {
                dmap[d] = real
            } else {
                let synth = ArchiveEntry(path: d, isDirectory: true, size: 0, compressedSize: 0)
                dmap[d] = synth
                let p = (d as NSString).deletingLastPathComponentOrRoot
                if !(idx[p]?.contains(where: { $0.path == d }) ?? false) {
                    idx[p, default: []].append(synth)
                }
            }
        }
        for key in idx.keys {
            idx[key]!.sort {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        childrenIndex = idx
        entryMap = emap
        dirEntryMap = dmap
        foldedPathMap = fmap
        cachedDirectoryPaths = dirs
        cachedFileCount = files
        cachedHiddenFileCount = hiddenFiles
        cachedTotalUncompressed = total
    }

    private func clearIndex() {
        childrenIndex = [:]
        entryMap = [:]
        dirEntryMap = [:]
        foldedPathMap = [:]
        cachedDirectoryPaths = []
        cachedFileCount = 0
        cachedHiddenFileCount = 0
        cachedTotalUncompressed = 0
    }

    // MARK: - Open (bất đồng bộ + cache)

    private var loadTask: Task<Void, Never>?

    /// Mở archive không block UI: reader rẻ được tạo nền, list dùng cache nếu còn hạn.
    func open(url: URL, password pw: String? = nil, restorePath: String? = nil) {
        loadTask?.cancel()
        openGeneration += 1
        let gen = openGeneration
        isLoading = true
        errorMessage = nil
        contentTask?.cancel()
        contentMatches = []
        contentSnippets = [:]
        authPendingURL = url
        loadTask = Task {
            do {
                // BsdtarReader tái dùng thư mục đã giải nén (key theo mtime+size) nên rẻ.
                let reader = try await Task.detached(priority: .userInitiated) {
                    try makeArchiveReader(for: url, password: pw)
                }.value
                if Task.isCancelled { return }
                // Cache memory: bỏ qua bước liệt kê nếu file không đổi.
                let entries: [ArchiveEntry]
                if let hit = ArchiveOpenCache.lookup(url: url) {
                    entries = hit.entries
                } else {
                    let listed = try await Task.detached(priority: .userInitiated) {
                        try reader.listEntries()
                    }.value
                    if Task.isCancelled { return }
                    entries = Self.normalize(listed)
                    ArchiveOpenCache.store(url: url, entries: entries,
                                           format: ArchiveFormat(url: url))
                }
                await MainActor.run {
                    guard gen == self.openGeneration else { return }
                    self.applyLoaded(url: url, password: pw, entries: entries,
                                     format: ArchiveFormat(url: url), reader: reader,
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

    /// Chuẩn hoá path (bỏ "/" cuối thư mục zip, "./" đầu) + lọc rác + sắp xếp.
    static func normalize(_ entries: [ArchiveEntry]) -> [ArchiveEntry] {
        entries.map { e -> ArchiveEntry in
            var copy = e
            if copy.isDirectory, copy.path.hasSuffix("/") {
                copy.path = String(copy.path.dropLast())
            }
            if copy.path.hasPrefix("./") { copy.path = String(copy.path.dropFirst(2)) }
            return copy
        }.filter { !$0.path.isEmpty && !$0.path.contains("\0") && $0.path != "." }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private func applyLoaded(url: URL, password pw: String?, entries: [ArchiveEntry],
                             format: ArchiveFormat?, reader: (any ArchiveReader)?,
                             restorePath: String?) {
        isLoading = false
        if let reader { self.reader = reader }
        self.allEntries = entries
        buildIndex(from: entries)
        self.archiveURL = url
        self.archiveName = url.lastPathComponent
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
        self.previewEpoch += 1
        self.isDirty = false
        Workspace.recordRecent(url)
    }

    private func applyFailure(url: URL, password pw: String?, error: Error) {
        isLoading = false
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

    /// Tải lại danh sách sau khi thêm file vào zip (giữ thư mục đang xem).
    func refresh() {
        guard let url = archiveURL else { return }
        // Thêm file làm đổi mtime → cache key đổi theo, không sợ hit nhầm.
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
        // Ngân sách quét: tối đa 3000 file / 200MB (file đã lọc text + size).
        var candidates = allEntries.filter {
            !$0.isDirectory && isWithinSearchScope($0) && $0.isPreviewableAsText && $0.size > 0 && $0.size <= maxBytes
        }
        var budget = UInt64(200 * 1024 * 1024)
        var kept: [ArchiveEntry] = []
        kept.reserveCapacity(min(candidates.count, 3000))
        for e in candidates {
            if kept.count >= 3000 || e.size > budget { continue }
            budget -= e.size
            kept.append(e)
        }
        candidates = kept
        contentTruncated = candidates.count < allEntries.filter {
            !$0.isDirectory && isWithinSearchScope($0) && $0.isPreviewableAsText && $0.size > 0 && $0.size <= maxBytes
        }.count
        isContentSearching = true
        contentTask = Task {
            // Debounce: đợi user ngừng gõ 0.3s (tự hủy khi query đổi).
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            let scanned = await Self.scanContentBatched(
                reader: reader, candidates: candidates, query: query)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.contentMatches = scanned.matches
                self.contentSnippets = scanned.snippets
                if scanned.hitAuth { self.flagAuth() }
                self.isContentSearching = false
            }
        }
    }

    /// Quét song song theo cụm 8 file (giới hạn FD/scheduler), 1 lần giải nén toàn bộ.
    /// Trả về (matches, snippets, có gặp file đòi mật khẩu).
    nonisolated static func scanContentBatched(reader: any ArchiveReader,
                                               candidates: [ArchiveEntry],
                                               query: String) async
        -> (matches: Set<String>, snippets: [String: String], hitAuth: Bool) {
        // Giải nén 1 lần duy nhất (zip mở archive 1 lần, rar gọi unar 1 lần).
        let tmpBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipBrowser-search-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tmpBase, withIntermediateDirectories: true)
        } catch {
            return ([], [:], false)
        }
        defer { try? FileManager.default.removeItem(at: tmpBase) }
        do {
            try reader.extractAll(to: tmpBase)
        } catch {
            if let e = error as? ArchiveReaderError, case .authRequired = e {
                return ([], [:], true)
            }
            // Lỗi khác: thử từng file như cũ (ví dụ entry lẻ bị hỏng).
            return await scanContentFallback(reader: reader, candidates: candidates,
                                             query: query, tmpBase: tmpBase)
        }
        let foldedQuery = foldVietnamese(query)
        var matches = Set<String>()
        var snippets = [String: String]()
        for chunk in candidates.chunked(into: 8) {
            if Task.isCancelled { break }
            await withTaskGroup(of: (String, String)?.self) { group in
                for entry in chunk {
                    group.addTask {
                        await Self.scanFile(at: tmpBase.appendingPathComponent(entry.path),
                                            id: entry.id, foldedQuery: foldedQuery)
                    }
                }
                for await hit in group {
                    if let (id, snip) = hit {
                        matches.insert(id)
                        snippets[id] = snip
                    }
                }
            }
        }
        return (matches, snippets, false)
    }

    /// Đọc 1 file đã giải nén, tìm dòng khớp (không dấu). Chạy trong TaskGroup.
    nonisolated static func scanFile(at url: URL, id: String, foldedQuery: String) async
        -> (String, String)? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        guard let line = text.components(separatedBy: .newlines).first(where: {
            foldVietnamese($0).contains(foldedQuery)
        }) else { return nil }
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.count > 120 { s = String(s.prefix(120)) + "…" }
        return (id, s)
    }

    /// Dự phòng khi extractAll thất bại: quét từng file riêng lẻ.
    nonisolated static func scanContentFallback(reader: any ArchiveReader,
                                                candidates: [ArchiveEntry],
                                                query: String,
                                                tmpBase: URL) async
        -> (matches: Set<String>, snippets: [String: String], hitAuth: Bool) {
        var matches = Set<String>()
        var snippets = [String: String]()
        let foldedQuery = foldVietnamese(query)
        for chunk in candidates.chunked(into: 8) {
            if Task.isCancelled { break }
            await withTaskGroup(of: (String, String)?.self) { group in
                for entry in chunk {
                    group.addTask {
                        do {
                            let staging = tmpBase.appendingPathComponent(UUID().uuidString,
                                                                         isDirectory: true)
                            try FileManager.default.createDirectory(at: staging,
                                                                    withIntermediateDirectories: true)
                            let produced = try reader.extract(entry: entry, to: staging)
                            return await Self.scanFile(at: produced, id: entry.id,
                                                       foldedQuery: foldedQuery)
                        } catch {
                            return nil
                        }
                    }
                }
                for await hit in group {
                    if let (id, snip) = hit {
                        matches.insert(id)
                        snippets[id] = snip
                    }
                }
            }
        }
        return (matches, snippets, false)
    }

    /// Giữ API cũ cho test harness.
    nonisolated static func scanContent(reader: any ArchiveReader,
                                        candidates: [ArchiveEntry],
                                        query: String) async
        -> (matches: Set<String>, snippets: [String: String], hitAuth: Bool) {
        await scanContentBatched(reader: reader, candidates: candidates, query: query)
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

    static func foldVietnamese(_ s: String) -> String {
        String(s.lowercased().map { foldMap[$0] ?? $0 })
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
            return ArchiveReaderError.openFailed("Archive này cần mật khẩu để mở.")
        }
        return error
    }

    private func ensureCacheDir() throws -> URL {
        if let dir = cacheDir, FileManager.default.fileExists(atPath: dir.path) { return dir }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ZipBrowser", isDirectory: true)
        let folder = (archiveName as NSString).deletingPathExtension + "-" + UUID().uuidString.prefix(8)
        let dir = base.appendingPathComponent(String(folder), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheDir = dir
        return dir
    }

    /// Giải nén 1 entry vào cache, trả về URL file thật trên đĩa (dùng cho preview / mở / kéo-thả).
    func extractedURL(for entry: ArchiveEntry) throws -> URL {
        do {
            guard let reader else { throw ArchiveReaderError.openFailed("Chưa mở archive.") }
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

    func discardStaging(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    /// Mở file bằng app mặc định của macOS. Double-click thư mục = điều hướng vào.
    func openEntry(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            navigate(to: entry.path)
            return
        }
        do {
            let url = try extractedURL(for: entry)
            NSWorkspace.shared.open(url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func extractEntries(_ entries: [ArchiveEntry], to directory: URL) throws {
        do {
            guard let reader else { throw ArchiveReaderError.openFailed("Chưa mở archive.") }
            for e in entries where !e.isDirectory {
                _ = try reader.extract(entry: e, to: directory)
            }
        } catch {
            throw mapAuth(error)
        }
    }

    func extractAll(to directory: URL) throws {
        do {
            guard let reader else { throw ArchiveReaderError.openFailed("Chưa mở archive.") }
            try reader.extractAll(to: directory)
        } catch {
            throw mapAuth(error)
        }
    }

    // MARK: - Tạo mới / thêm file vào ZIP

    /// Tạo file .zip mới từ danh sách file/thư mục, giữ cấu trúc tương đối.
    /// Trả về số mục đã thêm (bỏ qua mục trùng tên).
    @discardableResult
    static func createZip(containing items: [URL], to dest: URL) throws -> Int {
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        let archive = try Archive(url: dest, accessMode: .create)
        var added = 0
        var seen = Set<String>()
        for item in items {
            added += try addItem(item, arcBase: item.lastPathComponent,
                                 rootBase: item.deletingLastPathComponent(),
                                 to: archive, seen: &seen)
        }
        return added
    }

    /// Thêm file/thư mục vào file .zip đang mở, đặt dưới `basePath` ("": gốc).
    /// Trả về (đã thêm, bỏ qua do trùng).
    func addFilesToCurrentZip(_ items: [URL], basePath: String) throws -> (added: Int, skipped: Int) {
        guard let zipURL = archiveURL, format == .zip else {
            throw ArchiveReaderError.openFailed("Chỉ thêm được file vào archive .zip.")
        }
        return try Self.addItems(items, toZip: zipURL, basePath: basePath,
                                 existing: Set(allEntries.map(\.path)))
    }

    /// Lõi thêm file (static, chạy được trong Task.detached).
    static func addItems(_ items: [URL], toZip zipURL: URL, basePath: String,
                         existing: Set<String>) throws -> (added: Int, skipped: Int) {
        let archive = try Archive(url: zipURL, accessMode: .update)
        var added = 0, skipped = 0
        var seen = existing
        for item in items {
            let base = basePath.isEmpty ? item.lastPathComponent : basePath + "/" + item.lastPathComponent
            let before = added
            added += try addItem(item, arcBase: base, rootBase: item.deletingLastPathComponent(),
                                 to: archive, seen: &seen)
            if added == before { skipped += 1 }
        }
        return (added, skipped)
    }

    private static func addItem(_ url: URL, arcBase: String, rootBase: URL,
                                to archive: Archive, seen: inout Set<String>) throws -> Int {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if isDir.boolValue {
            var count = 0
            if !seen.contains(arcBase) {
                try archive.addEntry(with: arcBase, type: .directory, uncompressedSize: Int64(0),
                                     compressionMethod: .none, provider: { _, _ in Data() })
                seen.insert(arcBase)
                count += 1
            }
            let kids = (try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for kid in kids.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                count += try addItem(kid, arcBase: arcBase + "/" + kid.lastPathComponent,
                                     rootBase: rootBase, to: archive, seen: &seen)
            }
            return count
        } else {
            if seen.contains(arcBase) { return 0 }
            try archive.addEntry(with: arcBase, relativeTo: rootBase,
                                 compressionMethod: .deflate)
            seen.insert(arcBase)
            return 1
        }
    }

    // MARK: - Xóa / đổi tên trong ZIP

    /// Xóa các entry (file + thư mục kèm toàn bộ con cháu). Chỉ .zip.
    func deleteEntries(_ entries: [ArchiveEntry]) throws {
        guard let zipURL = archiveURL, format == .zip else {
            throw ArchiveReaderError.openFailed("Chỉ sửa được archive .zip.")
        }
        // Gom mọi path cần xóa (thư mục bao gồm con cháu).
        var targets = Set<String>()
        for e in entries {
            targets.insert(e.path)
            let prefix = e.path + "/"
            for p in allEntries.map(\.path) where p.hasPrefix(prefix) {
                targets.insert(p)
            }
        }
        let archive = try Archive(url: zipURL, accessMode: .update)
        for path in targets {
            if let ze = archive[path] ?? archive[path + "/"] {
                try archive.remove(ze)
            }
        }
        ArchiveOpenCache.invalidate(url: zipURL)
    }

    /// Đổi tên file (giữ nguyên thư mục cha). Chỉ .zip, không áp dụng file mã hóa.
    func renameEntry(_ entry: ArchiveEntry, to newName: String) throws {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("/") else {
            throw ArchiveReaderError.openFailed("Tên file không được rỗng hoặc chứa dấu /.")
        }
        guard !entry.isDirectory else {
            throw ArchiveReaderError.openFailed("Chưa hỗ trợ đổi tên thư mục.")
        }
        guard let zipURL = archiveURL, format == .zip else {
            throw ArchiveReaderError.openFailed("Chỉ sửa được archive .zip.")
        }
        if entry.isEncrypted == true {
            throw ArchiveReaderError.openFailed("Không đổi tên được file đang mã hóa.")
        }
        let newPath = entry.parentPath.isEmpty ? clean : entry.parentPath + "/" + clean
        guard newPath != entry.path else { return }
        if allEntries.contains(where: { $0.path == newPath }) {
            throw ArchiveReaderError.openFailed("Đã tồn tại '\(clean)' trong thư mục này.")
        }
        let archive = try Archive(url: zipURL, accessMode: .update)
        guard let ze = archive[entry.path] else {
            throw ArchiveReaderError.extractionFailed("Không tìm thấy '\(entry.path)' trong archive.")
        }
        // Đọc dữ liệu ra RAM rồi ghi lại tên mới (giữ ngày sửa + nén deflate).
        var data = Data()
        _ = try archive.extract(ze, bufferSize: 64 * 1024, skipCRC32: false,
                                progress: nil) { chunk in data.append(chunk) }
        let modDate = entry.modifiedDate ?? Date()
        try archive.addEntry(with: newPath, type: .file, uncompressedSize: Int64(data.count),
                             modificationDate: modDate, compressionMethod: .deflate,
                             provider: { pos, size in
                                 let start = Int(pos)
                                 let end = min(start + size, data.count)
                                 guard start < end else { return Data() }
                                 return data.subdata(in: start..<end)
                             })
        try archive.remove(ze)
        ArchiveOpenCache.invalidate(url: zipURL)
    }

    func clearError() { errorMessage = nil }
}

// MARK: - Helpers

extension Array {
    /// Chia mảng thành cụm nhỏ (quét song song có giới hạn).
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        var out: [[Element]] = []
        out.reserveCapacity((count + size - 1) / size)
        var i = startIndex
        while i < endIndex {
            let j = index(i, offsetBy: size, limitedBy: endIndex) ?? endIndex
            out.append(Array(self[i..<j]))
            i = j
        }
        return out
    }
}

private extension NSString {
    /// deletingLastPathComponent nhưng trả "" thay vì "." khi ở gốc.
    var deletingLastPathComponentOrRoot: String {
        let p = deletingLastPathComponent
        return p == "." ? "" : p
    }
}
