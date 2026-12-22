import Foundation
import Darwin

enum ArchiveFormat: String {
    case zip
    case rar
    case sevenZip
    case tarball

    init?(url: URL) {
        let name = url.lastPathComponent.lowercased()
        // Hậu tố kép trước.
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz")
            || name.hasSuffix(".tar.bz2") || name.hasSuffix(".tbz2")
            || name.hasSuffix(".tar.xz") || name.hasSuffix(".txz")
            || name.hasSuffix(".tar") {
            self = .tarball
            return
        }
        // Archive nhiều tập: partN.rar đã match "rar" ở dưới;
        // còn .r00–.r99 (RAR), .z01–... (ZIP split) cần pattern riêng.
        let ext = url.pathExtension.lowercased()
        if ext.range(of: #"^r\d\d$"#, options: .regularExpression) != nil {
            self = .rar
            return
        }
        if ext.range(of: #"^z\d\d$"#, options: .regularExpression) != nil {
            self = .zip
            return
        }
        switch ext {
        case "zip": self = .zip
        case "rar", "cbr": self = .rar
        case "7z", "cb7": self = .sevenZip
        case "gz", "bz2", "xz": self = .tarball
        default: return nil
        }
    }

    var displayName: String {
        switch self {
        case .zip: return "ZIP"
        case .rar: return "RAR"
        case .sevenZip: return "7Z"
        case .tarball: return "TAR"
        }
    }
}

enum ArchiveReaderError: LocalizedError {
    case unsupportedFormat
    case openFailed(String)
    case missingTool(name: String, installHint: String)
    case extractionFailed(String)
    case authRequired

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return String(localized: "Định dạng file không được hỗ trợ (zip, rar, 7z, tar.gz…).", bundle:L10n.bundle, locale:L10n.locale)
        case .openFailed(let msg):
            return String(localized: "Không mở được archive: \(msg)", bundle:L10n.bundle, locale:L10n.locale)
        case .missingTool(let name, let hint):
            return String(localized: "Thiếu công cụ '\(name)'.\nCài đặt bằng lệnh: \(hint)", bundle:L10n.bundle, locale:L10n.locale)
        case .extractionFailed(let msg):
            return String(localized: "Giải nén thất bại: \(msg)", bundle:L10n.bundle, locale:L10n.locale)
        case .authRequired:
            return String(localized: "Archive này cần mật khẩu để mở.", bundle:L10n.bundle, locale:L10n.locale)
        }
    }
}

/// Định vị file đã giải nén trong thư mục.
/// Lý do: unar chuẩn hoá tên file Unicode khi ghi đĩa (VD NFC→NFD),
/// nên so sánh byte (fileExists) có thể sai với tên tiếng Việt.
/// So sánh `==` của Swift theo tương đương chuẩn nên khớp cả 2 dạng.
enum ArchiveFileLocator {
    /// File đã có trong cache: khớp chính xác trước, rồi tương đương chuẩn.
    /// Dò theo từng cấp thư mục (chỉ liệt kê thư mục cha cần thiết), không quét cả cây cache:
    /// cache lớn dần trong phiên và hàm này được gọi cho mọi tệp khi giải nén RAR tên tiếng Việt.
    static func existing(relativePath: String, in dir: URL) -> URL? {
        let exact = dir.appendingPathComponent(relativePath)
        if FileManager.default.fileExists(atPath: exact.path) { return exact }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, !parts.contains(where: \.isEmpty) else { return nil }
        return locate(parts[...], in: dir)
    }

    /// Tên trong một thư mục tương đương chuẩn với từng thành phần; chỉ trả về tệp (không phải thư mục).
    private static func locate(_ parts: ArraySlice<String>, in directory: URL) -> URL? {
        guard let name = parts.first else { return nil }
        let rest = parts.dropFirst()
        let fm = FileManager.default
        var candidates: [URL] = []
        let direct = directory.appendingPathComponent(name)
        if fm.fileExists(atPath: direct.path) { candidates.append(direct) }
        if let listed = try? fm.contentsOfDirectory(atPath: directory.path) {
            for item in listed where item == name && item.utf8.elementsEqual(name.utf8) == false {
                candidates.append(directory.appendingPathComponent(item))
            }
        }
        for candidate in candidates {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: candidate.path, isDirectory: &isDirectory) else { continue }
            if rest.isEmpty {
                if !isDirectory.boolValue { return candidate }
            } else if isDirectory.boolValue, let found = locate(rest, in: candidate) {
                return found
            }
        }
        return nil
    }

    /// File vừa giải nén xong: như existing, cộng dự phòng "chỉ có 1 file".
    static func produced(relativePath: String, in dir: URL) -> URL? {
        if let found = existing(relativePath: relativePath, in: dir) { return found }
        guard let subs = try? FileManager.default.subpathsOfDirectory(atPath: dir.path) else { return nil }
        let files = subs.filter {
            var isDir: ObjCBool = false
            let full = dir.appendingPathComponent($0).path
            return FileManager.default.fileExists(atPath: full, isDirectory: &isDir) && !isDir.boolValue
        }
        if files.count == 1 {
            return dir.appendingPathComponent(files[0])
        }
        return nil
    }
}

/// Tạo tệp mới, thất bại nếu đã tồn tại (một lệnh open; không tạo tệp tạm rồi đổi tên).
func createExclusiveFile(at url: URL) throws -> FileHandle {
    let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
    guard fd >= 0 else {
        if errno == EEXIST { throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path]) }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
}

/// Như trên, tạo thư mục cha khi chưa có. Thường thư mục đã có sẵn nên chỉ tốn một lệnh open cho mỗi tệp.
func createExclusiveFileMakingParent(at url: URL) throws -> FileHandle {
    do { return try createExclusiveFile(at: url) } catch let error as POSIXError where error.code == .ENOENT {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try createExclusiveFile(at: url)
    }
}

extension Date {
    /// Giá trị cho `futimens`/`utimensat`: giữ nguyên giờ truy cập, chỉ đặt ngày sửa.
    var modificationTimes: [timespec] {
        let time = timeIntervalSince1970
        let seconds = time.rounded(.down)
        return [timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)),
                timespec(tv_sec: Int(clamping: Int64(exactly: seconds) ?? 0), tv_nsec: Int((time - seconds) * 1_000_000_000))]
    }
}

