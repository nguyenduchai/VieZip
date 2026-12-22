import Foundation
import CryptoKit
import Darwin

enum CaseworkError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { switch self { case .invalid(let message): return message } }
}

/// Cooperative cancellation shared by UI, streaming I/O and child processes.
final class WorkCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    func check() throws { if isCancelled { throw CancellationError() } }
}

enum SourceProtection {
    static func key(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
    }
    static func requireNewOutput(_ output: URL, sources: [URL]) throws {
        let fm = FileManager.default
        guard !sources.contains(where: { key($0) == key(output) }) else {
            throw CaseworkError.invalid("Đích lưu trùng với tệp nguồn. Hãy chọn tên mới.")
        }
        guard !fm.fileExists(atPath: output.path),
              (try? fm.attributesOfItem(atPath: output.path)) == nil else {
            throw CaseworkError.invalid("Đích lưu đã tồn tại. Hãy chọn tên mới để giữ nguyên dữ liệu.")
        }
    }
}

/// ZIP DOS timestamps have wall-clock fields without a timezone.
/// The vendored writer uses UTC fields; adapt new ZIP writes to local DOS convention.
enum ZipTimestamp {
    static func writing(_ date: Date) -> Date {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        let components = local.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        return utc.date(from: components) ?? date
    }
    static func readingDOS(_ encoded: Date) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: encoded)
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        return local.date(from: components) ?? encoded
    }
}

enum FileHash {
    static func sha256(_ url: URL, cancellation: WorkCancellation = WorkCancellation()) throws -> String {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw CaseworkError.invalid("Chỉ tính SHA-256 cho tệp thông thường: \(url.lastPathComponent)")
        }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat()
        guard fstat(descriptor, &before) == 0 else { throw POSIXError(.EIO) }
        var hash = SHA256()
        while true {
            try cancellation.check()
            guard let data = try handle.read(upToCount: 1_048_576), !data.isEmpty else { break }
            hash.update(data: data)
        }
        try cancellation.check()
        var after = stat()
        var current = stat()
        guard fstat(descriptor, &after) == 0, lstat(url.path, &current) == 0,
              before.st_ino == current.st_ino, before.st_dev == current.st_dev,
              before.st_size == after.st_size,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec else {
            throw CaseworkError.invalid("Tệp nguồn thay đổi trong quá trình tính hash. Hãy tính lại trên bản ổn định.")
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func compare(actual: String, expected: String) throws -> Bool {
        let clean = expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard clean.count == 64, clean.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw CaseworkError.invalid("SHA-256 cần đúng 64 ký tự hexadecimal (0–9, a–f).")
        }
        return actual.lowercased() == clean
    }
}

struct IntegrityResult: Sendable {
    let checkedFiles: Int
    let method: String
}

enum ArchiveVerification {
    /// `progress(đã kiểm tra, tổng số mục)` được gọi từ luồng nền; tổng chỉ biết với ZIP thường.
    static func test(url: URL, password: String?, cancellation: WorkCancellation = WorkCancellation(),
                     progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) throws -> IntegrityResult {
        try cancellation.check()
        if ArchiveFormat(url: url) == .zip && !ZipArchiveReader.hasEncryptedEntries(url) {
            let archive = try Archive(url: url, accessMode: .read)
            let entries = archive.catalog().map { $0.map(\.entry) } ?? Array(archive)
            // Các mục ZIP độc lập nhau: kiểm tra song song, mỗi luồng một con trỏ đọc riêng.
            let state = ParallelCheck(count: entries.count)
            let workers = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount, entries.count))
            DispatchQueue.concurrentPerform(iterations: workers) { _ in
                let own = Result { try Archive(url: url, accessMode: .read) }
                while let index = state.claim() {
                    do {
                        try cancellation.check()
                        try check(entries[index], in: try own.get(), cancellation: cancellation)
                        progress(state.finish(), entries.count)
                    } catch { state.fail(index, error) }
                }
            }
            if let error = state.firstError { throw error }
            try cancellation.check()
            let checked = entries.reduce(0) { $0 + ($1.type == .directory ? 0 : 1) }
            guard UInt64(entries.count) == archive.totalNumberOfEntriesInCentralDirectory else { throw ArchiveReaderError.openFailed(String(localized: "Không đọc đủ danh mục ZIP để kiểm tra.", bundle:L10n.bundle, locale:L10n.locale)) }
            return IntegrityResult(checkedFiles: checked, method: "ZIP: đọc toàn bộ dữ liệu và đối chiếu CRC32/dung lượng")
        }
        if ZipArchiveReader.hasEncryptedEntries(url), password?.isEmpty != false { throw ArchiveReaderError.authRequired }
        return try LibArchiveReader(url: url, password: password).verify(cancellation: cancellation)
    }

    private static func check(_ entry: Entry, in archive: Archive, cancellation: WorkCancellation) throws {
        var count: UInt64 = 0
        let crc = try archive.extract(entry, bufferSize: ZipArchiveReader.bufferSize(for: entry)) { data in
            try cancellation.check()
            count += UInt64(data.count)
        }
        guard crc == entry.checksum, entry.type != .file || count == entry.uncompressedSize else {
            throw CaseworkError.invalid("Kiểm tra thất bại (CRC32/dung lượng): \(entry.path)")
        }
    }
}

