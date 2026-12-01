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

    /// Finder uses the same plan, validation, retention and collision policy as the window.
    @discardableResult
    static func extract(archive: URL) async throws -> URL {
        let reader = try makeArchiveReader(for: archive)
        let entries = try reader.listEntries()
        let options = ExtractionOptions(selectedPaths: nil, destination: archive.deletingLastPathComponent(),
                                        createEnclosingFolder: true, conflictPolicy: .ask, reveal: false)
        return try await ExtractionService.run(reader: reader, archiveURL: archive, allEntries: entries,
                                               options: options, cancelled: { false }, progress: { _, _ in }).destination
    }
}