/// Đặt quyền và ngày sửa ngay trên tệp đang ghi (không mở/tra lại đường dẫn cho từng tệp).
func applyMetadata(to handle: FileHandle, permissions: UInt16? = nil, modified: Date?) throws {
    let descriptor = handle.fileDescriptor
    if let permissions, fchmod(descriptor, mode_t(permissions)) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    if let modified, futimens(descriptor, modified.modificationTimes) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

/// Chuẩn chung cho mọi bộ đọc archive.
protocol ArchiveReader: Sendable {
    var password: String? { get set }
    /// Liệt kê toàn bộ entries trong archive.
    func listEntries() throws -> [ArchiveEntry]
    /// Giải nén 1 entry ra thư mục đích, trả về URL file kết quả.
    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL
    /// Giải nén toàn bộ archive ra thư mục đích.
    func extractAll(to directory: URL) throws
    func extract(entry: ArchiveEntry, to directory: URL, cancellation: WorkCancellation) throws -> URL
    /// Giải nén nhiều tệp trong một lượt đọc archive (thư mục bị bỏ qua).
    /// `willExtract` báo mục sắp ghi để báo lỗi đúng mục; `didExtract` nhận tệp vừa ghi xong.
    /// Bộ đọc không hỗ trợ lượt chung sẽ dùng bản mặc định: từng mục, mỗi mục một thư mục con riêng.
    func extractBatch(_ entries: [ArchiveEntry], to directory: URL, cancellation: WorkCancellation,
                      willExtract: (ArchiveEntry) throws -> Void,
                      didExtract: (ArchiveEntry, URL) throws -> Void) throws
    /// Nội dung một tệp trong RAM (ảnh thu nhỏ): không để lại bản giải nén trên đĩa.
    func extractData(entry: ArchiveEntry, cancellation: WorkCancellation) throws -> Data
}

extension ArchiveReader {
    func extract(entry: ArchiveEntry, to directory: URL, cancellation: WorkCancellation) throws -> URL {
        try cancellation.check()
        let output = try extract(entry: entry, to: directory)
        try cancellation.check()
        return output
    }

    func extractBatch(_ entries: [ArchiveEntry], to directory: URL, cancellation: WorkCancellation,
                      willExtract: (ArchiveEntry) throws -> Void,
                      didExtract: (ArchiveEntry, URL) throws -> Void) throws {
        for entry in entries where !entry.isDirectory {
            try cancellation.check()
            try willExtract(entry)
            // Thư mục riêng giữ cách định vị tệp vừa ghi của từng engine (ví dụ unar).
            let work = directory.appendingPathComponent("item-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let produced = try extract(entry: entry, to: work, cancellation: cancellation)
            try didExtract(entry, produced)
        }
    }

    /// Mặc định: giải nén vào thư mục tạm riêng, đọc vào RAM rồi xóa ngay.
    func extractData(entry: ArchiveEntry, cancellation: WorkCancellation) throws -> Data {
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("VieZip-data-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let produced = try extract(entry: entry, to: work, cancellation: cancellation)
        return try Data(contentsOf: produced)
    }

    /// Giải nén cả archive: tạo thư mục trước, tệp trong một lượt.
    func extractAllBatched(to directory: URL, cancellation: WorkCancellation = WorkCancellation()) throws {
        let entries = try listEntries()
        for entry in entries where entry.isDirectory {
            try ExtractionPlan.validate(entry.path)
            try FileManager.default.createDirectory(at: directory.appendingPathComponent(entry.path),
                                                    withIntermediateDirectories: true)
        }
        try extractBatch(entries.filter { !$0.isDirectory && !$0.isLink }, to: directory, cancellation: cancellation,
                         willExtract: { _ in }, didExtract: { _, _ in })
    }
}

func makeArchiveReader(for url: URL, password: String? = nil) throws -> ArchiveReader {
    guard let format = ArchiveFormat(url: url) else {
        throw ArchiveReaderError.unsupportedFormat
    }
    switch format {
    case .zip: return try ZipArchiveReader(url: url, password: password)
    case .rar: return try RarArchiveReader(url: url, password: password)
    case .sevenZip, .tarball: return try LibArchiveReader(url: url, password: password)
    }
}

/// Output của tool ngoài có dấu hiệu đòi mật khẩu / sai mật khẩu không.
/// (Chỉ gọi khi tool đã báo lỗi — tránh nhầm với tên file chứa chữ "password".)
func isAuthFailureOutput(_ output: String) -> Bool {
    let lower = output.lowercased()
    return lower.contains("password") || lower.contains("passphrase") || lower.contains("decrypt")
        || lower.contains("encrypted")
}

// MARK: - ZIP (native, qua ZIPFoundation vendored)

/// ZIPFoundation không đọc được entry mã hóa (bỏ qua khi list).
/// Với archive mã hóa, dùng libarchive hệ thống để đọc ZIP AES/ZipCrypto.
struct ZipArchiveReader: ArchiveReader {
    let url: URL
    var password: String?
    /// Dùng chung giữa các bản sao của reader (tab, tác vụ nền): mã hóa và vị trí từng mục.
    private let lookup = ZipLookup()

    init(url: URL, password: String? = nil) throws {
        self.url = url
        self.password = password
        do {
            _ = try Archive(url: url, accessMode: .read)
        } catch {
            throw ArchiveReaderError.openFailed(error.localizedDescription)
        }
    }

    /// Archive có entry mã hóa không (quét bit 0 của general purpose flag); nhớ theo dấu vân tay tệp.
    var isEncryptedArchive: Bool {
        !lookup.encryptedPaths(url: url).isEmpty
    }

    /// Mục ZIP thường theo đường dẫn: tra vị trí đã biết, xác nhận lại tên; lệch thì dò tuyến tính như cũ.
    private func zipEntry(_ path: String, in archive: Archive) -> Entry? {
        if let offset = lookup.centralOffset(for: path, url: url, archive: archive) {
            if let found = archive.entry(atCentralDirectoryOffset: offset), found.path == path { return found }
            // Vị trí cũ không còn khớp (tệp bị ghi lại): bỏ bảng, lần sau dựng lại.
            lookup.invalidateOffsets()
        }
        return archive[path]
    }

    static func hasEncryptedEntries(_ url: URL) -> Bool {
        !encryptedPaths(url).isEmpty
    }

    /// Tập path các entry mã hóa trong file .zip (quét bit 0 của general purpose flag).
    static func encryptedPaths(_ url: URL) -> Set<String> {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? fh.close() }
        do {
            let fileSize = try fh.seekToEnd()
            // EOCD nằm trong 64KB cuối (22 bytes + comment tối đa).
            let tailSize = min(fileSize, 65_558)
            try fh.seek(toOffset: fileSize - tailSize)
            guard let tail = try fh.read(upToCount: Int(tailSize)), tail.count >= 22 else { return [] }
            // Tìm EOCD (PK\x05\x06) từ cuối lên.
            let sig: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
            var eocdAt: Int?
            var i = tail.count - 22
            while i >= 0 {
                if tail[i] == sig[0], tail[i+1] == sig[1], tail[i+2] == sig[2], tail[i+3] == sig[3],
                   i + 22 + Int(UInt16(tail[i+20]) | UInt16(tail[i+21]) << 8) == tail.count {
                    eocdAt = i
                    break
                }
                i -= 1
            }
            guard let e = eocdAt else { return [] }
            func u16(_ o: Int) -> UInt16 { UInt16(tail[e+o]) | (UInt16(tail[e+o+1]) << 8) }
            func u32(_ o: Int) -> UInt64 {
                UInt64(tail[e+o]) | (UInt64(tail[e+o+1]) << 8)
                    | (UInt64(tail[e+o+2]) << 16) | (UInt64(tail[e+o+3]) << 24)
            }
            var count = UInt64(u16(10))
            var cdSize = u32(12)
            var cdOffset = u32(16)
            if count == 0xFFFF || cdOffset == 0xFFFFFFFF {
                let absoluteEOCD = fileSize - tailSize + UInt64(e)
                guard absoluteEOCD >= 20 else { return [] }
                try fh.seek(toOffset: absoluteEOCD - 20)
                guard let locator = try fh.read(upToCount: 20), locator.count == 20,
                      Array(locator.prefix(4)) == [0x50, 0x4B, 0x06, 0x07] else { return [] }
                func uint64(_ data: Data, _ offset: Int) -> UInt64 {
                    (0..<8).reduce(0) { $0 | UInt64(data[offset + $1]) << (8 * $1) }
                }
                let recordOffset = uint64(locator, 8)
                guard recordOffset < fileSize else { return [] }
                try fh.seek(toOffset: recordOffset)
                guard let record = try fh.read(upToCount: 56), record.count == 56,
                      Array(record.prefix(4)) == [0x50, 0x4B, 0x06, 0x06] else { return [] }
                count = uint64(record, 32)
                cdSize = uint64(record, 40)
                cdOffset = uint64(record, 48)
            }
            if cdOffset >= fileSize || count > fileSize / 46 { return [] }
            // Đọc cả central directory một lần theo kích thước khai báo, rồi duyệt trong RAM.
            let readSize = min(cdSize, fileSize - cdOffset)
            guard readSize <= 512 * 1024 * 1024 else { return [] }
            try fh.seek(toOffset: cdOffset)
            let directory = [UInt8](try fh.read(upToCount: Int(readSize)) ?? Data())
            // Entry dài biến đổi: 46 bytes cố định + tên + extra + comment.
            var result = Set<String>()
            var cursor = 0
            func h16(_ o: Int) -> UInt16 { UInt16(directory[o]) | (UInt16(directory[o+1]) << 8) }
            for _ in 0..<Int(count) {
                guard cursor + 46 <= directory.count else { return result }
                guard directory[cursor] == 0x50, directory[cursor+1] == 0x4B,
                      directory[cursor+2] == 0x01, directory[cursor+3] == 0x02 else { return result }
                let flags = h16(cursor + 8)
                let nameLen = Int(h16(cursor + 28))
                let extraLen = Int(h16(cursor + 30))
                let commentLen = Int(h16(cursor + 32))
                // Tên chỉ cần giải mã cho các mục có bit mã hóa.
                if flags & 1 == 1 {
                    let nameStart = cursor + 46
                    guard nameStart + nameLen + extraLen <= directory.count else { return result }
                    let name = Entry.decodedPath(nameData: Data(directory[nameStart..<nameStart + nameLen]), flags: flags,
                                                 centralExtra: Data(directory[nameStart + nameLen..<nameStart + nameLen + extraLen]))
                    if !name.isEmpty {
                        result.insert(name.hasSuffix("/") ? String(name.dropLast()) : name)
                    }
                }
                cursor += 46 + nameLen + extraLen + commentLen
            }
            return result
        } catch {
            return []
        }
    }

    func listEntries() throws -> [ArchiveEntry] {
        let encrypted = lookup.encryptedPaths(url: url)
        if !encrypted.isEmpty {
            return try LibArchiveReader(url: url, password: password).listEntries().map { entry in
                var copy = entry
                copy.isEncrypted = encrypted.contains(entry.path)
                return copy
            }
        }
        do {
            let archive = try Archive(url: url, accessMode: .read)
            let fingerprint = ArchiveOpenCache.key(url: url)
            // Central directory đọc một lần vào RAM (cùng các Entry như iterator); vị trí từng mục
            // được nhớ để xem trước/giải nén tra thẳng, không dò lại cả archive.
            let items = archive.catalog().map { $0.map { ($0.entry, Optional($0.centralDirectoryOffset)) } }
                ?? archive.map { ($0, UInt64?.none) }
            var offsets: [String: UInt64] = [:]
            offsets.reserveCapacity(items.count)
            // Chuyển giờ DOS (mktime + lịch) tốn kém; nhiều mục dùng chung một giá trị nên nhớ theo mã DOS.
            var dosDates: [UInt32: Date] = [:]
            func dosDate(_ entry: Entry) -> Date {
                let code = entry.centralDOSCode
                if let known = dosDates[code] { return known }
                let date = ZipTimestamp.readingDOS(entry.centralDOSDate)
                dosDates[code] = date
                return date
            }
            // Ngày giờ mở rộng (UT/Unix) lấy thẳng từ extra field, cùng thứ tự ưu tiên với libarchive;
            // không có thì dùng giờ DOS theo giờ địa phương.
            let entries = items.map { entry, offset in
                var path = entry.path
                if let offset, offsets[path] == nil { offsets[path] = offset }
                let type = entry.type(decodedPath: path)
                if type == .directory, path.hasSuffix("/") {
                    path = String(path.dropLast())
                }
                let modified = Self.extendedModificationDate(central: entry.centralExtraFieldData,
                                                             local: entry.localExtraFieldData)
                    ?? dosDate(entry)
                return ArchiveEntry(
                    path: path,
                    isDirectory: type == .directory,
                    size: entry.uncompressedSize,
                    compressedSize: entry.compressedSize,
                    modifiedDate: modified,
                    checksum: entry.checksum,
                    compressionName: type == .directory ? nil
                        : (entry.isCompressed ? "Deflate" : "Stored"),
                    // Scanner hỗ trợ cả central directory thông thường và ZIP64.
                    isEncrypted: encrypted.contains(path),
                    isLink: type == .symlink
                )
            }
            if let fingerprint, items.allSatisfy({ $0.1 != nil }) {
                lookup.storeOffsets(offsets, fingerprint: fingerprint)
            }
            guard UInt64(entries.count) == archive.totalNumberOfEntriesInCentralDirectory else {
                throw ArchiveReaderError.openFailed(String(localized: "Danh mục ZIP không đầy đủ hoặc có mục không được engine hỗ trợ.", bundle:L10n.bundle, locale:L10n.locale))
            }
            guard entries.allSatisfy({ !$0.path.isEmpty }) else {
                throw ArchiveReaderError.openFailed(String(localized: "ZIP có tên tệp rỗng hoặc khai báo UTF-8 không hợp lệ.", bundle:L10n.bundle, locale:L10n.locale))
            }
            return entries
        } catch {
            throw ArchiveReaderError.openFailed(error.localizedDescription)
        }
    }

    /// Ngày sửa từ extra field: Extended Timestamp (0x5455), Info-ZIP Unix cũ (0x5855).
    /// Đọc central rồi local, trường sau ghi đè trường trước. Khớp libarchive hệ thống (đã đối chiếu):
    /// libarchive của macOS không dùng trường NTFS (0x000A) nên ở đây cũng dùng giờ DOS cho trường hợp đó.
    static func extendedModificationDate(central: Data, local: Data) -> Date? {
        var seconds: Int64?
        for data in [central, local] {
            let bytes = [UInt8](data)
            func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
            func u32(_ o: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[o + $1]) << (8 * $1) } }
            var offset = 0
            while offset + 4 <= bytes.count {
                let id = u16(offset), size = u16(offset + 2)
                let start = offset + 4, end = start + size
                guard end <= bytes.count else { break }
                switch id {
                case 0x5455 where size >= 1:
                    if bytes[start] & 0x01 != 0, size >= 5 { seconds = Int64(u32(start + 1)) }
                case 0x5855 where size >= 8:
                    seconds = Int64(u32(start + 4))
                default:
                    break
                }
                offset = end
            }
        }
        return seconds.map { Date(timeIntervalSince1970: Double($0)) }
    }

    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        try extract(entry: entry, to: directory, cancellation: WorkCancellation())
    }

    func extract(entry: ArchiveEntry, to directory: URL, cancellation: WorkCancellation) throws -> URL {
        try ExtractionPlan.validate(entry.path)
        try cancellation.check()
        let dest = directory.appendingPathComponent(entry.path)
        guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
        if entry.isDirectory {
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
            return dest
        }
        if isEncryptedArchive {
            guard let password, !password.isEmpty else { throw ArchiveReaderError.authRequired }
            return try LibArchiveReader(url: url, password: password).extract(entry: entry, to: directory, cancellation: cancellation)
        }
        let archive = try Archive(url: url, accessMode: .read)
        try Self.write(zipEntry(entry.path, in: archive), of: archive, entry: entry, to: dest, check: cancellation.check)
        return dest
    }

    /// Một lượt: quét mã hóa một lần, tra mục theo bảng vị trí. Mỗi mục ZIP nén độc lập nên được giải nén
    /// song song trên các nhân; kết quả vẫn được giao tuần tự đúng thứ tự `entries`, nên báo cáo,
    /// mục lỗi và Hủy giống hệt cách làm từng tệp.
    func extractBatch(_ entries: [ArchiveEntry], to directory: URL, cancellation: WorkCancellation,
                      willExtract: (ArchiveEntry) throws -> Void,
                      didExtract: (ArchiveEntry, URL) throws -> Void) throws {
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty else { return }
        if isEncryptedArchive {
            guard let password, !password.isEmpty else {
                if let first = files.first { try willExtract(first) }
                throw ArchiveReaderError.authRequired
            }
            return try LibArchiveReader(url: url, password: password).extractBatch(
                files, to: directory, cancellation: cancellation, willExtract: willExtract, didExtract: didExtract)
        }
        let archive = try Archive(url: url, accessMode: .read)
        let offsets = lookup.centralOffsets(url: url, archive: archive)
        @Sendable func produce(_ entry: ArchiveEntry, from archive: Archive, check: () throws -> Void) throws -> URL {
            try check()
            try ExtractionPlan.validate(entry.path)
            guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
            let dest = directory.appendingPathComponent(entry.path)
            var found = offsets?[entry.path].flatMap { archive.entry(atCentralDirectoryOffset: $0) }
            if found?.path != entry.path { found = archive[entry.path] }
            try Self.write(found, of: archive, entry: entry, to: dest, check: check)
            return dest
        }
        // Hai tên chỉ khác hoa/thường trùng chỗ trong thư mục tạm: phải giao xong tệp trước mới ghi được tệp sau.
        let distinct = Set(files.map { $0.path.precomposedStringWithCanonicalMapping.lowercased() }).count == files.count
        let workers = distinct ? min(files.count, max(1, min(8, ProcessInfo.processInfo.activeProcessorCount))) : 1
        guard workers > 1 else {
            for entry in files {
                try willExtract(entry)
                try didExtract(entry, try produce(entry, from: archive, check: cancellation.check))
            }
            return
        }
        let queue = OrderedExtraction(sizes: files.map(\.size))
        let group = DispatchGroup()
        for _ in 0..<workers {
            DispatchQueue.global(qos: .userInitiated).async(group: group) { [url] in
                // Mỗi luồng có con trỏ đọc riêng trên tệp nén.
                let own = Result { try Archive(url: url, accessMode: .read) }
                while let index = queue.claim() {
                    queue.finish(index, Result {
                        try produce(files[index], from: try own.get()) {
                            try cancellation.check()
                            if queue.isStopped { throw CancellationError() }
                        }
                    })
                }
            }
        }
        // Chờ mọi luồng dừng hẳn trước khi trả về: nơi gọi sẽ xóa thư mục tạm.
        defer { queue.stop(); group.wait() }
        for (index, entry) in files.enumerated() {
            try cancellation.check()
            try willExtract(entry)
            try didExtract(entry, try queue.result(index).get())
            queue.release(index)
        }
    }

    /// Đọc thẳng vào RAM qua vị trí đã biết, kiểm tra CRC32 và dung lượng như khi ghi ra đĩa.
    func extractData(entry: ArchiveEntry, cancellation: WorkCancellation) throws -> Data {
        try ExtractionPlan.validate(entry.path)
        guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
        if isEncryptedArchive {
            guard let password, !password.isEmpty else { throw ArchiveReaderError.authRequired }
            return try LibArchiveReader(url: url, password: password).extractData(entry: entry, cancellation: cancellation)
        }
        let archive = try Archive(url: url, accessMode: .read)
        guard let found = zipEntry(entry.path, in: archive), found.type == .file else {
            throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy tệp thông thường: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale))
        }
        var data = Data()
        data.reserveCapacity(Int(min(found.uncompressedSize, 64 * 1024 * 1024)))
        let checksum = try archive.extract(found, bufferSize: 262_144) { chunk in
            try cancellation.check()
            data.append(chunk)
        }
        guard checksum == found.checksum, UInt64(data.count) == found.uncompressedSize else {
            throw ArchiveReaderError.extractionFailed(String(localized: "CRC32 hoặc dung lượng không khớp: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale))
        }
        return data
    }

    /// Ghi một mục ZIP thường ra `dest`, kiểm tra CRC32 và dung lượng.
    private static func write(_ found: Entry?, of archive: Archive, entry: ArchiveEntry, to dest: URL,
                              check: () throws -> Void) throws {
        guard let zipEntry = found, zipEntry.type == .file else {
            throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy tệp thông thường: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale))
        }
        let output = try createExclusiveFileMakingParent(at: dest)
        defer { try? output.close() }
        var count: UInt64 = 0
        let checksum = try archive.extract(zipEntry, bufferSize: bufferSize(for: zipEntry)) { chunk in
            try check()
            count += UInt64(chunk.count)
            try output.write(contentsOf: chunk)
        }
        guard checksum == zipEntry.checksum, count == zipEntry.uncompressedSize else {
            throw ArchiveReaderError.extractionFailed(String(localized: "CRC32 hoặc dung lượng không khớp: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale))
        }
        let attributes = zipEntry.fileAttributes
        try applyMetadata(to: output, permissions: (attributes[.posixPermissions] as? NSNumber)?.uint16Value,
                          modified: entry.modifiedDate ?? attributes[.modificationDate] as? Date)
    }

    /// Bộ đệm vừa đủ cho tệp nhỏ (không cấp 256 KB cho tệp vài KB), tối đa 256 KB.
    static func bufferSize(for entry: Entry) -> Int {
        Int(min(262_144, max(4096, max(entry.compressedSize, entry.uncompressedSize).addingReportingOverflow(64).partialValue)))
    }

    func extractAll(to directory: URL) throws {
        try extractAllBatched(to: directory)
    }
}

