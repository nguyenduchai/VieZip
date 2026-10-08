import Foundation

/// Một mục (file / thư mục) bên trong archive, dùng chung cho ZIP và RAR.
struct ArchiveEntry: Identifiable, Hashable, Sendable {
    /// Đường dẫn đầy đủ trong archive, dùng "/" phân tách, thư mục KHÔNG có "/" ở cuối.
    /// Ví dụ: "docs/report.pdf", "docs", "readme.txt"
    var path: String
    var isDirectory: Bool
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

    var name: String {
        (path as NSString).lastPathComponent
    }

    /// Đường dẫn thư mục cha, "" nghĩa là nằm ở gốc archive.
    var parentPath: String {
        let parent = (path as NSString).deletingLastPathComponent
        return parent == "." ? "" : parent
    }

    var fileExtension: String {
        isDirectory ? "" : (name as NSString).pathExtension.lowercased()
    }

    // MARK: - Kind & icon

    var kindDescription: String {
        if isDirectory { return "Thư mục" }
        switch fileExtension {
        case "txt", "md", "markdown", "log", "csv", "json", "xml", "yml", "yaml",
             "ini", "cfg", "plist", "rtf", "srt", "tex":
            return "Văn bản"
        case "swift", "c", "h", "m", "mm", "cpp", "hpp", "py", "js", "ts",
             "java", "kt", "go", "rs", "rb", "php", "sh", "html", "css", "sql":
            return "Mã nguồn"
        case "pdf": return "PDF"
        case "png", "jpg", "jpeg", "gif", "webp", "tiff", "tif", "bmp", "heic", "heif", "ico":
            return "Hình ảnh"
        case "mp4", "mov", "mkv", "avi": return "Video"
        case "mp3", "wav", "flac", "m4a", "aac": return "Âm thanh"
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz": return "Archive"
        case "dmg", "pkg", "app": return "Ứng dụng"
        case "doc", "docx": return "Word"
        case "xls", "xlsx": return "Excel"
        case "ppt", "pptx": return "PowerPoint"
        default:
            return fileExtension.isEmpty ? "Mục" : fileExtension.uppercased()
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

    /// Dung lượng tối đa (bytes) cho phép preview text trực tiếp.
    static let maxInlineTextPreviewSize: UInt64 = 2 * 1024 * 1024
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
struct FolderNode: Identifiable, Hashable {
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
