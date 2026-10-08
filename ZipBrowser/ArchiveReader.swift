import Foundation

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

    /// Định dạng chỉ đọc (không tạo mới / thêm file được).
    var isReadOnly: Bool {
        self != .zip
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
            return "Định dạng file không được hỗ trợ (zip, rar, 7z, tar.gz…)."
        case .openFailed(let msg):
            return "Không mở được archive: \(msg)"
        case .missingTool(let name, let hint):
            return "Thiếu công cụ '\(name)'.\nCài đặt bằng lệnh: \(hint)"
        case .extractionFailed(let msg):
            return "Giải nén thất bại: \(msg)"
        case .authRequired:
            return "Archive này cần mật khẩu để mở."
        }
    }
}

/// Định vị file đã giải nén trong thư mục.
/// Lý do: unar chuẩn hoá tên file Unicode khi ghi đĩa (VD NFC→NFD),
/// nên so sánh byte (fileExists) có thể sai với tên tiếng Việt.
/// So sánh `==` của Swift theo tương đương chuẩn nên khớp cả 2 dạng.
enum ArchiveFileLocator {
    /// File đã có trong cache: khớp chính xác trước, rồi tương đương chuẩn.
    static func existing(relativePath: String, in dir: URL) -> URL? {
        let exact = dir.appendingPathComponent(relativePath)
        if FileManager.default.fileExists(atPath: exact.path) { return exact }
        guard let subs = try? FileManager.default.subpathsOfDirectory(atPath: dir.path) else { return nil }
        // Bỏ qua thư mục, chỉ xét file.
        for rel in subs where rel == relativePath {
            var isDir: ObjCBool = false
            let full = dir.appendingPathComponent(rel).path
            if FileManager.default.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue {
                return dir.appendingPathComponent(rel)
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

/// Chuẩn chung cho mọi bộ đọc archive.
protocol ArchiveReader: Sendable {    var password: String? { get set }
    /// Liệt kê toàn bộ entries trong archive.
    func listEntries() throws -> [ArchiveEntry]
    /// Giải nén 1 entry ra thư mục đích, trả về URL file kết quả.
    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL
    /// Giải nén toàn bộ archive ra thư mục đích.
    func extractAll(to directory: URL) throws
}

func makeArchiveReader(for url: URL, password: String? = nil) throws -> ArchiveReader {
    guard let format = ArchiveFormat(url: url) else {
        throw ArchiveReaderError.unsupportedFormat
    }
    switch format {
    case .zip: return try ZipArchiveReader(url: url, password: password)
    case .rar: return try RarArchiveReader(url: url, password: password)
    case .sevenZip, .tarball: return try BsdtarReader(url: url, password: password)
    }
}

/// Output của tool ngoài có dấu hiệu đòi mật khẩu / sai mật khẩu không.
/// (Chỉ gọi khi tool đã báo lỗi — tránh nhầm với tên file chứa chữ "password".)
func isAuthFailureOutput(_ output: String) -> Bool {
    let lower = output.lowercased()
    return lower.contains("password") || lower.contains("decrypt")
        || lower.contains("encrypted") || lower.contains("wrong")
}

// MARK: - ZIP (native, qua ZIPFoundation vendored)

/// ZIPFoundation không đọc được entry mã hóa (bỏ qua khi list).
/// Với archive mã hóa, ta chuyển sang lsar/unar (đọc được ZipCrypto + mật khẩu).
struct ZipArchiveReader: ArchiveReader {
    let url: URL
    var password: String?

    init(url: URL, password: String? = nil) throws {
        self.url = url
        self.password = password
        do {
            _ = try Archive(url: url, accessMode: .read)
        } catch {
            throw ArchiveReaderError.openFailed(error.localizedDescription)
        }
    }

    /// Archive có entry mã hóa không (quét bit 0 của general purpose flag).
    var isEncryptedArchive: Bool {
        Self.hasEncryptedEntries(url)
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
                if tail[i] == sig[0], tail[i+1] == sig[1], tail[i+2] == sig[2], tail[i+3] == sig[3] {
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
            let count = u16(10)
            if count == 0xFFFF { return [] } // ZIP64: bỏ qua kiểm tra
            let cdOffset = u32(16)
            if cdOffset >= fileSize { return [] }
            // Entry dài biến đổi: 46 bytes cố định + tên + extra + comment.
            var result = Set<String>()
            var cursor = cdOffset
            func h16(_ d: Data, _ o: Int) -> UInt16 { UInt16(d[o]) | (UInt16(d[o+1]) << 8) }
            for _ in 0..<Int(count) {
                try fh.seek(toOffset: cursor)
                guard let hdr = try fh.read(upToCount: 46), hdr.count == 46 else { return result }
                guard hdr[0] == 0x50, hdr[1] == 0x4B, hdr[2] == 0x01, hdr[3] == 0x02 else { return result }
                let nameLen = Int(h16(hdr, 28))
                let extraLen = Int(h16(hdr, 30))
                let commentLen = Int(h16(hdr, 32))
                try fh.seek(toOffset: cursor + 46)
                guard let nameData = try fh.read(upToCount: nameLen), nameData.count == nameLen else { return result }
                let name = String(data: nameData, encoding: .utf8)
                    ?? String(data: nameData, encoding: .isoLatin1) ?? ""
                if h16(hdr, 8) & 1 == 1, !name.isEmpty {
                    result.insert(name.hasSuffix("/") ? String(name.dropLast()) : name)
                }
                cursor += 46 + UInt64(nameLen + extraLen + commentLen)
                if cursor >= fileSize { break }
            }
            return result
        } catch {
            return []
        }
    }

    private var lsarURL: URL? { ExternalTool.find("lsar") }
    private var unarURL: URL? { ExternalTool.find("unar") }

    private func lsarArgs(_ extra: [String] = []) -> [String] {
        var args = ["-j"]
        if let pw = password, !pw.isEmpty { args += ["-p", pw] }
        return args + extra + [url.path]
    }

    /// Index của entry theo `lsar` (để dùng `unar -i`, tránh lỗi Unicode args).
    private func lsarIndex(for entryPath: String) -> Int? {
        guard let lsar = lsarURL ?? ExternalTool.find("lsar"),
              let (output, status) = try? ExternalTool.run(lsar, args: lsarArgs()),
              status == 0,
              let items = try? parseLsarListing(output) else { return nil }
        return items.first(where: { $0.path == entryPath })?.archiveIndex
    }

    func listEntries() throws -> [ArchiveEntry] {
        // Archive mã hóa: ZIPFoundation liệt kê thiếu → dùng lsar.
        if isEncryptedArchive, let lsar = lsarURL {
            let (output, status) = try ExternalTool.run(lsar, args: lsarArgs())
            guard status == 0 else {
                if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
                throw ArchiveReaderError.openFailed(output)
            }
            return try parseLsarListing(output)
        }
        do {
            let archive = try Archive(url: url, accessMode: .read)
            let encrypted = Self.encryptedPaths(url)
            return archive.map { entry in
                var path = entry.path
                if entry.type == .directory, path.hasSuffix("/") {
                    path = String(path.dropLast())
                }
                let modified = entry.fileAttributes[.modificationDate] as? Date
                return ArchiveEntry(
                    path: path,
                    isDirectory: entry.type == .directory,
                    size: entry.uncompressedSize,
                    compressedSize: entry.compressedSize,
                    modifiedDate: modified,
                    checksum: entry.checksum,
                    compressionName: entry.type == .directory ? nil
                        : (entry.isCompressed ? "Deflate" : "Stored"),
                    // Tập rỗng = không có entry mã hóa (trừ archive ZIP64 rất hiếm).
                    isEncrypted: encrypted.contains(path)
                )
            }
        } catch {
            throw ArchiveReaderError.openFailed(error.localizedDescription)
        }
    }

    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        // Giữ nguyên cấu trúc thư mục tương đối để tránh trùng tên.
        let dest = directory.appendingPathComponent(entry.path)
        // Archive mã hóa: đi thẳng qua unar.
        if isEncryptedArchive {
            return try unarExtract(entry: entry, dest: dest, directory: directory, nativeError: nil)
        }
        do {
            let archive = try Archive(url: url, accessMode: .read)
            guard let zipEntry = archive[entry.path] ?? archive[entry.path + "/"] else {
                throw ArchiveReaderError.extractionFailed("Không tìm thấy '\(entry.path)' trong archive.")
            }
            if entry.isDirectory {
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                return dest
            }
            try FileManager.default.createDirectory(
                at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            _ = try archive.extract(zipEntry, to: dest)
            return dest
        } catch let e as ArchiveReaderError {
            throw e
        } catch {
            return try unarExtract(entry: entry, dest: dest, directory: directory, nativeError: error)
        }
    }

    /// Giải nén qua unar (file mã hóa ZipCrypto / mật khẩu).
    private func unarExtract(entry: ArchiveEntry, dest: URL, directory: URL, nativeError: Error?) throws -> URL {
        guard let unar = unarURL ?? ExternalTool.find("unar") else {
            if let nativeError {
                throw ArchiveReaderError.extractionFailed(nativeError.localizedDescription)
            }
            throw ArchiveReaderError.missingTool(name: "unar", installHint: "brew install unar")
        }
        do {
            var args = ["-o", directory.path, "-D", "-f", "-q"]
            if let pw = password, !pw.isEmpty { args += ["-p", pw] }
            // Ưu tiên -i (index): Swift Process phân rã Unicode args (NFC→NFD)
            // nên truyền tên file tiếng Việt thường không khớp.
            if let idx = lsarIndex(for: entry.path) {
                args += [url.path, "-i", "\(idx)"]
            } else {
                args += [url.path, entry.path]
            }
            let (out, status) = try ExternalTool.run(unar, args: args)
            guard status == 0 else {
                if isAuthFailureOutput(out) { throw ArchiveReaderError.authRequired }
                throw ArchiveReaderError.extractionFailed(out.isEmpty ? (nativeError?.localizedDescription ?? "Giải nén thất bại.") : out)
            }
            // unar có thể chuẩn hoá Unicode tên file (NFC→NFD): định vị thay vì so byte.
            guard let found = ArchiveFileLocator.produced(relativePath: entry.path, in: directory) else {
                throw ArchiveReaderError.extractionFailed("Không tìm thấy file sau khi giải nén.")
            }
            return found
        } catch let e as ArchiveReaderError {
            throw e
        } catch {
            throw ArchiveReaderError.extractionFailed(error.localizedDescription)
        }
    }

    func extractAll(to directory: URL) throws {
        // Archive mã hóa: đi thẳng qua unar.
        if isEncryptedArchive, unarURL ?? ExternalTool.find("unar") != nil {
            return try unarExtractAll(to: directory)
        }
        do {
            let archive = try Archive(url: url, accessMode: .read)
            for entry in archive {
                var relPath = entry.path
                if relPath.hasSuffix("/") { relPath = String(relPath.dropLast()) }
                let dest = directory.appendingPathComponent(relPath)
                if entry.type == .directory {
                    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                } else {
                    try FileManager.default.createDirectory(
                        at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try FileManager.default.removeItem(at: dest)
                    }
                    _ = try archive.extract(entry, to: dest)
                }
            }
        } catch {
            // Fallback unar (file mã hóa…).
            try unarExtractAll(to: directory, nativeError: error)
        }
    }

    private func unarExtractAll(to directory: URL, nativeError: Error? = nil) throws {
        guard let unar = unarURL ?? ExternalTool.find("unar") else {
            if let nativeError {
                throw ArchiveReaderError.extractionFailed(nativeError.localizedDescription)
            }
            throw ArchiveReaderError.missingTool(name: "unar", installHint: "brew install unar")
        }
        do {
            var args = ["-o", directory.path, "-D", "-f", "-q"]
            if let pw = password, !pw.isEmpty { args += ["-p", pw] }
            args += [url.path]
            let (out, status) = try ExternalTool.run(unar, args: args)
            guard status == 0 else {
                if isAuthFailureOutput(out) { throw ArchiveReaderError.authRequired }
                throw ArchiveReaderError.extractionFailed(out.isEmpty ? (nativeError?.localizedDescription ?? "Giải nén thất bại.") : out)
            }
        } catch let e as ArchiveReaderError {
            throw e
        } catch {
            throw ArchiveReaderError.extractionFailed(error.localizedDescription)
        }
    }
}

// MARK: - Cache mở archive (key theo path + mtime + size)
/// Cache memory danh sách entries: mở lại file không đổi là tức thì (tối đa 5 file).
enum ArchiveOpenCache {
    struct Hit: Sendable {
        var entries: [ArchiveEntry]
        var format: ArchiveFormat?
    }

    private static var store: [String: Hit] = [:]
    private static var order: [String] = []
    private static let lock = NSLock()

    static func key(url: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970,
              let size = attrs[.size] as? UInt64 else { return nil }
        return "\(url.path)|\(mtime)|\(size)"
    }

    static func lookup(url: URL) -> Hit? {
        guard let k = key(url: url) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return store[k]
    }

    static func store(url: URL, entries: [ArchiveEntry], format: ArchiveFormat?) {
        guard let k = key(url: url) else { return }
        lock.lock()
        defer { lock.unlock() }
        if store[k] == nil { order.append(k) }
        store[k] = Hit(entries: entries, format: format)
        while order.count > 5, !order.isEmpty {
            store.removeValue(forKey: order.removeFirst())
        }
    }

    static func invalidate(url: URL) {
        guard let k = key(url: url) else { return }
        lock.lock()
        defer { lock.unlock() }
        store.removeValue(forKey: k)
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
        var extraDirs = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"]
        let custom = overrideDir.trimmingCharacters(in: .whitespaces)
        if !custom.isEmpty { extraDirs.insert(custom, at: 0) }
        for name in names {
            for dir in extraDirs {
                let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: url.path) { return url }
            }
            if let viaPATH = runShell("/usr/bin/which", args: [name]),
               !viaPATH.isEmpty,
               FileManager.default.isExecutableFile(atPath: viaPATH) {
                return URL(fileURLWithPath: viaPATH)
            }
        }
        return nil
    }

    @discardableResult
    static func run(_ tool: URL, args: [String]) throws -> (output: String, status: Int32) {
        let process = Process()
        process.executableURL = tool
        process.arguments = args
        // Gộp stdout+stderr vào 1 pipe duy nhất rồi đọc tới EOF trước khi đợi:
        // đọc 2 pipe riêng SAU waitUntilExit sẽ deadlock khi output > pipe buffer (~64KB,
        // vd `lsar -j` archive chục nghìn file) vì tiến trình con kẹt chờ đọc.
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(data: data, encoding: .utf8) ?? "", process.terminationStatus)
    }

    private static func runShell(_ tool: String, args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}

// MARK: - RAR (qua lsar / unar)

private struct LsarEntry: Decodable {
    var XADFileName: String
    var XADFileSize: UInt64?
    var XADCompressedSize: UInt64?
    var XADIsDirectory: Bool?
    var XADIsEncrypted: Bool?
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
        throw ArchiveReaderError.openFailed("Không phân tích được kết quả từ lsar.")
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
            archiveIndex: item.XADIndex
        )
    }
    .filter { !$0.path.isEmpty && $0.path != "." }
}

struct RarArchiveReader: ArchiveReader {
    let url: URL
    var password: String?
    let lsarURL: URL
    let unarURL: URL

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
        let (output, status) = try ExternalTool.run(lsarURL, args: lsarArgs())
        guard status == 0 else {
            if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
            throw ArchiveReaderError.openFailed(output)
        }
        return try parseLsarListing(output)
    }

    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        // -o: thư mục đích; -D: không tạo thư mục chứa theo tên archive.
        // Ưu tiên -i (index): Swift Process phân rã Unicode args (NFC→NFD)
        // nên truyền tên file tiếng Việt thường không khớp — index thì luôn đúng.
        var fileArgs = [entry.path]
        if let idx = entry.archiveIndex {
            fileArgs = ["-i", "\(idx)"]
        }
        let (output, status) = try ExternalTool.run(
            unarURL, args: ["-o", directory.path] + unarArgs(fileArgs))
        guard status == 0 else {
            if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
            throw ArchiveReaderError.extractionFailed(output)
        }
        // unar có thể chuẩn hoá Unicode tên file (NFC→NFD): định vị thay vì so byte.
        guard let found = ArchiveFileLocator.produced(relativePath: entry.path, in: directory) else {
            throw ArchiveReaderError.extractionFailed("Không tìm thấy file sau khi giải nén.")
        }
        return found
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

// MARK: - 7Z / TAR (qua bsdtar có sẵn của macOS)

///
/// Chiến lược: giải nén 1 lần vào cache, rồi liệt kê file thật trên đĩa.
/// Vừa khoẻ (không cần parse output), vừa tối ưu cho file nén solid.
///
struct BsdtarReader: ArchiveReader {
    let url: URL
    var password: String?
    let cacheDir: URL
    let bsdtarURL: URL

