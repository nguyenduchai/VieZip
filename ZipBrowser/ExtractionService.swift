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
    var trashSource: Bool
}

struct ExtractionResult: Sendable {
    let destination: URL
    let completed: Int
    let skipped: Int
    let isFullArchive: Bool
    var mayTrashSource: Bool { isFullArchive && skipped == 0 }
}

struct ExtractionConflict: LocalizedError {
    let paths: [String]
    var errorDescription: String? {
        "Đã có \(paths.count) mục trùng tên ở thư mục đích. Chọn cách xử lý trước khi giải nén."
    }
}

enum ExtractionPlan {
    /// Chọn một thư mục bao gồm tất cả hậu duệ; bỏ trùng khi chọn cả cha và con.
    static func expandedEntries(all: [ArchiveEntry], selectedPaths: Set<String>?) -> [ArchiveEntry] {
        var byPath: [String: ArchiveEntry] = [:]
        for entry in all {
            if let selectedPaths {
                guard selectedPaths.contains(entry.path)
                        || selectedPaths.contains(where: { entry.path.hasPrefix($0 + "/") }) else { continue }
            }
            byPath[entry.path] = entry
        }
        // Bao gồm thư mục suy ra từ đường dẫn và thư mục rỗng được chọn.
        for path in selectedPaths ?? [] where byPath[path] == nil {
            if all.contains(where: { $0.path.hasPrefix(path + "/") }) {
                byPath[path] = ArchiveEntry(path: path, isDirectory: true, size: 0, compressedSize: 0)
            }
        }
        for entry in Array(byPath.values) {
            var parent = entry.parentPath
            while !parent.isEmpty && parent != "." {
                if byPath[parent] == nil {
                    byPath[parent] = ArchiveEntry(path: parent, isDirectory: true, size: 0, compressedSize: 0)
                }
                let next = (parent as NSString).deletingLastPathComponent
                if next == parent { break }
                parent = next
            }
        }
        return byPath.values.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            let a = $0.path.split(separator: "/").count
            let b = $1.path.split(separator: "/").count
            if a != b { return a < b }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    static func validate(_ path: String) throws {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~"), !path.contains("\0"),
              !components.contains(".."), !components.contains("."), !components.contains("") else {
            throw ArchiveReaderError.extractionFailed("Đường dẫn không an toàn trong tệp nén: \(path)")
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
                    cancelled: @escaping @Sendable () async -> Bool,
                    progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> ExtractionResult {
        let entries = ExtractionPlan.expandedEntries(all: allEntries, selectedPaths: options.selectedPaths)
        guard !entries.isEmpty else { throw ArchiveReaderError.extractionFailed("Không có mục nào để giải nén.") }
        // Kiểm tra toàn bộ trước khi thay đổi thư mục đích.
        for entry in entries { try ExtractionPlan.validate(entry.path) }
        let fm = FileManager.default
        var destination = options.destination.standardizedFileURL
        if options.createEnclosingFolder {
            destination = QuickExtractor.outputDirectory(for: archiveURL, in: destination)
        }
        let root = destination.resolvingSymlinksInPath().standardizedFileURL
        let archive = archiveURL.resolvingSymlinksInPath().standardizedFileURL
        var directories: [Target] = []
        var files: [Target] = []
        var mapped: [String: URL] = [:]
        var skippedPaths = Set<String>()
        var conflicts: [String] = []
        var reserved = Set<String>()
        var skipped = 0

        for entry in entries {
            if skippedPaths.contains(where: { entry.path == $0 || entry.path.hasPrefix($0 + "/") }) {
                skipped += 1
                continue
            }
            let parent = mapped[entry.parentPath] ?? root
            var target = parent.appendingPathComponent(entry.name, isDirectory: entry.isDirectory)
            try validateTarget(target, root: root, archive: archive)
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: target.path, isDirectory: &isDir)
            let conflict = (exists && !(entry.isDirectory && isDir.boolValue))
                || reserved.contains(key(target))
            if conflict {
                switch options.conflictPolicy {
                case .ask:
                    conflicts.append(entry.path)
                case .skip:
                    skipped += 1
                    if entry.isDirectory { skippedPaths.insert(entry.path) }
                    continue
                case .keepBoth:
                    target = availableName(target, reserved: reserved)
                case .replace:
                    // Thay thế tệp không xóa đệ quy một thư mục đang có dữ liệu.
                    if isDir.boolValue || reserved.contains(key(target)) {
                        throw ArchiveReaderError.extractionFailed("Không thể thay thế thư mục hoặc mục trùng trong tệp nén: \(entry.path). Hãy chọn Giữ cả hai.")
                    }
                }
            }
            reserved.insert(key(target))
            if entry.isDirectory {
                mapped[entry.path] = target
                directories.append(Target(entry: entry, url: target))
            } else {
                files.append(Target(entry: entry, url: target))
            }
        }
        if !conflicts.isEmpty { throw ExtractionConflict(paths: conflicts) }
        if await cancelled() { throw CancellationError() }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for target in directories {
            try validateTarget(target.url, root: root, archive: archive)
            try fm.createDirectory(at: target.url, withIntermediateDirectories: true)
        }
        var done = directories.count
        await progress(done, entries.count)
        let staging = fm.temporaryDirectory.appendingPathComponent("ZipBrowser-extract-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let concurrency = max(1, min(8, threads))
        for batch in files.chunked(into: concurrency) {
            if await cancelled() { throw CancellationError() }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for target in batch {
                    group.addTask {
                        if await cancelled() { throw CancellationError() }
                        let work = staging.appendingPathComponent(UUID().uuidString)
                        try fm.createDirectory(at: work, withIntermediateDirectories: true)
                        defer { try? fm.removeItem(at: work) }
                        let produced = try reader.extract(entry: target.entry, to: work)
                        // Không di chuyển symlink/file do engine tạo bên ngoài staging.
                        let resolved = produced.resolvingSymlinksInPath().standardizedFileURL
                        let workRoot = work.resolvingSymlinksInPath().standardizedFileURL
                        guard resolved.path.hasPrefix(workRoot.path + "/") else {
                            throw ArchiveReaderError.extractionFailed("Mục giải nén nằm ngoài thư mục tạm: \(target.entry.path)")
                        }
                        if await cancelled() { throw CancellationError() }
                        try validateTarget(target.url, root: root, archive: archive)
                        try fm.createDirectory(at: target.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        // Kiểm tra lại để không ghi đè tệp xuất hiện sau bước lập kế hoạch.
                        if fm.fileExists(atPath: target.url.path) {
                            guard options.conflictPolicy == .replace else {
                                throw ExtractionConflict(paths: [target.entry.path])
                            }
                            // Chỉ thay tệp cũ sau khi engine đã giải nén và kiểm tra thành công.
                            _ = try fm.replaceItemAt(target.url, withItemAt: produced)
                        } else {
                            try fm.moveItem(at: produced, to: target.url)
                        }
                    }
                }
                for try await _ in group {
                    done += 1
                    await progress(done, entries.count)
                }
            }
        }
        if await cancelled() { throw CancellationError() }
        return ExtractionResult(destination: root, completed: done, skipped: skipped,
                                isFullArchive: options.selectedPaths == nil)
    }

    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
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

    private static func validateTarget(_ target: URL, root: URL, archive: URL) throws {
        let fm = FileManager.default
        let standardized = target.standardizedFileURL
        guard standardized.path.hasPrefix(root.path + "/"), key(standardized) != key(archive) else {
            throw ArchiveReaderError.extractionFailed("Đích giải nén không an toàn: \(target.lastPathComponent)")
        }
        var cursor = standardized
        while cursor.path != root.path {
            if let attrs = try? fm.attributesOfItem(atPath: cursor.path),
               attrs[.type] as? FileAttributeType == .typeSymbolicLink {
                throw ArchiveReaderError.extractionFailed("Đích giải nén có liên kết tượng trưng: \(cursor.lastPathComponent)")
            }
            cursor.deleteLastPathComponent()
        }
    }
}
