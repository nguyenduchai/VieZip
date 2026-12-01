import Foundation

/// Một mục (file / thư mục) bên trong archive, dùng chung cho ZIP và RAR.
struct ArchiveEntry: Identifiable, Hashable, Sendable {
    /// Đường dẫn đầy đủ trong archive, dùng "/" phân tách, thư mục KHÔNG có "/" ở cuối.
    /// Ví dụ: "docs/report.pdf", "docs", "readme.txt"
    /// Tên, thư mục cha và đuôi tệp được tính một lần khi gán (bảng/sắp xếp đọc rất nhiều lần).
    var path: String { didSet { derive() } }
    var isDirectory: Bool { didSet { derive() } }
    var size: UInt64
    var compressedSize: UInt64
    var modifiedDate: Date?

    var id: String { path }

    /// CRC32 (zip/rar), nil nếu không rõ.
    var checksum: UInt32?
    /// Tên phương pháp nén ("Deflate", "Stored", "None"…), nil nếu không rõ.
    var compressionName: String?
    /// File có mã hóa không (nil = không rõ).
    var isEncrypted: Bool?
    /// Index trong archive theo `lsar` (dùng `unar -i` để tránh lỗi Unicode khi truyền tên).
    var archiveIndex: Int?
    var isLink: Bool = false

    /// Tên mục (thành phần cuối của đường dẫn).
    private(set) var name: String = ""
    /// Đường dẫn thư mục cha, "" nghĩa là nằm ở gốc archive.
    private(set) var parentPath: String = ""
    /// Đuôi tệp viết thường; "" với thư mục.
    private(set) var fileExtension: String = ""
    /// Cờ ẩn theo thành phần đường dẫn, tính một lần (lọc khi duyệt/tìm không phải tách chuỗi mỗi lần).
    private(set) var visibilityMask: UInt8 = 0

    /// Có thành phần bắt đầu bằng "." (gồm `._` của macOS và `.DS_Store`).
    static let dotHidden: UInt8 = 1
    /// Có thành phần `__MACOSX` hoặc `.DS_Store`.
    static let macMetadata: UInt8 = 2
    /// Có thành phần bắt đầu bằng `~$` (tệp tạm Office).
    static let officeTemporary: UInt8 = 4

    init(path: String, isDirectory: Bool, size: UInt64, compressedSize: UInt64, modifiedDate: Date? = nil,
         checksum: UInt32? = nil, compressionName: String? = nil, isEncrypted: Bool? = nil,
         archiveIndex: Int? = nil, isLink: Bool = false) {
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.compressedSize = compressedSize
        self.modifiedDate = modifiedDate
        self.checksum = checksum
        self.compressionName = compressionName
        self.isEncrypted = isEncrypted
        self.archiveIndex = archiveIndex
        self.isLink = isLink
        derive()
    }

    private mutating func derive() {
        let ns = path as NSString
        name = ns.lastPathComponent
        let parent = ns.deletingLastPathComponent
        parentPath = parent == "." ? "" : parent
        fileExtension = isDirectory ? "" : (name as NSString).pathExtension.lowercased()
        visibilityMask = Self.mask(for: path)
    }

    /// Cùng quy tắc với bộ lọc hiển thị cũ (tách theo "/", bỏ thành phần rỗng).
    static func mask(for path: String) -> UInt8 {
        var mask: UInt8 = 0
        for part in path.utf8.split(separator: UInt8(ascii: "/")) {
            guard let first = part.first else { continue }
            if first == UInt8(ascii: ".") {
                mask |= dotHidden
                if part.elementsEqual(".DS_Store".utf8) { mask |= macMetadata }
            } else if first == UInt8(ascii: "~") {
                if part.dropFirst().first == UInt8(ascii: "$") { mask |= officeTemporary }
            } else if first == UInt8(ascii: "_"), part.elementsEqual("__MACOSX".utf8) {
                mask |= macMetadata
            }
        }
        return mask
    }

    static func totalSize(_ entries: [ArchiveEntry]) -> UInt64 {
        entries.reduce(0) { total, entry in
            let sum = total.addingReportingOverflow(entry.size)
            return sum.overflow ? .max : sum.partialValue
        }
    }