/// Chia mục cho các luồng kiểm tra theo thứ tự; báo lỗi của mục đứng trước nhất như khi kiểm tra tuần tự.
private final class ParallelCheck: @unchecked Sendable {
    private let lock = NSLock()
    private let count: Int
    private var next = 0, finished = 0
    private var failure: (index: Int, error: Error)?
    init(count: Int) { self.count = count }
    var firstError: Error? { lock.lock(); defer { lock.unlock() }; return failure?.error }
    func claim() -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard failure == nil, next < count else { return nil }
        next += 1
        return next - 1
    }
    func finish() -> Int { lock.lock(); defer { lock.unlock() }; finished += 1; return finished }
    func fail(_ index: Int, _ error: Error) {
        lock.lock(); defer { lock.unlock() }
        if failure.map({ index < $0.index }) ?? true { failure = (index, error) }
    }
}

struct OperationItem: Sendable {
    var entry: ArchiveEntry
    var target: URL?
    var status: String
    var detail: String = ""
    var sha256: String?
}

struct OperationReport: Sendable {
    var archiveURL: URL
    var date = Date()
    var dateStyle = BrowserPreferences.current["reportDates"]
    var scope: String
    var outcome: String
    var destination: URL?
    var sourceSHA256: String?
    var items: [OperationItem]
    var detail = ""
    var appVersion: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] ?? "1.1") (\(info["CFBundleVersion"] ?? "3"))"
    }()

    static func timestamp(_ date: Date) -> String { isoFormatter().string(from: date) }
    private static func isoFormatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }
    /// Một bộ định dạng dùng chung cho cả báo cáo (tạo mới cho từng dòng rất chậm).
    private func timestampFormatter() -> (Date) -> String {
        if dateStyle == "iso" { let f = Self.isoFormatter(); return { f.string(from: $0) } }
        let f=DateFormatter();f.locale=L10n.locale;f.dateStyle = .medium;f.timeStyle = .medium
        return { f.string(from: $0) }
    }
    func timestamp(_ value: Date) -> String { timestampFormatter()(value) }
    /// Preserve source text exactly while quoting commas, quotes and embedded newlines.
    static func csvField(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    func rendered(csv: Bool) -> String {
        let columns = ["Archive nguồn", "SHA-256 archive", "Thời gian thao tác", "Phiên bản", "Phạm vi", "Kết quả thao tác", "Thư mục đích", "Đường dẫn trong archive", "Loại", "Dung lượng byte", "Ngày ghi trong archive", "Đích thực tế", "Kết quả mục", "Chi tiết", "SHA-256 tệp kết quả"].map(L10n.text)
        let timestamp = timestampFormatter()
        let rows = (items.isEmpty ? [OperationItem(entry: ArchiveEntry(path: "", isDirectory: false, size: 0, compressedSize: 0), status: outcome)] : items).map { item -> [String] in
            [archiveURL.path, sourceSHA256 ?? "", timestamp(date), appVersion, L10n.text(scope), L10n.text(outcome), destination?.path ?? "", item.entry.path, L10n.text(item.entry.isDirectory ? "Thư mục" : "Tệp"), String(item.entry.size), item.entry.modifiedDate.map(timestamp) ?? "", item.target?.path ?? "", L10n.text(item.status), L10n.text(item.detail.isEmpty ? detail : item.detail), item.sha256 ?? ""]
        }
        if csv { return ([columns] + rows).map { $0.map(Self.csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n" }
        let summary=[("Archive nguồn",archiveURL.path),("SHA-256 archive",sourceSHA256 ?? L10n.text("Chưa tính")),("Thời gian",timestamp(date)),("Phiên bản",appVersion),("Phạm vi",L10n.text(scope)),("Kết quả",L10n.text(outcome)),("Thư mục đích",destination?.path ?? "—"),("Chi tiết",detail)]
        var result=L10n.text("VieZip — Danh mục và kết quả thao tác")+"\n"+summary.map { L10n.text($0.0)+": "+$0.1 }.joined(separator:"\n")+"\n\n"+L10n.text("Ngày trong archive là metadata của archive; SHA-256 chỉ dùng đối chiếu nội dung byte.")+"\n"
        for row in rows {
            result += "\n" + zip(columns, row).map { "\($0): \($1.debugDescription)" }.joined(separator: "\n") + "\n"
        }
        return result
    }
    func write(to url: URL, csv: Bool, protectedSources: [URL] = []) throws {
        try SourceProtection.requireNewOutput(url, sources: [archiveURL] + protectedSources)
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".VieZip-report-\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close(); try? FileManager.default.removeItem(at: temporary) }
        try handle.write(contentsOf: Data(rendered(csv: csv).utf8))
        try handle.close()
        guard link(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
    func hashingOutputs(cancellation: WorkCancellation = WorkCancellation()) throws -> OperationReport {
        var copy = self
        for index in copy.items.indices where copy.items[index].status == "Đã giải nén" && !copy.items[index].entry.isDirectory {
            try cancellation.check()
            if let target = copy.items[index].target { copy.items[index].sha256 = try FileHash.sha256(target, cancellation: cancellation) }
        }
        return copy
    }
}

struct ExtractionFailure: LocalizedError {
    let report: OperationReport
    let underlying: Error
    var errorDescription: String? { underlying.localizedDescription }
    var isCancellation: Bool { underlying is CancellationError }
}

/// Foundation directory listing on macOS can hide AppleDouble sidecars.
/// Enumerate raw entries so full handoff packaging keeps every ordinary input file.
enum RawDirectory {
    static func children(_ url: URL) throws -> [URL] {
        guard let directory = opendir(url.path) else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { closedir(directory) }
        var children: [URL] = []
        errno = 0
        while let item = readdir(directory) {
            let name = withUnsafePointer(to: &item.pointee.d_name) {
                String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
            }
            if name != "." && name != ".." { children.append(url.appendingPathComponent(name)) }
            errno = 0
        }
        if errno != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return children.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

enum ZipCreation {
    /// Reject ambiguous root names and links; do not silently omit any source.
    static func validatedItems(_ sources: [URL], output: URL, protectedSources: [URL]) throws -> [(URL, String)] {
        guard !sources.isEmpty else { throw CaseworkError.invalid("Chưa chọn tệp nguồn.") }
        try SourceProtection.requireNewOutput(output, sources: sources + protectedSources)
        var names = Set<String>()
        var items: [(URL, String)] = []
        func visit(_ url: URL, _ path: String) throws {
            try ExtractionPlan.validate(path)
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true || values.isDirectory == true else {
                throw CaseworkError.invalid("Không đóng gói liên kết hoặc tệp đặc biệt: \(path)")
            }
            items.append((url, path))
            if values.isDirectory == true {
                guard !SourceProtection.key(output).hasPrefix(SourceProtection.key(url) + "/") else {
                    throw CaseworkError.invalid("Hãy lưu ZIP bên ngoài thư mục nguồn được chọn.")
                }
                for child in try RawDirectory.children(url) {
                    try visit(child, path + "/" + child.lastPathComponent)
                }
            }
        }
        for source in sources {
            let name = source.lastPathComponent
            guard names.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted else {
                throw CaseworkError.invalid("Hai nguồn cùng tên '\(name)'. Hãy đóng gói riêng hoặc đổi tên bản làm việc.")
            }
            try visit(source, name)
        }
        return items
    }
    @discardableResult
    static func create(items sources: [URL], to output: URL, password: String? = nil,
                       protectedSources: [URL] = [], cancellation: WorkCancellation = WorkCancellation(),
                       aesTool: URL? = ExternalTool.find("7zz", "7z")) throws -> Int {
        let items = try validatedItems(sources, output: output, protectedSources: protectedSources)
        try cancellation.check()
        let fm = FileManager.default
        let work = output.deletingLastPathComponent().appendingPathComponent(".VieZip-create-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let temporary = work.appendingPathComponent("handoff.zip")
        if let password {
            guard !password.isEmpty, password.utf8.count <= 99,
                  password.utf8.allSatisfy({ $0 >= 0x20 && $0 <= 0x7e }) else {
                throw CaseworkError.invalid("Tạo ZIP AES với 7-Zip cần mật khẩu 1–99 ký tự ASCII: chữ không dấu, số, khoảng trắng và ký hiệu. Không hỗ trợ dấu tiếng Việt/emoji khi tạo mới.")
            }
            guard let tool = aesTool else {
                throw ArchiveReaderError.missingTool(name: "7zz (ZIP AES-256)", installHint: "brew install sevenzip")
            }
            let payload = work.appendingPathComponent("payload", isDirectory: true)
            try fm.createDirectory(at: payload, withIntermediateDirectories: false)
            for (source, path) in items {
                try cancellation.check()
                let target = payload.appendingPathComponent(path)
                let values = try source.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                if values.isDirectory == true {
                    try fm.createDirectory(at: target, withIntermediateDirectories: true)
                } else {
                    let descriptor = open(source.path, O_RDONLY | O_NOFOLLOW)
                    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                    let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                    defer { try? input.close() }
                    guard fm.createFile(atPath: target.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
                    let output = try FileHandle(forWritingTo: target)
                    defer { try? output.close() }
                    while let data = try input.read(upToCount: 1_048_576), !data.isEmpty {
                        try cancellation.check()
                        try output.write(contentsOf: data)
                    }
                }
                if let date = values.contentModificationDate { try fm.setAttributes([.modificationDate: date], ofItemAtPath: target.path) }
            }
            let (out, status) = try ExternalTool.run(tool, args: ["a", "-spd", "-tzip", "-mem=AES256", "-mx=5", "-bd", "-y", "-p", "--", temporary.path] + (try RawDirectory.children(payload)).map(\.lastPathComponent), currentDirectory: payload, inputData: Data((password + "\n").utf8), cancellation: cancellation)
            guard status == 0 else { throw CaseworkError.invalid("Không tạo được ZIP AES-256: " + out) }
        } else {
            let archive = try Archive(url: temporary, accessMode: .create)
            for (url, path) in items {
                try cancellation.check()
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey])
                if values.isDirectory == true {
                    try archive.addEntry(with: path, type: .directory, uncompressedSize: Int64(0),
                                         modificationDate: ZipTimestamp.writing(values.contentModificationDate ?? Date()), provider: { _, _ in Data() })
                } else {
                    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW)
                    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                    defer { try? handle.close() }
                    try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(values.fileSize ?? 0),
                                         modificationDate: ZipTimestamp.writing(values.contentModificationDate ?? Date()), compressionMethod: .deflate,
                                         provider: { position, size in
                                             try cancellation.check()
                                             try handle.seek(toOffset: UInt64(position))
                                             return try handle.read(upToCount: size) ?? Data()
                                         })
                }
            }
        }
        _ = try ArchiveVerification.test(url: temporary, password: password, cancellation: cancellation)
        try cancellation.check()
        try SourceProtection.requireNewOutput(output, sources: sources + protectedSources)
        // POSIX hard-link commit does not replace an existing destination; work is on the same filesystem.
        guard link(temporary.path, output.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return items.count
    }
}
