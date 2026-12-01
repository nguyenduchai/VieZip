import AppKit
import ImageIO
import SwiftUI

/// Chế độ xem lưới: thumbnail lớn cho ảnh, icon lớn cho loại khác.
/// Phù hợp archive nhiều ảnh/file scan.
struct GalleryView: View {
    @Bindable var tab: ArchiveTab
    var actions: EntryActions
    @State private var selectionAnchor: String?
    @FocusState private var hasFocus: Bool
    @State private var gridWidth: Double = 0
    /// Mục cần cuộn tới sau khi chọn bằng bàn phím (bấm chuột thì không cuộn).
    @State private var keyboardTarget: String?

    private var model: ArchiveModel { tab.model }

    @AppStorage("galleryThumbSize") private var thumbSize = "medium"

    private var cellHeight: Double {
        switch thumbSize {
        case "small": return 96
        case "large": return 168
        default: return 128
        }
    }

    private var minimumCellWidth: Double {
        switch thumbSize {
        case "small": return 108
        case "large": return 180
        default: return 132
        }
    }

    private var gridItems: [GridItem] {
        [GridItem(.adaptive(minimum: minimumCellWidth, maximum: minimumCellWidth + 48), spacing: 12)]
    }

    /// Số cột thực tế của LazyVGrid adaptive (để phím ↑/↓ nhảy đúng một hàng).
    private var columnCount: Int {
        max(1, Int((gridWidth - 28 + 12) / (minimumCellWidth + 12)))
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVGrid(columns: gridItems, spacing: 16) {
                ForEach(items) { entry in
                    GalleryCell(
                        entry: entry,
                        isSelected: model.selection.contains(entry.id),
                        cellHeight: cellHeight,
                        cacheKey: ThumbDiskCache.key(archiveURL: model.archiveURL,
                                                     modifiedTime: model.archiveModifiedTime,
                                                     entryPath: entry.path, size: entry.size),
                        thumbnail: { await posterSource(for: entry) }
                    )
                    // Một cử chỉ duy nhất: chọn ngay ở lần bấm đầu, mở ở lần bấm đúp
                    // (hai cử chỉ chồng nhau làm lần bấm đơn phải chờ hết thời gian bấm đúp).
                    .onTapGesture {
                        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                            actions.open(entry)
                        } else {
                            select(entry)
                        }
                    }
                    .contextMenu {
                        // Bấm vào một ô thuộc lựa chọn nhiều mục: menu cho cả lựa chọn (như Danh sách).
                        let selected = model.selection.contains(entry.id) && model.selection.count > 1
                        EntryContextMenu(entries: selected ? items.filter { model.selection.contains($0.id) } : [entry],
                                         actions: actions)
                    }
                }
            }
            .padding(14)
        }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { gridWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, width in gridWidth = width }
        })
        .onChange(of: keyboardTarget) { _, target in
            guard let target else { return }
            withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(target) }
        }
        }
        .background(TabScrollMemory(tab:tab,key:"gallery:"+model.currentPath))
        // TAR/7Z: ảnh của thư mục được giải nén trong một lượt đọc thay vì mỗi ô đọc lại cả tệp nén.
        .task(id: model.currentPath) { await model.prefetchImages(in: model.currentPath) }
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        .onKeyPress(.space) {
            guard let id = model.selection.sorted().first, let entry = model.entry(for: id), !entry.isDirectory else { return .ignored }
            actions.quickLook(entry)
            return .handled
        }
        .onKeyPress(.return) {
            guard let id = model.selection.sorted().first, let entry = model.entry(for: id) else { return .ignored }
            actions.open(entry)
            return .handled
        }
        .onKeyPress(.leftArrow) { moveSelection(by: -1) }
        .onKeyPress(.rightArrow) { moveSelection(by: 1) }
        .onKeyPress(.upArrow) { moveSelection(by: -columnCount) }
        .onKeyPress(.downArrow) { moveSelection(by: columnCount) }
    }

    /// Di chuyển lựa chọn theo thứ tự lưới; giữ trong giới hạn danh sách.
    /// Cùng thứ tự với bảng Danh sách (cột và chiều sắp xếp của tab).
    private var items: [ArchiveEntry] { model.displayedEntries(sortedBy: tab.sortOrder) }

    private func moveSelection(by delta: Int) -> KeyPress.Result {
        let items = self.items
        guard !items.isEmpty else { return .ignored }
        let current = selectionAnchor.flatMap { anchor in items.firstIndex { $0.id == anchor } }
            ?? model.selection.compactMap { id in items.firstIndex { $0.id == id } }.min()
        let target = current.map { min(items.count - 1, max(0, $0 + delta)) } ?? 0
        model.selection = [items[target].id]
        selectionAnchor = items[target].id
        keyboardTarget = items[target].id
        return .handled
    }

    private func select(_ entry: ArchiveEntry) {
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.command) {
            if model.selection.contains(entry.id) { model.selection.remove(entry.id) }
            else { model.selection.insert(entry.id) }
        } else if modifiers.contains(.shift), let anchor = selectionAnchor {
            let ids = items.map(\.id)
            if let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: entry.id) {
                model.selection = Set(ids[min(a,b)...max(a,b)])
            }
        } else { model.selection = [entry.id] }
        if !modifiers.contains(.shift) { selectionAnchor = entry.id }
        hasFocus = true
    }

    /// Nguồn ảnh cho thumbnail: tệp đã có trong cache của tab, hoặc nội dung đọc vào RAM
    /// (không ghi nguyên ảnh ra đĩa). Chạy nền qua giới hạn đồng thời.
    @MainActor private func posterSource(for entry: ArchiveEntry) async -> GalleryThumbs.Source? {
        guard !entry.isDirectory, entry.isPreviewableAsImage else { return nil }
        if model.needsSequentialImagePrefetch { await model.awaitImagePrefetch(for: entry) }
        if let cached = model.cachedExtractedURL(for: entry) { return .file(cached) }
        if entry.size > GalleryThumbs.inMemoryLimit {
            return (try? await model.extractedURLAsync(for: entry)).map { .file($0) }
        }
        return (try? await model.extractedDataAsync(for: entry)).map { .data($0) }
    }
}