/// Bộ nhớ dùng chung của một `ZipArchiveReader`: tập mục mã hóa và vị trí central directory của từng mục.
/// Gắn với dấu vân tay tệp (thiết bị, inode, dung lượng, mtime, ctime): tệp đổi thì tự tính lại.
final class ZipLookup: @unchecked Sendable {
    private let lock = NSLock()
    private var encrypted: (key: String, paths: Set<String>)?
    private var offsets: (key: String, map: [String: UInt64])?

    func encryptedPaths(url: URL) -> Set<String> {
        guard let key = ArchiveOpenCache.key(url: url) else { return ZipArchiveReader.encryptedPaths(url) }
        lock.lock(); defer { lock.unlock() }
        if let encrypted, encrypted.key == key { return encrypted.paths }
        let paths = ZipArchiveReader.encryptedPaths(url)
        if ArchiveOpenCache.key(url: url) == key { encrypted = (key, paths) }
        return paths
    }

    func storeOffsets(_ map: [String: UInt64], fingerprint: String) {
        lock.lock(); offsets = (fingerprint, map); lock.unlock()
    }

    func invalidateOffsets() {
        lock.lock(); offsets = nil; lock.unlock()
    }

    /// Vị trí bản ghi của mục đầu tiên có đường dẫn này. Chưa có bảng (ví dụ mở từ snapshot cache)
    /// thì dựng một lần bằng một lượt đọc central directory; các lần sau tra hằng số.
    func centralOffset(for path: String, url: URL, archive: Archive) -> UInt64? {
        centralOffsets(url: url, archive: archive)?[path]
    }