    /// Thư mục cache tái dùng theo key (tránh giải nén lại file không đổi).
    private static var dirCache: [String: URL] = [:]
    private static var dirOrder: [String] = []
    private static let dirLock = NSLock()

    private static func reusableDir(key: String) -> URL? {
        dirLock.lock()
        defer { dirLock.unlock() }
        guard let dir = dirCache[key],
              FileManager.default.fileExists(atPath: dir.path) else { return nil }
        return dir
    }

    private static func rememberDir(key: String, dir: URL) {
        dirLock.lock()
        defer { dirLock.unlock() }
        if dirCache[key] == nil { dirOrder.append(key) }
        dirCache[key] = dir
        while dirOrder.count > 5, !dirOrder.isEmpty {
            let old = dirOrder.removeFirst()
            if let d = dirCache.removeValue(forKey: old) {
                try? FileManager.default.removeItem(at: d)
            }
        }
    }

    init(url: URL, password: String? = nil) throws {
        guard let tool = ExternalTool.find("bsdtar") else {
            throw ArchiveReaderError.missingTool(name: "bsdtar", installHint: "công cụ hệ thống bị thiếu")
        }
        let key = ArchiveOpenCache.key(url: url)
        if let key, let reused = Self.reusableDir(key: key) {
            self.url = url
            self.password = password
            self.cacheDir = reused
            self.bsdtarURL = tool
            return
        }
        let cache = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipBrowser-bsdtar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        do {
            let (output, status) = try ExternalTool.run(tool, args: ["-xf", url.path, "-C", cache.path])
            guard status == 0 else {
                if isAuthFailureOutput(output) { throw ArchiveReaderError.authRequired }
                throw ArchiveReaderError.openFailed(output.isEmpty ? "bsdtar không đọc được file." : output)
            }
        } catch {
            try? FileManager.default.removeItem(at: cache)
            throw error
        }
        // /tmp và /var là symlink — resolve để tính path tương đối chính xác.
        let resolved = cache.resolvingSymlinksInPath()
        if let key { Self.rememberDir(key: key, dir: resolved) }
        self.url = url
        self.password = password
        self.cacheDir = resolved
        self.bsdtarURL = tool
    }

