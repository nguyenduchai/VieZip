import Foundation

enum ExtractionConflictPolicy: String, CaseIterable, Identifiable, Sendable {
    case ask = "Hỏi trước khi thay thế"
    case keepBoth = "Giữ cả hai"
    case skip = "Bỏ qua"
    case replace = "Thay thế tệp"
    var id: Self { self }
}

struct ExtractionOptions: Sendable {
    var selectedPaths: Set<String>?
    var destination: URL
    var createEnclosingFolder: Bool
    var conflictPolicy: ExtractionConflictPolicy
    var reveal: Bool
    var preserveDates: Bool = true
}

struct ExtractionResult: Sendable {
    let destination: URL
    let completed: Int
    let skipped: Int
    let isFullArchive: Bool
    let report: OperationReport
}

struct ExtractionConflict: LocalizedError {
    let paths: [String]
    var errorDescription: String? {
        L10n.format("Đã có %lld mục trùng tên ở thư mục đích. Chọn cách xử lý trước khi giải nén.", paths.count)
    }
}

enum ExtractionPlan {
    /// Chọn một thư mục bao gồm tất cả hậu duệ; bỏ trùng khi chọn cả cha và con.
    /// Tra tổ tiên qua tập hợp: O(số mục × độ sâu), không so từng mục với từng lựa chọn.
    static func expandedEntries(all: [ArchiveEntry], selectedPaths: Set<String>?) -> [ArchiveEntry] {
        var byPath: [String: ArchiveEntry] = [:]
        var selectedWithDescendants = Set<String>()
        func parent(of path: String) -> String { ArchiveEntry.parentPath(of: path) }
        for entry in all {
            if let selectedPaths {
                var included = selectedPaths.contains(entry.path)
                var ancestor = parent(of: entry.path)
                while !ancestor.isEmpty {
                    if selectedPaths.contains(ancestor) {
                        included = true
                        selectedWithDescendants.insert(ancestor)
                    }
                    let next = parent(of: ancestor)
                    if next == ancestor { break }
                    ancestor = next
                }
                guard included else { continue }
            }
            byPath[entry.path] = entry
        }
        // Bao gồm thư mục suy ra từ đường dẫn và thư mục rỗng được chọn.
        for path in selectedPaths ?? [] where byPath[path] == nil && selectedWithDescendants.contains(path) {
            byPath[path] = ArchiveEntry(path: path, isDirectory: true, size: 0, compressedSize: 0)
        }
        for entry in Array(byPath.values) {
            var ancestor = entry.parentPath
            while !ancestor.isEmpty && ancestor != "." {
                if byPath[ancestor] != nil { break } // tổ tiên phía trên đã được thêm cùng lúc
                byPath[ancestor] = ArchiveEntry(path: ancestor, isDirectory: true, size: 0, compressedSize: 0)
                let next = parent(of: ancestor)
                if next == ancestor { break }
                ancestor = next
            }
        }
        let entries = Array(byPath.values)
        let depths = entries.map { $0.path.utf8.split(separator: UInt8(ascii: "/")).count }
        return ArchiveEntry.finderSorted(entries, by: \.path) { a, b in
            if entries[a].isDirectory != entries[b].isDirectory { return entries[a].isDirectory }
            return depths[a] == depths[b] ? nil : depths[a] < depths[b]
        }
    }

    static func validate(_ path: String) throws {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), (!path.hasPrefix("~") || path.hasPrefix("~$")), !path.contains("\0"),
              !components.contains(".."), !components.contains("."), !components.contains("") else {
            throw ArchiveReaderError.extractionFailed(String(localized: "Đường dẫn không an toàn trong tệp nén: \(path)", bundle:L10n.bundle, locale:L10n.locale))
        }
    }
}

/// Engine chỉ ghi vào staging. Quy tắc thư mục đích và xung đột do ứng dụng quyết định.
enum ExtractionService {
    private struct Target: Sendable {
        let entry: ArchiveEntry
        let url: URL
    }