    /// Cả bảng vị trí, lấy một lần cho lượt giải nén nhiều tệp.
    func centralOffsets(url: URL, archive: Archive) -> [String: UInt64]? {
        guard let key = ArchiveOpenCache.key(url: url) else { return nil }
        lock.lock(); defer { lock.unlock() }
        if offsets?.key != key {
            guard let items = archive.catalog() else { return nil }
            var map: [String: UInt64] = [:]
            map.reserveCapacity(items.count)
            for item in items {
                let itemPath = item.entry.path
                if map[itemPath] == nil { map[itemPath] = item.centralDirectoryOffset }
            }
            guard ArchiveOpenCache.key(url: url) == key else { return nil }
            offsets = (key, map)
        }
        return offsets?.map
    }
}

/// Điều phối giải nén song song nhưng giao kết quả theo thứ tự: các luồng nhận việc theo thứ tự tăng dần,
/// chỉ chạy trước nơi nhận một đoạn có giới hạn (số tệp và dung lượng) để thư mục tạm không phình.
final class OrderedExtraction: @unchecked Sendable {
    private static let window = 128
    private static let byteBudget: UInt64 = 1024 * 1024 * 1024
    private let condition = NSCondition()
    private let sizes: [UInt64]
    private var results: [Int: Result<URL, Error>] = [:]
    private var next = 0, released = 0
    private var pendingBytes: UInt64 = 0
    private var stopped = false, failed = false