    func listEntries() throws -> [ArchiveEntry] {
        var result: [ArchiveEntry] = []
        let fm = FileManager.default
        // subpathsOfDirectory trả path TƯƠNG ĐỐI sẵn — miễn nhiễm symlink (/tmp, /var).
        guard let relPaths = try? fm.subpathsOfDirectory(atPath: cacheDir.path) else { return [] }
        for rel in relPaths.sorted() {
            let full = cacheDir.appendingPathComponent(rel).path
            guard let attrs = try? fm.attributesOfItem(atPath: full) else { continue }
            let isDir = (attrs[.type] as? FileAttributeType) == .typeDirectory
            let size = UInt64((attrs[.size] as? NSNumber)?.uint64Value ?? 0)
            result.append(ArchiveEntry(
                path: rel,
                isDirectory: isDir,
                size: isDir ? 0 : size,
                compressedSize: 0, // tar/7z không cho biết dung lượng nén từng file
                modifiedDate: attrs[.modificationDate] as? Date,
                isEncrypted: false // giải nén được ở init = không mã hóa
            ))
        }
        return result
    }

    private func cachedURL(for entry: ArchiveEntry) -> URL {
        cacheDir.appendingPathComponent(entry.path)
    }

    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        let src = cachedURL(for: entry)
        guard FileManager.default.fileExists(atPath: src.path) else {
            throw ArchiveReaderError.extractionFailed("Không tìm thấy '\(entry.path)' trong archive.")
        }
        let dest = directory.appendingPathComponent(entry.path)
        if entry.isDirectory {
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
            return dest
        }
        try FileManager.default.createDirectory(
            at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.copyItem(at: src, to: dest)
        return dest
    }

    func extractAll(to directory: URL) throws {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)) ?? []
        for src in items {
            let dest = directory.appendingPathComponent(src.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: src, to: dest)
        }
    }
}
