import Foundation

/// Giải nén nhanh 1 archive ra thư mục cùng tên nằm cạnh file gốc.
/// Dùng bởi: Finder Service (menu chuột phải) và nút "Giải nén tất cả".
enum QuickExtractor {
    /// Thư mục đích: tên file bỏ phần mở rộng, đặt cạnh archive. Tránh trùng tên kiểu Finder.
    static func outputDirectory(for archive: URL) -> URL {
        outputDirectory(for: archive, in: archive.deletingLastPathComponent())
    }

    static func outputDirectory(for archive: URL, in parent: URL) -> URL {
        var base = archive.lastPathComponent
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tbz2", ".txz"] {
            if base.lowercased().hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                break
            }
        }
        if base == archive.lastPathComponent { base = (base as NSString).deletingPathExtension }
        var candidate = parent.appendingPathComponent(base, isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: candidate.path) { return candidate }
        var i = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(base) \(i)", isDirectory: true)
            i += 1
        }
        return candidate
    }

    /// Entry an toàn: đường dẫn tương đối, không thoát ra ngoài thư mục đích.
    static func isSafeEntry(_ entry: ArchiveEntry) -> Bool {
        let path = entry.path
        if path.isEmpty || path.hasPrefix("/") || path.hasPrefix("~") { return false }
        return !path.split(separator: "/").contains("..")
    }

    /// Bỏ metadata do macOS sinh ra (__MACOSX, AppleDouble `._`, .DS_Store).
    static func isWantedEntry(_ entry: ArchiveEntry) -> Bool {
        let comps = entry.path.split(separator: "/").map(String.init)
        if comps.isEmpty || comps.first == "__MACOSX" { return false }
        guard let base = comps.last else { return false }
        return base != ".DS_Store" && !base.hasPrefix("._")
    }

    /// Giải nén toàn bộ archive, trả về thư mục kết quả.
    @discardableResult
    static func extract(archive: URL) throws -> URL {
        let reader = try makeArchiveReader(for: archive)
        let entries = try reader.listEntries()
        let dest = outputDirectory(for: archive)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        for entry in entries where isSafeEntry(entry) && isWantedEntry(entry) {
            if entry.isDirectory {
                try FileManager.default.createDirectory(
                    at: dest.appendingPathComponent(entry.path), withIntermediateDirectories: true)
            } else {
                _ = try reader.extract(entry: entry, to: dest)
            }
        }
        return dest
    }
}