    init(sizes: [UInt64]) { self.sizes = sizes }

    var isStopped: Bool { condition.lock(); defer { condition.unlock() }; return stopped }

    /// Mục kế tiếp cần giải nén; nil khi hết việc, đã dừng hoặc một mục trước đó đã lỗi.
    func claim() -> Int? {
        condition.lock(); defer { condition.unlock() }
        while !stopped, !failed, next < sizes.count {
            let size = min(sizes[next], Self.byteBudget)
            if next == released || (next - released < Self.window && pendingBytes + size <= Self.byteBudget) {
                pendingBytes += size
                next += 1
                return next - 1
            }
            condition.wait()
        }
        return nil
    }

    func finish(_ index: Int, _ result: Result<URL, Error>) {
        condition.lock(); defer { condition.unlock() }
        results[index] = result
        if case .failure = result { failed = true }
        condition.broadcast()
    }

    func result(_ index: Int) -> Result<URL, Error> {
        condition.lock(); defer { condition.unlock() }
        while true {
            if let result = results.removeValue(forKey: index) { return result }
            condition.wait()
        }
    }

    func release(_ index: Int) {
        condition.lock(); defer { condition.unlock() }
        released = index + 1
        pendingBytes -= min(sizes[index], Self.byteBudget)
        condition.broadcast()
    }

