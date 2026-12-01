import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Cache thumbnail ảnh ra đĩa (~/Library/Caches/<bundle>.Thumbs):
/// mở lại archive xem lưới ảnh tức thì, không decode lại.
enum ThumbDiskCache {
    private static let directory: URL? = {
        let bundle = Bundle.main.bundleIdentifier ?? "com.example.VieZip"
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(bundle + ".Thumbs", isDirectory: true)
        guard let dir else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    /// Thư mục cache (đổi được trong kiểm thử).
    nonisolated(unsafe) static var overrideDirectory: URL?
    private static func baseDir() -> URL? { overrideDirectory ?? directory }

    /// Ảnh vừa dùng giữ trong RAM: cuộn qua lại không đọc/giải mã đĩa lần nữa.
    private static let memory: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 600
        cache.totalCostLimit = 192 * 1024 * 1024
        return cache
    }()
    private static let lock = NSLock()
    nonisolated(unsafe) private static var storesSinceEviction = 0
    nonisolated(unsafe) private static var bytesSinceEviction: Int64 = 0
    /// Dọn theo lô thay vì liệt kê cả thư mục cache sau mỗi ảnh.
    static let evictionBatch = 64

    /// Key ổn định theo file: archive + entry + size + mtime archive.
    static func key(archiveURL: URL?, entryPath: String, size: UInt64) -> String? {
        guard let archiveURL else { return nil }
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: archiveURL.path)) as [FileAttributeKey: Any]?)?[.modificationDate] as? Date
        return key(archiveURL: archiveURL, modifiedTime: mtime?.timeIntervalSince1970 ?? 0, entryPath: entryPath, size: size)
    }

    /// Như trên nhưng nhận sẵn mtime của archive (đọc một lần khi mở), không stat cho từng ô.
    static func key(archiveURL: URL?, modifiedTime: Double, entryPath: String, size: UInt64) -> String? {
        guard let archiveURL else { return nil }
        let raw = "\(archiveURL.path)|\(entryPath)|\(size)|\(modifiedTime)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func cost(_ image: NSImage) -> Int {
        Int(image.size.width * image.size.height * 4)
    }

    static func image(forKey key: String?) -> NSImage? {
        guard let key else { return nil }
        if let hit = memory.object(forKey: key as NSString) { return hit }
        guard let dir = baseDir() else { return nil }
        // JPEG cho ảnh không trong suốt, PNG khi có kênh alpha (cả cache PNG của bản cũ).
        for ext in ["jpg", "png"] {
            let url = dir.appendingPathComponent(key + "." + ext)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let cg = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            else { continue }
            let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            memory.setObject(image, forKey: key as NSString, cost: cost(image))
            // LRU theo ngày truy cập; chỉ ghi lại khi đã cũ hơn một ngày (đọc không kéo theo ghi).
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               Date().timeIntervalSince(date) > 86_400 {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
            }
            return image
        }
        return nil
    }

    /// Mã hóa trực tiếp từ CGImage: JPEG 0,8 khi ảnh không có alpha, PNG khi có.
    static func encoded(_ cg: CGImage) -> (data: Data, ext: String)? {
        let alpha = cg.alphaInfo
        let opaque = alpha == .none || alpha == .noneSkipFirst || alpha == .noneSkipLast
        let type = (opaque ? UTType.jpeg : UTType.png).identifier as CFString
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cg, opaque ? [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary : nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (data as Data, opaque ? "jpg" : "png")
    }

    static func store(_ image: NSImage, forKey key: String?) {
        guard let key else { return }
        memory.setObject(image, forKey: key as NSString, cost: cost(image))
        guard let dir = baseDir(), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let (data, ext) = encoded(cg) else { return }
        try? data.write(to: dir.appendingPathComponent(key + "." + ext), options: .atomic)
        lock.lock()
        storesSinceEviction += 1
        bytesSinceEviction += Int64(data.count)
        let due = storesSinceEviction >= evictionBatch || bytesSinceEviction >= 16 * 1024 * 1024
        if due { storesSinceEviction = 0; bytesSinceEviction = 0 }
        lock.unlock()
        if due { evictIfNeeded(dir: dir) }
    }

    /// Xóa toàn bộ cache, trả về số bytes đã giải phóng.
    @discardableResult
    static func clearAll() -> Int64 {
        memory.removeAllObjects()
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

    /// Giữ tổng dung lượng trong ngân sách Cài đặt, xóa ảnh truy cập cũ nhất trước.
    static func evictIfNeeded(dir: URL, budget: Int64 = Int64(BrowserPreferences.current.number("thumbBudget")) * 1024 * 1024) {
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
    static func cleanup(in tmp:URL = FileManager.default.temporaryDirectory,maxAge: TimeInterval = BrowserPreferences.current.number("tempDays") * 86_400, budget: Int64 = Int64(BrowserPreferences.current.number("tempBudget")) * 1024 * 1024 * 1024) {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: tmp, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]) else { return }
        // Tên cũ của ứng dụng (ZipBrowser, đến build 28) vẫn được dọn để tmp không còn dữ liệu mồ côi.
        let names=["VieZip","ZipBrowser"]
        let children=names.flatMap { (try? FileManager.default.contentsOfDirectory(at:tmp.appendingPathComponent($0,isDirectory:true),includingPropertiesForKeys:[.contentModificationDateKey])) ?? [] }
        let owned=items.filter { item in names.contains { item.lastPathComponent.hasPrefix($0+"-") } } + children
        let now = Date()
        var kept: [(URL, Date, Int64)] = []
        for url in owned {
            guard !TemporaryDocumentLease.isProtected(url) else { continue }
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