    // MARK: - Kind & icon

    /// Tên loại đã dịch; nhớ theo đuôi tệp vì bảng sắp xếp theo cột Loại gọi rất nhiều lần.
    var kindDescription: String {
        let key = isDirectory ? "/" : fileExtension
        if let cached = KindCache.value(for: key) { return cached }
        let value = Self.computeKind(isDirectory: isDirectory, fileExtension: fileExtension)
        KindCache.store(value, for: key)
        return value
    }

    private static func computeKind(isDirectory: Bool, fileExtension: String) -> String {
        if isDirectory { return L10n.text("Thư mục") }
        switch fileExtension {
        case "txt", "md", "markdown", "log", "csv", "json", "xml", "yml", "yaml",
             "ini", "cfg", "plist", "rtf", "srt", "tex":
            return L10n.text("Văn bản")
        case "swift", "c", "h", "m", "mm", "cpp", "hpp", "py", "js", "ts",
             "java", "kt", "go", "rs", "rb", "php", "sh", "html", "css", "sql":
            return L10n.text("Mã nguồn")
        case "pdf": return L10n.text("PDF")
        case "png", "jpg", "jpeg", "gif", "webp", "tiff", "tif", "bmp", "heic", "heif", "ico":
            return L10n.text("Hình ảnh")
        case "mp4", "mov", "mkv", "avi": return L10n.text("Video")
        case "mp3", "wav", "flac", "m4a", "aac": return L10n.text("Âm thanh")
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz": return L10n.text("Archive")
        case "dmg", "pkg", "app": return L10n.text("Ứng dụng")
        case "doc", "docx": return L10n.text("Word")
        case "xls", "xlsx": return L10n.text("Excel")
        case "ppt", "pptx": return L10n.text("PowerPoint")
        default:
            return fileExtension.isEmpty ? L10n.text("Mục") : fileExtension.uppercased()
        }
    }

    var systemIcon: String {
        if isDirectory { return "folder.fill" }
        switch fileExtension {
        case "pdf": return "doc.richtext.fill"
        case "png", "jpg", "jpeg", "gif", "webp", "tiff", "tif", "bmp", "heic", "heif", "ico":
            return "photo.fill"
        case "mp4", "mov", "mkv", "avi": return "film.fill"
        case "mp3", "wav", "flac", "m4a", "aac": return "music.note"
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz": return "doc.zipper.fill"
        case "txt", "md", "markdown", "log", "rtf": return "doc.text.fill"
        default: return "doc.fill"
        }
    }

    var isPreviewableAsText: Bool {
        Self.textExtensions.contains(fileExtension)
    }

    var isPreviewableAsImage: Bool {
        Self.imageExtensions.contains(fileExtension)
    }

    static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "log", "csv", "json", "xml", "yml", "yaml",
        "ini", "cfg", "plist", "srt", "tex", "swift", "c", "h", "m", "mm",
        "cpp", "hpp", "py", "js", "ts", "tsx", "jsx", "java", "kt", "go",
        "rs", "rb", "php", "sh", "html", "htm", "css", "sql", "r", "toml",
    ]

    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "tiff", "tif", "bmp", "heic", "heif",
    ]
}

private enum KindCache {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var values: [String: String] = [:]
    static func value(for key: String) -> String? { lock.lock(); defer { lock.unlock() }; return values[key] }
    static func store(_ value: String, for key: String) { lock.lock(); values[key] = value; lock.unlock() }
}

// MARK: - Nhóm tìm kiếm nâng cao

enum EntrySearchGroup {
    case text, office, image, media, archive, other
}

extension ArchiveEntry {
    var searchGroup: EntrySearchGroup {
        if isDirectory { return .other }
        if Self.textExtensions.contains(fileExtension) { return .text }
        if Self.officeExtensions.contains(fileExtension) { return .office }
        if Self.imageExtensions.contains(fileExtension) { return .image }
        if Self.mediaExtensions.contains(fileExtension) { return .media }
        if Self.archiveExtensions.contains(fileExtension) { return .archive }
        return .other
    }