    func stop() { condition.lock(); stopped = true; condition.broadcast(); condition.unlock() }
}

// MARK: - Cache mở archive (key theo path + mtime + size)
/// Cache danh mục và chỉ mục đã chuẩn bị; giới hạn cả số archive và số mục.
enum ArchiveOpenCache {
    struct Hit: Sendable {
        var entries: [ArchiveEntry]
        var format: ArchiveFormat?
        var index: ArchiveBrowserIndex
    }

    private static var store: [String: Hit] = [:]
    private static var order: [String] = []
    /// Tổng số mục + thư mục của các snapshot đang giữ (không cộng lại cả cache mỗi lần thêm).
    private static var totalCost = 0
    private static func cost(_ hit: Hit) -> Int { hit.entries.count + hit.index.directoryPaths.count }
    private static let lock = NSLock()

    static func key(url: URL) -> String? {
        let path = url.resolvingSymlinksInPath().standardized.path
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        // ctime bắt cả sửa nội dung giữ lại mtime/độ dài và thay thế file tại cùng path.
        return "\(path)|\(info.st_dev)|\(info.st_ino)|\(info.st_size)|\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)|\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)"
    }

    static func lookup(url: URL) -> Hit? {
        guard let k = key(url: url) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let hit = store[k] else { return nil }
        order.removeAll { $0 == k }
        order.append(k)
        return hit
    }

    static func store(url: URL, hit: Hit, expectedKey: String) {
        guard let k = key(url: url), k == expectedKey else { return }
        lock.lock()
        defer { lock.unlock() }
        // Không giữ snapshot lớn vô hạn; không chứa dữ liệu tài liệu/mật khẩu.
        let added = cost(hit)
        guard added <= 100_000 else { return }
        order.removeAll { $0 == k }
        order.append(k)
        if let previous = store.updateValue(hit, forKey: k) { totalCost -= cost(previous) }
        totalCost += added
        while order.count > 5 || totalCost > 100_000 {
            if let evicted = store.removeValue(forKey: order.removeFirst()) { totalCost -= cost(evicted) }
        }
    }

    static func invalidate(url: URL) {
        guard let k = key(url: url) else { return }
        lock.lock()
        defer { lock.unlock() }
        if let removed = store.removeValue(forKey: k) { totalCost -= cost(removed) }
        order.removeAll(where: { $0 == k })
    }
}


// MARK: - Công cụ ngoài

/// Tìm binary ngoài: ưu tiên thư mục override trong Cài đặt, rồi /opt/homebrew, /usr/local, /usr/bin, PATH.
enum ExternalTool {
    static var overrideDir: String {
        UserDefaults.standard.string(forKey: "toolDirOverride") ?? ""
    }

    static func find(_ names: String...) -> URL? {
        let mode=UserDefaults.standard.string(forKey:"externalToolSearch")
        let custom=overrideDir.trimmingCharacters(in:.whitespacesAndNewlines)
        let system=["/opt/homebrew/bin","/usr/local/bin","/opt/local/bin","/usr/bin"]
        let environment=(ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator:":").map(String.init).filter { $0.hasPrefix("/") }
        let candidates=mode == "custom" ? (custom.isEmpty ? [] : [custom]) : ((mode == nil && !custom.isEmpty ? [custom] : []) + system + environment)
        var seen=Set<String>()
        let directories=candidates.filter { seen.insert($0).inserted }
        // No subprocess or nested run loop during SwiftUI view evaluation.
        for name in names {
            for directory in directories {
                let url=URL(fileURLWithPath:directory).appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath:url.path) { return url }
            }
        }
        return nil
    }

    @discardableResult
    /// `onOutput` nhận từng đoạn stdout/stderr ngay khi công cụ in ra (ví dụ báo từng tệp xong).
    /// Nếu nó ném lỗi, tiến trình con bị dừng và lỗi đó được ném lại sau khi thu dọn.
    static func run(_ tool: URL, args: [String], currentDirectory: URL? = nil, inputData: Data? = nil, cancellation: WorkCancellation = WorkCancellation(),
                    onOutput: (Data) throws -> Void = { _ in }) throws -> (output: String, status: Int32) {
        try cancellation.check()
        // Foundation Process converts arguments through filesystem representation on macOS,
        // decomposing Unicode filenames/passwords. posix_spawn preserves their UTF-8 bytes.
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting.fileDescriptor
        let reader = pipe.fileHandleForReading.fileDescriptor
        let inputPipe = inputData == nil ? nil : Pipe()
        let null = open("/dev/null", O_RDONLY)
        guard null >= 0 else { throw POSIXError(.EIO) }
        defer { close(null) }
        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw POSIXError(.EIO) }
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, writer, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, writer, STDERR_FILENO)
        posix_spawn_file_actions_adddup2(&actions, inputPipe?.fileHandleForReading.fileDescriptor ?? null, STDIN_FILENO)
        posix_spawn_file_actions_addclose(&actions, reader)
        posix_spawn_file_actions_addclose(&actions, writer)
        posix_spawn_file_actions_addclose(&actions, null)
        if let inputPipe {
            posix_spawn_file_actions_addclose(&actions, inputPipe.fileHandleForReading.fileDescriptor)
            posix_spawn_file_actions_addclose(&actions, inputPipe.fileHandleForWriting.fileDescriptor)
        }
        if let currentDirectory {
            let status = posix_spawn_file_actions_addchdir(&actions, currentDirectory.path)
            guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: status) ?? .EIO) }
        }
        var arguments = ([tool.path] + args).map { strdup($0) } + [nil]
        var environment = ProcessInfo.processInfo.environment.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer { for pointer in arguments + environment { free(pointer) } }
        var pid: pid_t = 0
        let spawnStatus = posix_spawn(&pid, tool.path, &actions, nil, &arguments, &environment)
        guard spawnStatus == 0 else { throw POSIXError(POSIXErrorCode(rawValue: spawnStatus) ?? .EIO) }
        try pipe.fileHandleForWriting.close()
        if let inputPipe, let inputData {
            try inputPipe.fileHandleForReading.close()
            _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? inputPipe.fileHandleForWriting.write(contentsOf: inputData)
            try? inputPipe.fileHandleForWriting.close()
        }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        let stateLock = NSLock()
        var running = true
        var aborted = false
        var cancellationTicks = 0
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler {
            stateLock.lock(); defer { stateLock.unlock() }
            if (cancellation.isCancelled || aborted) && running {
                cancellationTicks += 1
                kill(pid, cancellationTicks >= 10 ? SIGKILL : SIGTERM)
            }
        }
        timer.resume()
        var data = Data()
        var outputError: Error?
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
            guard outputError == nil else { continue }
            do { try onOutput(chunk) } catch {
                outputError = error
                stateLock.lock(); aborted = true; if running { kill(pid, SIGTERM) }; stateLock.unlock()
            }
        }
        // Keep the child PID unreaped until the cancellation handler is disabled.
        stateLock.lock(); running = false; stateLock.unlock()
        timer.cancel()
        var exitStatus: Int32 = 0
        while waitpid(pid, &exitStatus, 0) == -1 {
            if errno != EINTR { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        if let outputError { throw outputError }
        try cancellation.check()
        let signal = exitStatus & 0x7f
        let status = signal == 0 ? (exitStatus >> 8) & 0xff : 128 + signal
        return (String(data: data, encoding: .utf8) ?? "", status)
    }

}

