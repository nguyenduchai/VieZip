import AppKit
import ImageIO
import SwiftUI

/// Chế độ xem lưới: thumbnail lớn cho ảnh, icon lớn cho loại khác.
/// Phù hợp archive nhiều ảnh/file scan.
struct GalleryView: View {
    @Bindable var tab: ArchiveTab
    var onOpenFile: (ArchiveEntry) -> Void
    var onExtractFile: (ArchiveEntry) -> Void
    @State private var selectionAnchor: String?
    var onDelete: ([ArchiveEntry]) -> Void
    var onRename: (ArchiveEntry) -> Void
    var onShowInfo: (ArchiveEntry) -> Void
    var onShare: ([ArchiveEntry]) -> Void
    var onQuickLook: (ArchiveEntry) -> Void
    @FocusState private var hasFocus: Bool

    private var model: ArchiveModel { tab.model }

    @AppStorage("galleryThumbSize") private var thumbSize = "medium"

    private var cellHeight: Double {
        switch thumbSize {
        case "small": return 96
        case "large": return 168
        default: return 128
        }
    }

    private var gridItems: [GridItem] {
        let min: Double
        switch thumbSize {
        case "small": min = 108
        case "large": min = 180
        default: min = 132
        }
        return [GridItem(.adaptive(minimum: min, maximum: min + 48), spacing: 12)]
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: gridItems, spacing: 16) {
                ForEach(model.children(of: model.currentPath)) { entry in
                    GalleryCell(
                        entry: entry,
                        isSelected: model.selection.contains(entry.id),
                        cellHeight: cellHeight,
                        cacheKey: ThumbDiskCache.key(archiveURL: model.archiveURL,
                                                     entryPath: entry.path, size: entry.size),
                        thumbnail: { posterURL(for: entry) }
                    )
                    .onTapGesture { select(entry) }
                    .onTapGesture(count: 2) {
                        if entry.isDirectory { tab.showFolder(entry.path) }
                        else if doubleClickOpensFile() { onOpenFile(entry) }
                    }
                    .contextMenu {
                        if entry.isDirectory {
                            Button("Mở thư mục") { tab.showFolder(entry.path) }
                        } else {
                            Button("Mở file") { onOpenFile(entry) }
                        }
                        Button("Giải nén mục này…") { onExtractFile(entry) }
                        Divider()
                        Button("Thông tin") { onShowInfo(entry) }
                        Button("Chia sẻ…") { onShare([entry]) }
                        if model.format == .zip {
                            if !entry.isDirectory {
                                Button("Đổi tên…") { onRename(entry) }
                            }
                            Button("Xóa", role: .destructive) { onDelete([entry]) }
                        }
                    }
                }
            }
            .padding(14)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        .onKeyPress(.space) {
            guard let id = model.selection.sorted().first, let entry = model.entry(for: id) else { return .ignored }
            onQuickLook(entry)
            return .handled
        }
        .onKeyPress(.return) {
            guard let id = model.selection.sorted().first, let entry = model.entry(for: id) else { return .ignored }
            if entry.isDirectory { tab.showFolder(entry.path) } else { onOpenFile(entry) }
            return .handled
        }
    }

    private func select(_ entry: ArchiveEntry) {
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.command) {
            if model.selection.contains(entry.id) { model.selection.remove(entry.id) }
            else { model.selection.insert(entry.id) }
        } else if modifiers.contains(.shift), let anchor = selectionAnchor {
            let ids = model.children(of: model.currentPath).map(\.id)
            if let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: entry.id) {
                model.selection = Set(ids[min(a,b)...max(a,b)])
            }
        } else { model.selection = [entry.id] }
        if !modifiers.contains(.shift) { selectionAnchor = entry.id }
        hasFocus = true
    }

    /// Giải nén file ảnh ra cache để làm thumbnail (cache dùng lại các lần sau).
    private func posterURL(for entry: ArchiveEntry) -> URL? {
        guard !entry.isDirectory, entry.isPreviewableAsImage else { return nil }
        return try? model.extractedURL(for: entry)
    }
}

private struct GalleryCell: View {
    var entry: ArchiveEntry
    var isSelected: Bool
    var cellHeight: Double
    var cacheKey: String?
    var thumbnail: () -> URL?

    @State private var thumbImage: NSImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(isSelected ? Color.accentColor : Color(nsColor: .separatorColor),
                                          lineWidth: isSelected ? 2 : 1)
                    )
                if let img = thumbImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    Image(systemName: entry.systemIcon)
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                }
                if entry.isEncrypted == true {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(height: cellHeight)
            Text(entry.name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if !entry.isDirectory {
                Text(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .task(id: entry.id) {
            // Cache đĩa trước: mở lại xem tức thì, không decode lại.
            if let cacheKey, let cached = ThumbDiskCache.image(forKey: cacheKey) {
                thumbImage = cached
                return
            }
            guard thumbImage == nil, let url = thumbnail() else { return }
            // Thumbnail nhẹ qua ImageIO, chạy nền để không khựng cuộn.
            let img = await Task.detached(priority: .userInitiated) {
                GalleryThumbs.downsampled(at: url, maxPixel: 512)
            }.value
            if let img {
                thumbImage = img
                ThumbDiskCache.store(img, forKey: cacheKey)
            }
        }
    }
}

/// Thumbnail dùng chung cho Gallery (ImageIO, nhẹ RAM).
enum GalleryThumbs {
    static func downsampled(at url: URL, maxPixel: CGFloat) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