    static let officeExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf", "odt",
    ]

    static let mediaExtensions: Set<String> = [
        "mp3", "wav", "flac", "m4a", "aac", "mp4", "mov", "mkv", "avi",
    ]

    static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "bz2", "xz",
    ]
}

enum SearchKindFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case text = "Văn bản"
    case office = "Tài liệu"
    case image = "Hình ảnh"
    case media = "Nghe nhìn"
    case archive = "Archive"
    case other = "Khác"
    /// Tìm thư mục theo tên (các loại khác chỉ tìm tệp).
    case folder = "Thư mục"

    var id: String { rawValue }

    func matches(_ entry: ArchiveEntry) -> Bool {
        switch self {
        case .all: return true
        case .text: return entry.searchGroup == .text
        case .office: return entry.searchGroup == .office
        case .image: return entry.searchGroup == .image
        case .media: return entry.searchGroup == .media
        case .archive: return entry.searchGroup == .archive
        case .other: return entry.searchGroup == .other
        case .folder: return entry.isDirectory
        }
    }
}

enum SearchSizeFilter: String, CaseIterable, Identifiable {
    case all = "Mọi dung lượng"
    case small = "Dưới 1 MB"
    case medium = "1–10 MB"
    case large = "Trên 10 MB"

    var id: String { rawValue }

    func matches(size: UInt64) -> Bool {
        switch self {
        case .all: return true
        case .small: return size < 1_000_000
        case .medium: return size >= 1_000_000 && size <= 10_000_000
        case .large: return size > 10_000_000
        }
    }
}

enum SearchDateFilter: String, CaseIterable, Identifiable {
    case all = "Mọi thời gian"
    case week = "7 ngày qua"
    case month = "30 ngày qua"
    case year = "Năm qua"
    case older = "Trước 1 năm"

    var id: String { rawValue }

    func matches(_ date: Date?) -> Bool {
        switch self {
        case .all: return true
        case .week, .month, .year, .older:
            guard let date else { return false }
            let days = Date().timeIntervalSince(date) / 86_400
            switch self {
            case .week: return days <= 7
            case .month: return days <= 30
            case .year: return days <= 365
            case .older: return days > 365
            case .all: return true
            }
        }
    }
}

// MARK: - Folder tree (sidebar)

/// Nút thư mục trong cây sidebar.
struct FolderNode: Identifiable, Hashable, Sendable {
    let id: String   // full path, "" = gốc
    var name: String
    var children: [FolderNode] = []
}

/// Phạm vi tìm kiếm thuộc về từng tab.
enum ArchiveSearchScope: String, CaseIterable, Identifiable {
    case all = "Toàn bộ tệp nén"
    case folder = "Thư mục hiện tại"
    var id: Self { self }
}

/// Tổng hợp mọi hậu duệ của một thư mục (kể cả mục ẩn), tính một lần khi dựng chỉ mục.
struct DirectoryStats: Sendable, Equatable {
    var files = 0
    var directories = 0
    var bytes: UInt64 = 0
}

/// Số liệu một lựa chọn giải nén: khớp `ExtractionPlan.expandedEntries` (mục con và thư mục cha suy ra).
struct SelectionStats: Sendable, Equatable {
    var files = 0
    var directories = 0
    var bytes: UInt64 = 0
    var total: Int { files + directories }
}

/// Snapshot bất biến có thể chia sẻ bằng copy-on-write giữa các tab và cache.
struct ArchiveBrowserIndex: Sendable {
    let children: [String: [ArchiveEntry]]
    let entries: [String: ArchiveEntry]
    let directories: [String: ArchiveEntry]
    /// Đường dẫn đã gộp dấu, thẳng hàng với danh mục (`allEntries`) dùng để dựng chỉ mục.
    let foldedPaths: [String]
    let directoryStats: [String: DirectoryStats]
    let directoryPaths: Set<String>
    let fileCount: Int
    /// Số tệp và số thư mục theo tổ hợp cờ ẩn (8 ô theo `visibilityMask`), để đếm đúng theo bộ lọc hiển thị.
    let fileCountsByMask: [Int]
    let folderCountsByMask: [Int]
    let totalUncompressed: UInt64
    let folderTree: [FolderNode]
    let visibleFolderTree: [FolderNode]
}