// MARK: - RAR (qua lsar / unar)

private struct LsarEntry: Decodable {
    var XADFileName: String
    var XADFileSize: UInt64?
    var XADCompressedSize: UInt64?
    var XADIsDirectory: Bool?
    var XADIsEncrypted: Bool?
    var XADIsLink: Bool?
    var XADLinkDestination: String?
    var XADCompressionName: String?
    var RAR5CRC32: UInt32?
    var XADIndex: Int?
    var XADLastModificationDate: String?
}

private struct LsarOutput: Decodable {
    var lsarContents: [LsarEntry]
}

private let lsarDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
    return f
}()

/// Parse chung output JSON của `lsar -j` (dùng cho RAR và ZIP mã hóa).
func parseLsarListing(_ output: String) throws -> [ArchiveEntry] {
    guard let data = output.data(using: .utf8),
          let decoded = try? JSONDecoder().decode(LsarOutput.self, from: data) else {
        throw ArchiveReaderError.openFailed(String(localized: "Không phân tích được kết quả từ lsar.", bundle:L10n.bundle, locale:L10n.locale))
    }
    return decoded.lsarContents.map { item in
        var path = item.XADFileName
        // Chuẩn hoá: bỏ "./" đầu và "/" cuối của thư mục.
        if path.hasPrefix("./") { path = String(path.dropFirst(2)) }
        if path.hasSuffix("/") { path = String(path.dropLast()) }
        let isDir = item.XADIsDirectory ?? false
        let date: Date? = item.XADLastModificationDate.flatMap { lsarDateFormatter.date(from: $0) }
        return ArchiveEntry(
            path: path,
            isDirectory: isDir,
            size: item.XADFileSize ?? 0,
            compressedSize: item.XADCompressedSize ?? 0,
            modifiedDate: date,
            checksum: item.RAR5CRC32,
            compressionName: isDir ? nil : item.XADCompressionName,
            isEncrypted: item.XADIsEncrypted,
            archiveIndex: item.XADIndex,
            isLink: item.XADIsLink == true || item.XADLinkDestination != nil
        )
    }
    .filter { !$0.path.isEmpty && $0.path != "." }
}

struct RarArchiveReader: ArchiveReader {
    let url: URL
    var password: String? { didSet { if password != oldValue { initialListing.clear() } } }
    let lsarURL: URL
    let unarURL: URL
    /// Kết quả `lsar -j` của lượt kiểm tra khi mở, dùng một lần nếu tệp chưa đổi.
    private let initialListing = ListingOutput()

    init(url: URL, password: String? = nil) throws {
        guard let lsar = ExternalTool.find("lsar"),
              let unar = ExternalTool.find("unar") else {
            throw ArchiveReaderError.missingTool(name: "lsar / unar", installHint: "brew install unar")
        }
        // Kiểu cũ (.r00, .r01…): phải mở từ tập đầu (.rar). Tự chuyển nếu thấy.
        let first = Self.firstVolume(siblingOf: url)
        // Kiểm tra mở được archive ngay từ đầu để báo lỗi sớm.
        var args = ["-j"]
        if let pw = password, !pw.isEmpty { args += ["-p", pw] }
        args += [first.path]
        let (output, status) = try ExternalTool.run(lsar, args: args)
        guard status == 0, output.contains("lsarContents") else {
            if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
            throw ArchiveReaderError.openFailed(output.isEmpty ? "lsar không đọc được file." : output)
        }
        self.url = first
        self.password = password
        self.lsarURL = lsar
        self.unarURL = unar
        // Lượt kiểm tra đã đọc đủ danh mục: giữ lại để lần liệt kê đầu không chạy lsar lần nữa.
        if let key = ArchiveOpenCache.key(url: first) { initialListing.store(output, key: key) }
    }

