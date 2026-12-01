import Foundation
import Darwin

/// System libarchive metadata/streaming access: never extract the whole archive on open.
private final class LibArchiveHandle {
    typealias New = @convention(c) () -> OpaquePointer?
    typealias Unary = @convention(c) (OpaquePointer?) -> Int32
    typealias Open = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, Int) -> Int32
    typealias Header = @convention(c) (OpaquePointer?, UnsafeMutablePointer<OpaquePointer?>?) -> Int32
    typealias Text = @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>?
    typealias Size = @convention(c) (OpaquePointer?) -> Int64
    typealias EntryKind = @convention(c) (OpaquePointer?) -> UInt32
    typealias Read = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int) -> Int
    typealias Option = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32
    typealias Password = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?) -> Int32
    private let library: UnsafeMutableRawPointer
    let archive: OpaquePointer
    let next: Header
    let path: Text
    let size: Size
    let mtime: Size
    let hasMtime: Unary
    let kind: EntryKind
    let symlink: Text
    let hardlink: Text
    let read: Read
    let skip: Unary
    let error: Text
    let free: Unary
    init(url: URL, password: String?) throws {
        guard let library = dlopen("/usr/lib/libarchive.2.dylib", RTLD_LAZY | RTLD_LOCAL) else {
            throw ArchiveReaderError.openFailed(String(localized: "Không tải được libarchive hệ thống.", bundle:L10n.bundle, locale:L10n.locale))
        }
        self.library = library
        func symbol<T>(_ name: String, _ type: T.Type) throws -> T {
            guard let pointer = dlsym(library, name) else { throw ArchiveReaderError.openFailed(String(localized: "libarchive thiếu \(name).", bundle:L10n.bundle, locale:L10n.locale)) }
            return unsafeBitCast(pointer, to: type)
        }
        let new = try symbol("archive_read_new", New.self)
        self.next = try symbol("archive_read_next_header", Header.self)
        self.path = try symbol("archive_entry_pathname", Text.self)
        self.size = try symbol("archive_entry_size", Size.self)
        self.mtime = try symbol("archive_entry_mtime", Size.self)
        self.hasMtime = try symbol("archive_entry_mtime_is_set", Unary.self)
        self.kind = try symbol("archive_entry_filetype", EntryKind.self)
        self.symlink = try symbol("archive_entry_symlink", Text.self)
        self.hardlink = try symbol("archive_entry_hardlink", Text.self)
        self.read = try symbol("archive_read_data", Read.self)
        self.skip = try symbol("archive_read_data_skip", Unary.self)
        self.error = try symbol("archive_error_string", Text.self)
        self.free = try symbol("archive_read_free", Unary.self)
        guard let archive = new() else { throw ArchiveReaderError.openFailed(String(localized: "Không tạo được bộ đọc libarchive.", bundle:L10n.bundle, locale:L10n.locale)) }
        self.archive = archive
        _ = try symbol("archive_read_support_filter_all", Unary.self)(archive)
        _ = try symbol("archive_read_support_format_all", Unary.self)(archive)
        // macOS defaults merge/omit AppleDouble. Explicit nil disables that behavior.
        let option = try symbol("archive_read_set_format_option", Option.self)
        _ = option(archive, "tar", "mac-ext", nil)
        _ = option(archive, "zip", "mac-ext", nil)
        if let password { _ = try symbol("archive_read_add_passphrase", Password.self)(archive, password) }
        let status = try symbol("archive_read_open_filename", Open.self)(archive, url.path, 262_144)
        if status != 0 { throw failure() }
    }
    deinit { _ = free(archive); dlclose(library) }
    func failure() -> Error {
        let text = error(archive).map { String(cString: $0) } ?? "Lỗi libarchive."
        if isAuthFailureOutput(text) { return ArchiveReaderError.authRequired }
        return ArchiveReaderError.extractionFailed(text)
    }
    func header() throws -> OpaquePointer? {
        var entry: OpaquePointer?
        let status = next(archive, &entry)
        if status == 1 { return nil }
        guard status == 0, entry != nil else { throw failure() }
        return entry
    }
    func entry(_ pointer: OpaquePointer) throws -> ArchiveEntry? {
        guard let raw = path(pointer), let name = String(validatingUTF8: raw) else {
            throw ArchiveReaderError.openFailed(String(localized: "Tên tệp không đọc được dưới UTF-8.", bundle:L10n.bundle, locale:L10n.locale))
        }
        var normalized = name
        while normalized.hasPrefix("./") { normalized.removeFirst(2) }
        if normalized.hasSuffix("/") { normalized.removeLast() }
        if normalized.isEmpty || normalized == "." { return nil }
        let seconds = mtime(pointer)
        return ArchiveEntry(path: normalized, isDirectory: kind(pointer) == 0o040000,
                            size: UInt64(max(0, size(pointer))), compressedSize: 0,
                            modifiedDate: hasMtime(pointer) == 0 ? nil : Date(timeIntervalSince1970: Double(seconds)),
                            isEncrypted: nil,
                            isLink: symlink(pointer) != nil || hardlink(pointer) != nil || (kind(pointer) != 0o100000 && kind(pointer) != 0o040000))
    }
}