private struct GalleryCell: View {
    var entry: ArchiveEntry
    var isSelected: Bool
    var cellHeight: Double
    var cacheKey: String?
    var thumbnail: @MainActor () async -> GalleryThumbs.Source?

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
                    // Biểu tượng loại tệp của macOS (như Danh sách, Cột và vùng xem trước); ảnh thật thay vào khi có.
                    FileIcon(entry: entry, size: 64)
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
                Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: entry.size), countStyle: .file))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .task(id: entry.id) {
            // Cache đĩa trước: mở lại xem tức thì, không decode lại. Đọc đĩa ở nền.
            if let cacheKey, let cached = await Task.detached(priority: .userInitiated, operation: {
                ThumbDiskCache.image(forKey: cacheKey)
            }).value {
                thumbImage = cached
                return
            }
            guard thumbImage == nil, !Task.isCancelled, let source = await thumbnail(), !Task.isCancelled else { return }
            // Thumbnail nhẹ qua ImageIO, chạy nền để không khựng cuộn.
            let img = await Task.detached(priority: .userInitiated) {
                GalleryThumbs.downsampled(source, maxPixel: 512)
            }.value
            if let img {
                thumbImage = img
                Task.detached(priority: .utility) { ThumbDiskCache.store(img, forKey: cacheKey) }
            }
        }
    }
}

/// Thumbnail dùng chung cho Gallery (ImageIO, nhẹ RAM).
enum GalleryThumbs {
    /// Ảnh nhỏ hơn ngưỡng này được đọc vào RAM để làm thumbnail.
    static let inMemoryLimit: UInt64 = 32 * 1024 * 1024

    enum Source: Sendable {
        case file(URL)
        case data(Data)
    }

    static func downsampled(_ source: Source, maxPixel: CGFloat) -> NSImage? {
        switch source {
        case .file(let url): return downsampled(at: url, maxPixel: maxPixel)
        case .data(let data):
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return downsampled(src, maxPixel: maxPixel)
        }
    }

    static func downsampled(at url: URL, maxPixel: CGFloat) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return downsampled(src, maxPixel: maxPixel)
    }

    private static func downsampled(_ src: CGImageSource, maxPixel: CGFloat) -> NSImage? {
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
