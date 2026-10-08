import AppKit
import CryptoKit
import Foundation
import ImageIO

/// Cache thumbnail ảnh ra đĩa (~/Library/Caches/<bundle>.Thumbs):
/// mở lại archive xem lưới ảnh tức thì, không decode lại.
enum ThumbDiskCache {
    private static func baseDir() -> URL? {
        let bundle = Bundle.main.bundleIdentifier ?? "com.example.ZipBrowser"
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(bundle + ".Thumbs", isDirectory: true)
        guard let dir else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Key ổn định theo file: archive + entry + size + mtime archive.
    static func key(archiveURL: URL?, entryPath: String, size: UInt64) -> String? {
        guard let archiveURL else { return nil }
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: archiveURL.path)) as [FileAttributeKey: Any]?)?[.modificationDate] as? Date
        let raw = "\(archiveURL.path)|\(entryPath)|\(size)|\(mtime?.timeIntervalSince1970 ?? 0)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func image(forKey key: String?) -> NSImage? {
        guard let key, let dir = baseDir() else { return nil }
        let url = dir.appendingPathComponent(key + ".png")
        guard let data = try? Data(contentsOf: url),
              let img = NSImage(data: data) else { return nil }
        // Chạm để LRU theo ngày truy cập.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return img
    }

    static func store(_ image: NSImage, forKey key: String?) {
        guard let key, let dir = baseDir(),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent(key + ".png"))
        evictIfNeeded(dir: dir)
    }

    /// Xóa toàn bộ cache, trả về số bytes đã giải phóng.
    @discardableResult
    static func clearAll() -> Int64 {
        guard let dir = baseDir(),
              let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var freed: Int64 = 0
        for url in items {
            freed += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? FileManager.default.removeItem(at: url)
        }
        return freed
    }

    /// Giữ tối đa ~500MB, xóa file cũ nhất trước.
    private static func evictIfNeeded(dir: URL, budget: Int64 = 500 * 1024 * 1024) {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var total: Int64 = 0
        var dated: [(URL, Date, Int64)] = []
        for url in items {
            guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = v.fileSize, let date = v.contentModificationDate else { continue }
            total += Int64(size)
            dated.append((url, date, Int64(size)))
        }
        guard total > budget else { return }
        for (url, _, size) in dated.sorted(by: { $0.1 < $1.1 }) {
            try? FileManager.default.removeItem(at: url)
            total -= size
            if total <= budget { break }
        }
    }
}

// MARK: - Dọn bộ nhớ tạm (tmp phình khi dùng lâu)

/// Quét các thư mục tạm của app, xóa cái cũ hơn 7 ngày;
/// nếu tổng vượt 2GB thì xóa cũ nhất trước.
enum TempJanitor {
    private static let prefixes = [
        "ZipBrowser-", // extract cache, bsdtar cache, staging, search
        "zb-test-", "zb-mkzip", "zb-qe-test", "zb-rar", "zb-zip", "zb-7z", "zb-tgz",
    ]

    static func cleanup(maxAge: TimeInterval = 7 * 86_400, budget: Int64 = 2 * 1024 * 1024 * 1024) {
        let tmp = FileManager.default.temporaryDirectory
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: tmp, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]) else { return }
        let now = Date()
        var kept: [(URL, Date, Int64)] = []
        for url in items {
            let name = url.lastPathComponent
            guard prefixes.contains(where: { name.hasPrefix($0) }) else { continue }
            let date = ((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate) ?? .distantPast
            if now.timeIntervalSince(date) > maxAge {
                try? FileManager.default.removeItem(at: url)
            } else {
                kept.append((url, date, directorySize(url)))
            }
        }
        // Vượt ngân sách: xóa cũ nhất trước.
        var total = kept.reduce(Int64(0)) { $0 + $1.2 }
        guard total > budget else { return }
        for (url, _, size) in kept.sorted(by: { $0.1 < $1.1 }) {
            try? FileManager.default.removeItem(at: url)
            total -= size
            if total <= budget { break }
        }
    }

    private static func directorySize(_ url: URL) -> Int64 {
        var total: Int64 = 0
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        for case let u as URL in e {
            total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}