    /// Tìm tập đầu (.rar) khi user mở nhầm tập giữa kiểu cũ (.r00, .r01…).
    static func firstVolume(siblingOf url: URL) -> URL {
        let name = url.lastPathComponent
        guard name.range(of: #"\.r\d\d$"#, options: [.regularExpression, .caseInsensitive]) != nil else {
            return url
        }
        let base = String(name.prefix(name.count - 4))
        let dir = url.deletingLastPathComponent()
        for cand in [base + ".rar", base + ".RAR"] {
            let u = dir.appendingPathComponent(cand)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return url
    }

    private func lsarArgs(_ extra: [String] = []) -> [String] {
        var args = ["-j"]
        if let pw = password, !pw.isEmpty { args += ["-p", pw] }
        return args + extra + [url.path]
    }

    private func unarArgs(_ extra: [String] = []) -> [String] {
        // unar: [options] archive [files...] — archive PHẢI đứng trước files.
        var args = ["-D", "-f", "-q"]
        if let pw = password, !pw.isEmpty { args += ["-p", pw] }
        return args + [url.path] + extra
    }

    func listEntries() throws -> [ArchiveEntry] {
        if let key = ArchiveOpenCache.key(url: url), let output = initialListing.take(key: key) {
            return try parseLsarListing(output)
        }
        let (output, status) = try ExternalTool.run(lsarURL, args: lsarArgs())
        guard status == 0 else {
            if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
            throw ArchiveReaderError.openFailed(output)
        }
        return try parseLsarListing(output)
    }

    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        try extract(entry: entry, to: directory, cancellation: WorkCancellation())
    }
    func extract(entry: ArchiveEntry, to directory: URL, cancellation: WorkCancellation) throws -> URL {
        try ExtractionPlan.validate(entry.path)
        guard !entry.isLink else { throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale)) }
        // -o: thư mục đích; -D: không tạo thư mục chứa theo tên archive.
        // Ưu tiên -i (index): Swift Process phân rã Unicode args (NFC→NFD)
        // nên truyền tên file tiếng Việt thường không khớp — index thì luôn đúng.
        var fileArgs = [entry.path]
        if let idx = entry.archiveIndex {
            fileArgs = ["-i", "\(idx)"]
        }
        let (output, status) = try ExternalTool.run(
            unarURL, args: ["-o", directory.path] + unarArgs(fileArgs), cancellation: cancellation)
        guard status == 0 else {
            if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
            throw ArchiveReaderError.extractionFailed(output)
        }
        // unar có thể chuẩn hoá Unicode tên file (NFC→NFD): định vị thay vì so byte.
        guard let found = ArchiveFileLocator.produced(relativePath: entry.path, in: directory) else {
            throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy file sau khi giải nén.", bundle:L10n.bundle, locale:L10n.locale))
        }
        return found
    }

    /// Một lần gọi `unar` cho cả lô (theo chỉ số). RAR solid không phải giải nén lại phần đầu
    /// cho từng tệp, và không khởi động hàng nghìn tiến trình. `unar` in "… OK." theo thứ tự
    /// trong archive khi từng tệp xong: tệp nào xong thì chuyển giao ngay (tiến trình, Hủy vẫn chạy).
    func extractBatch(_ entries: [ArchiveEntry], to directory: URL, cancellation: WorkCancellation,
                      willExtract: (ArchiveEntry) throws -> Void,
                      didExtract: (ArchiveEntry, URL) throws -> Void) throws {
        let files = entries.filter { !$0.isDirectory }
        for entry in files {
            try ExtractionPlan.validate(entry.path)
            guard !entry.isLink else {
                try willExtract(entry)
                throw ArchiveReaderError.extractionFailed(String(localized: "Không giải nén liên kết: \(entry.path)", bundle:L10n.bundle, locale:L10n.locale))
            }
        }
        // Mục thiếu chỉ số (hiếm) đi theo đường từng tệp như trước.
        let indexed = files.filter { $0.archiveIndex != nil }.sorted { $0.archiveIndex! < $1.archiveIndex! }
        for entry in files where entry.archiveIndex == nil {
            try cancellation.check()
            try willExtract(entry)
            let work = directory.appendingPathComponent("item-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try didExtract(entry, try extract(entry: entry, to: work, cancellation: cancellation))
        }
        // Giới hạn độ dài dòng lệnh: tối đa 20.000 chỉ số mỗi lần gọi.
        for start in stride(from: 0, to: indexed.count, by: 20_000) {
            let chunk = Array(indexed[start..<min(start + 20_000, indexed.count)])
            try cancellation.check()
            let work = directory.appendingPathComponent("unar-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            var delivered = Set<Int>()
            var reported = 0
            var pending = Data()
            /// Chỉ chuyển giao khi tệp đã có đủ dung lượng khai báo; sai lệch thì để bước đối chiếu cuối xử lý.
            func deliver(_ position: Int) throws {
                let entry = chunk[position]
                guard !delivered.contains(position),
                      let found = ArchiveFileLocator.existing(relativePath: entry.path, in: work),
                      let size = (try? FileManager.default.attributesOfItem(atPath: found.path))?[.size] as? NSNumber,
                      size.uint64Value == entry.size else { return }
                try willExtract(entry)
                try didExtract(entry, found)
                delivered.insert(position)
            }
            var args = ["-o", work.path, "-D", "-f"]
            if let pw = password, !pw.isEmpty { args += ["-p", pw] }
            args += [url.path, "-i"] + chunk.map { String($0.archiveIndex!) }
            let (output, status) = try ExternalTool.run(unarURL, args: args, cancellation: cancellation) { data in
                pending.append(data)
                while let newline = pending.firstIndex(of: 0x0A) {
                    let line = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
                    pending.removeSubrange(pending.startIndex...newline)
                    guard line.hasPrefix("  "), line.hasSuffix("... OK.") else { continue }
                    if reported < chunk.count { try deliver(reported) }
                    reported += 1
                }
            }
            let firstMissing = chunk.indices.first { !delivered.contains($0) }
            guard status == 0 else {
                if let firstMissing { try willExtract(chunk[firstMissing]) }
                if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
                throw ArchiveReaderError.extractionFailed(output)
            }
            // Đối chiếu cuối: mọi tệp được yêu cầu phải có mặt, kể cả khi không đếm được dòng in ra.
            for position in chunk.indices where !delivered.contains(position) {
                try cancellation.check()
                let entry = chunk[position]
                try willExtract(entry)
                guard let found = ArchiveFileLocator.existing(relativePath: entry.path, in: work) else {
                    throw ArchiveReaderError.extractionFailed(String(localized: "Không tìm thấy file sau khi giải nén.", bundle:L10n.bundle, locale:L10n.locale))
                }
                try didExtract(entry, found)
                delivered.insert(position)
            }
        }
    }

    func extractAll(to directory: URL) throws {
        let (output, status) = try ExternalTool.run(
            unarURL, args: ["-o", directory.path] + unarArgs())
        guard status == 0 else {
            if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
            throw ArchiveReaderError.extractionFailed(output)
        }
    }
}

/// Giữ đầu ra danh mục của lượt mở cho đúng một lần dùng, gắn với dấu vân tay tệp.
final class ListingOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var value: (key: String, output: String)?
    func store(_ output: String, key: String) { lock.lock(); value = (key, output); lock.unlock() }
    func clear() { lock.lock(); value = nil; lock.unlock() }
    func take(key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let value, value.key == key else { return nil }
        self.value = nil
        return value.output
    }
}

// TAR/7Z use LibArchiveReader: metadata first, streaming extraction on demand.