struct LibArchiveReader: ArchiveReader {
    let url: URL
    var password: String?
    init(url: URL, password: String? = nil) throws { self.url = url; self.password = password }
    func listEntries() throws -> [ArchiveEntry] {
        let handle = try LibArchiveHandle(url: url, password: password)
        var entries: [ArchiveEntry] = []
        while let pointer = try handle.header() {
            if let entry = try handle.entry(pointer) { entries.append(entry) }
            guard handle.skip(handle.archive) >= 0 else { throw handle.failure() }
        }
        return entries
    }
    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        try extract(entry: entry, to: directory, cancellation: WorkCancellation())
    }
    func extract(entry: ArchiveEntry, to directory: URL, cancellation: WorkCancellation) throws -> URL {
        try ExtractionPlan.validate(entry.path)
        let handle = try LibArchiveHandle(url: url, password: password)
        var buffer = [UInt8](repeating: 0, count: 262_144)
        while let pointer = try handle.header() {
            try cancellation.check()
            if let found = try handle.entry(pointer), found.path == entry.path {
                guard !found.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết/tệp đặc biệt: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
                let dest = directory.appendingPathComponent(entry.path)
                if found.isDirectory {
                    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                    if let date = found.modifiedDate { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: dest.path) }
                } else {
                    try writeData(handle, found: found, to: dest, buffer: &buffer, cancellation: cancellation)
                }
                return dest
            }
            guard handle.skip(handle.archive) >= 0 else { throw handle.failure() }
        }
        throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy '\(entry.path)' trong archive.", bundle:L10n.bundle, locale:L10n.locale))
    }

    /// Nội dung một tệp vào RAM (ảnh thu nhỏ), kiểm tra dung lượng khai báo.
    func extractData(entry: ArchiveEntry, cancellation: WorkCancellation) throws -> Data {
        try ExtractionPlan.validate(entry.path)
        let handle = try LibArchiveHandle(url: url, password: password)
        var buffer = [UInt8](repeating: 0, count: 262_144)
        while let pointer = try handle.header() {
            try cancellation.check()
            if let found = try handle.entry(pointer), found.path == entry.path, !found.isDirectory {
                guard !found.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết/tệp đặc biệt: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
                var data = Data()
                data.reserveCapacity(Int(min(found.size, 64 * 1024 * 1024)))
                while true {
                    try cancellation.check()
                    let n = handle.read(handle.archive, &buffer, buffer.count)
                    guard n >= 0 else { throw handle.failure() }
                    if n == 0 { break }
                    data.append(contentsOf: buffer[0..<n])
                }
                guard UInt64(data.count) == found.size else { throw ArchiveReaderError.extractionFailed(String(localized: "Dung lượng giải nén không khớp: \(found.path)", bundle:L10n.bundle, locale:L10n.locale)) }
                return data
            }
            guard handle.skip(handle.archive) >= 0 else { throw handle.failure() }
        }
        throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy '\(entry.path)' trong archive.", bundle:L10n.bundle, locale:L10n.locale))
    }

    /// Một lượt đọc tuần tự cho mọi tệp cần lấy (TAR/7Z solid không phải giải nén lại phần đầu).
    func extractBatch(_ entries: [ArchiveEntry], to directory: URL, cancellation: WorkCancellation,
                      willExtract: (ArchiveEntry) throws -> Void,
                      didExtract: (ArchiveEntry, URL) throws -> Void) throws {
        var wanted: [String: ArchiveEntry] = [:]
        for entry in entries where !entry.isDirectory && wanted[entry.path] == nil {
            try ExtractionPlan.validate(entry.path)
            wanted[entry.path] = entry
        }
        guard !wanted.isEmpty else { return }
        let handle = try LibArchiveHandle(url: url, password: password)
        var buffer = [UInt8](repeating: 0, count: 262_144)
        while !wanted.isEmpty, let pointer = try handle.header() {
            try cancellation.check()
            if let found = try handle.entry(pointer), !found.isDirectory, let target = wanted.removeValue(forKey: found.path) {
                try willExtract(target)
                guard !found.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết/tệp đặc biệt: \(target.path)", bundle:L10n.bundle, locale:L10n.locale)) }
                let dest = directory.appendingPathComponent(target.path)
                try writeData(handle, found: found, to: dest, buffer: &buffer, cancellation: cancellation)
                try didExtract(target, dest)
                continue
            }
            guard handle.skip(handle.archive) >= 0 else { throw handle.failure() }
        }
        // Thứ tự ổn định để báo đúng mục còn thiếu.
        if let missing = entries.first(where: { wanted[$0.path] != nil }) {
            try willExtract(missing)
            throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy '\(missing.path)' trong archive.", bundle:L10n.bundle, locale:L10n.locale))
        }
    }

    /// Ghi dữ liệu mục hiện tại của handle ra `dest`, kiểm tra dung lượng khai báo.
    private func writeData(_ handle: LibArchiveHandle, found: ArchiveEntry, to dest: URL,
                           buffer: inout [UInt8], cancellation: WorkCancellation) throws {
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let output = try createExclusiveFile(at: dest)
        defer { try? output.close() }
        var total: UInt64 = 0
        while true {
            try cancellation.check()
            let n = handle.read(handle.archive, &buffer, buffer.count)
            guard n >= 0 else { throw handle.failure() }
            if n == 0 { break }
            total += UInt64(n)
            try output.write(contentsOf: buffer[0..<n])
        }
        guard total == found.size else { throw ArchiveReaderError.extractionFailed(String(localized: "Dung lượng giải nén không khớp: \(found.path)", bundle:L10n.bundle, locale:L10n.locale)) }
        if let date = found.modifiedDate { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: dest.path) }
    }

    func verify(cancellation: WorkCancellation = WorkCancellation()) throws -> IntegrityResult {
        let handle = try LibArchiveHandle(url: url, password: password)
        var checked = 0
        var buffer = [UInt8](repeating: 0, count: 262_144)
        while let pointer = try handle.header() {
            try cancellation.check()
            guard let entry = try handle.entry(pointer) else { continue }
            if entry.isDirectory { continue }
            var total: UInt64 = 0
            while true {
                try cancellation.check()
                let n = handle.read(handle.archive, &buffer, buffer.count)
                guard n >= 0 else { throw handle.failure() }
                if n == 0 { break }
                total += UInt64(n)
            }
            guard total == entry.size || entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Kiểm tra dung lượng thất bại: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
            checked += 1
        }
        return IntegrityResult(checkedFiles: checked, method: "libarchive hệ thống: đọc toàn bộ dữ liệu, kiểm tra lỗi engine và dung lượng (checksum tùy định dạng)")
    }

    func extractAll(to directory: URL) throws {
        try extractAllBatched(to: directory)
    }
}