    static func run(reader: any ArchiveReader, archiveURL: URL, allEntries: [ArchiveEntry],
                    options: ExtractionOptions, threads: Int = 1,
                    cancellation: WorkCancellation = WorkCancellation(),
                    cancelled: @escaping @Sendable () async -> Bool,
                    progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> ExtractionResult {
        let entries = ExtractionPlan.expandedEntries(all: allEntries, selectedPaths: options.selectedPaths)
        let fm = FileManager.default
        var destination = options.destination.standardizedFileURL
        if options.createEnclosingFolder { destination = QuickExtractor.outputDirectory(for: archiveURL, in: destination) }
        let root = destination.resolvingSymlinksInPath().standardizedFileURL
        let archiveKey = key(archiveURL.resolvingSymlinksInPath())
        var report = OperationReport(archiveURL: archiveURL,
                                     scope: options.selectedPaths == nil ? "Toàn bộ archive" : "Các mục đã chọn (kèm mục con)",
                                     outcome: "Đang xử lý", destination: root,
                                     items: entries.map { OperationItem(entry: $0, status: "Chưa xử lý") })
        let reportIndex = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($0.element.path, $0.offset) })
        var targets: [Target] = []
        var mapped: [String: URL] = [:]
        var skippedPaths = Set<String>()
        var conflicts: [String] = []
        var reserved = Set<String>()
        var planVerified = Set<String>()
        var done = 0, skipped = 0
        do {
            guard !entries.isEmpty else { throw ArchiveReaderError.extractionFailed(String(localized: "Không có mục nào để giải nén.", bundle:L10n.bundle, locale:L10n.locale)) }
            // Duplicate source paths cannot be represented without losing data.
            let plannedPaths = Set(entries.map(\.path))
            let selectedRaw = allEntries.filter { plannedPaths.contains($0.path) }
            guard Set(selectedRaw.map(\.path)).count == selectedRaw.count else {
                throw ArchiveReaderError.extractionFailed(String(localized: "Archive có nhiều mục cùng đường dẫn. Không giải nén để tránh mất dữ liệu.", bundle:L10n.bundle, locale:L10n.locale))
            }
            for entry in entries {
                try ExtractionPlan.validate(entry.path)
                guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết/tệp đặc biệt: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
            }
            // Build the complete collision plan before changing the destination.
            for (index, entry) in entries.enumerated() {
                if hasSkippedAncestor(entry.path, skippedPaths) {
                    skipped += 1
                    report.items[index].status = "Bỏ qua"
                    report.items[index].detail = "Thư mục cha bị trùng tên và được bỏ qua."
                    continue
                }
                let parent = mapped[entry.parentPath] ?? root
                var target = parent.appendingPathComponent(entry.name, isDirectory: entry.isDirectory)
                try validateTarget(target, root: root, archiveKey: archiveKey, verified: &planVerified)
                var isDir: ObjCBool = false
                let exists = fm.fileExists(atPath: target.path, isDirectory: &isDir)
                let conflict = (exists && !(entry.isDirectory && isDir.boolValue)) || reserved.contains(key(target))
                if conflict {
                    switch options.conflictPolicy {
                    case .ask: conflicts.append(entry.path)
                    case .skip:
                        skipped += 1
                        report.items[index].target = target
                        report.items[index].status = "Bỏ qua"
                        report.items[index].detail = "Trùng tên tại đích."
                        if entry.isDirectory { skippedPaths.insert(entry.path) }
                        continue
                    case .keepBoth: target = availableName(target, reserved: reserved)
                    case .replace:
                        if isDir.boolValue || reserved.contains(key(target)) {
                            throw ArchiveReaderError.extractionFailed(String(localized: "Không thể thay thế thư mục hoặc mục trùng trong archive: \(entry.path). Hãy chọn Giữ cả hai.", bundle:L10n.bundle, locale:L10n.locale))
                        }
                    }
                }
                reserved.insert(key(target))
                report.items[index].target = target
                if entry.isDirectory { mapped[entry.path] = target }
                targets.append(Target(entry: entry, url: target))
            }
            if !conflicts.isEmpty { throw ExtractionConflict(paths: conflicts) }
            if await cancelled() { cancellation.cancel() }
            try cancellation.check()
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let staging = fm.temporaryDirectory.appendingPathComponent("VieZip-extract-\(UUID().uuidString)")
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: staging) }
            // Thư mục trước (đã sắp theo độ sâu), rồi mọi tệp trong một lượt đọc archive.
            var fileTargets: [String: Target] = [:]
            var fileEntries: [ArchiveEntry] = []
            for target in targets {
                guard target.entry.isDirectory else {
                    fileTargets[target.entry.path] = target
                    fileEntries.append(target.entry)
                    continue
                }
                if await cancelled() { cancellation.cancel() }
                try cancellation.check()
                let index = reportIndex[target.entry.path]!
                do {
                    try validateTarget(target.url, root: root, archiveKey: archiveKey)
                    try fm.createDirectory(at: target.url, withIntermediateDirectories: true)
                    done += 1
                    report.items[index].status = "Đã giải nén"
                    await progress(done, entries.count)
                } catch {
                    report.items[index].status = error is CancellationError ? "Đã hủy" : "Lỗi"
                    report.items[index].detail = error.localizedDescription
                    throw error
                }
            }
            if !fileEntries.isEmpty {
                if await cancelled() { cancellation.cancel() }
                try cancellation.check()
                // Tiến trình đi qua luồng riêng: engine ghi đồng bộ, UI nhận giá trị mới nhất theo thứ tự.
                let total = entries.count
                let (ticks, tick) = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .bufferingNewest(1))
                let pump = Task {
                    for await value in ticks {
                        if await cancelled() { cancellation.cancel() }
                        await progress(value, total)
                    }
                }
                let workRoot = staging.resolvingSymlinksInPath().standardizedFileURL
                var stagingParents = Set<String>() // thư mục cha trong staging đã xác nhận nằm trong workRoot
                var current: Int?
                do {
                    try reader.extractBatch(fileEntries, to: staging, cancellation: cancellation, willExtract: { entry in
                        try cancellation.check()
                        current = reportIndex[entry.path]
                    }, didExtract: { entry, produced in
                        guard let target = fileTargets[entry.path], let index = reportIndex[entry.path] else {
                            throw ArchiveReaderError.extractionFailed(String(localized: "Mục giải nén không hợp lệ hoặc sai dung lượng: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale))
                        }
                        current = index
                        let producedParent = produced.deletingLastPathComponent().path
                        if !stagingParents.contains(producedParent) {
                            let resolved = produced.resolvingSymlinksInPath().standardizedFileURL
                            if resolved.path.hasPrefix(workRoot.path + "/") { stagingParents.insert(producedParent) }
                        }
                        let info = fileStatus(produced.path)
                        guard stagingParents.contains(producedParent), let info, info.st_mode & S_IFMT == S_IFREG,
                              UInt64(info.st_size) == target.entry.size else {
                            throw ArchiveReaderError.extractionFailed(String(localized: "Mục giải nén không hợp lệ hoặc sai dung lượng: \(target.entry.path)", bundle:L10n.bundle, locale:L10n.locale))
                        }
                        try cancellation.check()
                        try validateTarget(target.url, root: root, archiveKey: archiveKey)
                        let folder = target.url.deletingLastPathComponent()
                        if fileStatus(folder.path).map({ $0.st_mode & S_IFMT != S_IFDIR }) ?? true {
                            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                        }
                        if fileStatus(target.url.path) != nil {
                            guard options.conflictPolicy == .replace else { throw ExtractionConflict(paths: [target.entry.path]) }
                            let existing = try fm.attributesOfItem(atPath: target.url.path)
                            guard existing[.type] as? FileAttributeType == .typeRegular else { throw ArchiveReaderError.extractionFailed(String(localized: "Đích không phải tệp thông thường.", bundle:L10n.bundle, locale:L10n.locale)) }
                            _ = try fm.replaceItemAt(target.url, withItemAt: produced)
                        } else { try moveWithoutReplacing(produced, to: target.url) }
                        let modified = options.preserveDates ? (target.entry.modifiedDate ?? Date()) : Date()
                        if utimensat(AT_FDCWD, target.url.path, modified.modificationTimes, AT_SYMLINK_NOFOLLOW) != 0 {
                            try fm.setAttributes([.modificationDate: modified], ofItemAtPath: target.url.path)
                        }
                        done += 1
                        report.items[index].status = "Đã giải nén"
                        current = nil
                        tick.yield(done)
                    })
                    tick.finish()
                    await pump.value
                } catch {
                    tick.finish()
                    await pump.value
                    if let index = current {
                        report.items[index].status = error is CancellationError ? "Đã hủy" : "Lỗi"
                        report.items[index].detail = error.localizedDescription
                    }
                    throw error
                }
            }
            if await cancelled() { cancellation.cancel() }
            try cancellation.check()
            for target in targets.reversed() where target.entry.isDirectory && options.preserveDates {
                if let date = target.entry.modifiedDate { try fm.setAttributes([.modificationDate: date], ofItemAtPath: target.url.path) }
            }
            report.outcome = skipped == 0 ? "Hoàn tất" : "Hoàn tất có mục bỏ qua"
            return ExtractionResult(destination: root, completed: done, skipped: skipped,
                                    isFullArchive: options.selectedPaths == nil, report: report)
        } catch let conflict as ExtractionConflict where done == 0 { throw conflict }
        catch {
            report.outcome = error is CancellationError ? "Đã hủy" : "Thất bại hoặc chưa hoàn tất"
            report.detail = error.localizedDescription
            throw ExtractionFailure(report: report, underlying: error)
        }
    }

    private static func hasSkippedAncestor(_ path: String, _ skipped: Set<String>) -> Bool {
        guard !skipped.isEmpty else { return false }
        var cursor = path
        while !cursor.isEmpty && cursor != "." {
            if skipped.contains(cursor) { return true }
            let next = ArchiveEntry.parentPath(of: cursor)
            if next == cursor { break }
            cursor = next
        }
        return false
    }

    /// `lstat`: không đi theo liên kết và không đọc thuộc tính mở rộng như `attributesOfItem`. nil khi không có mục.
    private static func fileStatus(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    /// Đổi tên nguyên tử, từ chối nếu đích vừa xuất hiện. Khác ổ đĩa hoặc hệ tệp không hỗ trợ thì dùng FileManager.
    private static func moveWithoutReplacing(_ source: URL, to target: URL) throws {
        if renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 { return }
        try FileManager.default.moveItem(at: source, to: target)
    }

    private static func key(_ url: URL) -> String {
        key(path: url.standardizedFileURL.path)
    }

    private static func key(path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func availableName(_ target: URL, reserved: Set<String>) -> URL {
        let fm = FileManager.default
        let ext = target.pathExtension
        let stem = ext.isEmpty ? target.lastPathComponent : target.deletingPathExtension().lastPathComponent
        var i = 2
        var candidate: URL
        repeat {
            let name = ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)"
            candidate = target.deletingLastPathComponent().appendingPathComponent(name)
            i += 1
        } while fm.fileExists(atPath: candidate.path) || reserved.contains(key(candidate))
        return candidate
    }

    /// `verified`: thư mục đã kiểm tra không phải liên kết trong cùng lượt lập kế hoạch (chưa ghi gì),
    /// để archive nhiều tệp chung thư mục không `stat` lại mọi cấp cho từng tệp. Lượt ghi thật gọi không có
    /// bộ nhớ này nên vẫn kiểm tra đầy đủ ngay trước khi tạo thư mục hoặc chuyển từng tệp.
    private static func validateTarget(_ target: URL, root: URL, archiveKey: String, verified: inout Set<String>) throws {
        let path = target.standardizedFileURL.path, rootPath = root.path
        guard path.hasPrefix(rootPath + "/"), key(path: path) != archiveKey else {
            throw ArchiveReaderError.extractionFailed(String(localized: "Đích giải nén không an toàn: \(target.lastPathComponent)", bundle:L10n.bundle, locale:L10n.locale))
        }
        var cursor = path
        var checked: [String] = []
        while cursor != rootPath, cursor.utf8.count > 1 {
            if verified.contains(cursor) { break }
            if let info = fileStatus(cursor), info.st_mode & S_IFMT == S_IFLNK {
                throw ArchiveReaderError.extractionFailed(String(localized: "Đích giải nén có liên kết tượng trưng: \((cursor as NSString).lastPathComponent)", bundle:L10n.bundle, locale:L10n.locale))
            }
            // Chỉ nhớ các cấp cha (đích cuối có thể là tệp sắp ghi).
            if cursor != path { checked.append(cursor) }
            cursor = (cursor as NSString).deletingLastPathComponent
        }
        verified.formUnion(checked)
    }

    private static func validateTarget(_ target: URL, root: URL, archiveKey: String) throws {
        var none = Set<String>()
        try validateTarget(target, root: root, archiveKey: archiveKey, verified: &none)
    }
}
