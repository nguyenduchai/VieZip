import AppKit
import SwiftUI

// MARK: - Column browser (kiểu Finder)

/// Double-click file thì mở ngay hay chỉ chọn + xem trước (theo Cài đặt).
func doubleClickOpensFile() -> Bool {
    UserDefaults.standard.object(forKey: "doubleClickOpensFile") as? Bool ?? true
}

/// Duyệt archive dạng cột: mỗi cột là 1 thư mục, cột cuối là preview file.
struct ColumnBrowserView: View {
    @Bindable var tab: ArchiveTab
    var showPreview: Bool
    var manualPreviewWidth: Binding<Double?>
    var onOpenFile: (ArchiveEntry) -> Void
    var onExtractFile: (ArchiveEntry) -> Void
    var onDelete: ([ArchiveEntry]) -> Void
    var onRename: (ArchiveEntry) -> Void
    var onShowInfo: (ArchiveEntry) -> Void
    var onShare: ([ArchiveEntry]) -> Void
    var onQuickLook: (ArchiveEntry) -> Void

    /// Lựa chọn trong từng cột (key = path của cột).
    @State private var colSel: [String: String] = [:]

    private var model: ArchiveModel { tab.model }

    private var selectedFile: ArchiveEntry? {
        model.selection.first
            .flatMap { model.entry(for: $0) }
            .flatMap { $0.isDirectory ? nil : $0 }
    }

    /// Giữ cột gốc để luôn có đường điều hướng khi không dùng sidebar.
    private var visibleColumns: [String] {
        tab.columnPath
    }

    static let columnWidth: Double = 240

    /// Rộng 1 cột = fit theo tên dài nhất (200–340); không preview thì giãn đầy viewport.
    private func folderColumnWidth(viewport: Double) -> Double {
        let fitted = visibleColumns.map { autoFitWidth(for: model.children(of: $0)) }.max() ?? Self.columnWidth
        if isShowingPreview { return fitted }
        let n = max(1, Double(visibleColumns.count))
        return min(480, max(fitted, (viewport - (n - 1)) / n))
    }

    /// Fit theo tên file dài nhất trong cột + icon/chevron/padding.
    private func autoFitWidth(for children: [ArchiveEntry]) -> Double {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let attrs = [NSAttributedString.Key.font: font]
        let longest = children.prefix(1000)
            .map { ($0.name as NSString).size(withAttributes: attrs).width }
            .max() ?? 100
        return min(340, max(200, longest + 72))
    }

    var body: some View {
        // Do viewport O NGOAI ScrollView roi tru di cac cot co dinh:
        // preview = phan con lai (min 320), bam theo moi lan resize cua so.
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(visibleColumns, id: \.self) { path in
                            FolderColumn(
                                title: path.isEmpty ? model.archiveName : (path as NSString).lastPathComponent,
                                icon: path.isEmpty ? "archivebox" : "folder",
                                children: model.children(of: path),
                                selection: binding(for: path),
                                onDoubleClick: handleDoubleClick,
                                onDrag: { entry in
                                    guard !entry.isDirectory,
                                          let url = try? tab.model.extractedURL(for: entry),
                                          let provider = NSItemProvider(contentsOf: url) else { return nil }
                                    return provider
                                },
                                onExtract: onExtractFile,
                                onDelete: onDelete,
                                onRename: onRename,
                                onShowInfo: onShowInfo,
                                onShare: onShare,
                                isZip: model.format == .zip
                            )
                            .frame(width: folderColumnWidth(viewport: geo.size.width))
                            .id(path)
                            Divider()
                        }
                        if showPreview, let file = selectedFile {
                            PreviewDivider(
                                width: previewWidthBinding(viewport: geo.size.width)
                            ) {
                                manualPreviewWidth.wrappedValue = nil
                            }
                            PreviewPane(model: model, entry: file)
                                .frame(width: previewWidthBinding(viewport: geo.size.width).wrappedValue)
                                .id("preview-pane")
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .onChange(of: tab.columnPath) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(tab.columnPath.last, anchor: .trailing)
                    }
                }
                .onChange(of: model.selection) {
                    if selectedFile != nil {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("preview-pane", anchor: .trailing)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            for (parent, child) in zip(tab.columnPath, tab.columnPath.dropFirst()) { colSel[parent] = child }
            if let file = selectedFile { colSel[file.parentPath] = file.id }
        }
        .onKeyPress(.leftArrow, action: focusParent)
        .onKeyPress(.rightArrow, action: focusChildOrOpen)
        .onKeyPress(.return, action: openFocused)
        .onKeyPress(.space) {
            guard let file = selectedFile else { return .ignored }
            onQuickLook(file)
            return .handled
        }
    }

    /// Co preview hien khong (cot preview + divider keo).
    private var isShowingPreview: Bool {
        showPreview && selectedFile != nil
    }

    /// Preview = phan con lai cua viewport (min 340), user keo divider de ghi de [240, 700].
    private func autoPreviewWidth(viewport: Double) -> Double {
        let cols = visibleColumns.map { autoFitWidth(for: model.children(of: $0)) }
        let fixed = cols.reduce(0, +) + Double(max(0, cols.count - 1))
        return max(340, viewport - fixed - 9)
    }

    private func previewWidthBinding(viewport: Double) -> Binding<Double> {
        Binding(
            get: { manualPreviewWidth.wrappedValue ?? autoPreviewWidth(viewport: viewport) },
            set: { manualPreviewWidth.wrappedValue = min(700, max(240, $0)) }
        )
    }

    // MARK: - Selection

    private func binding(for column: String) -> Binding<String?> {
        Binding(
            get: { colSel[column] },
            set: { newID in
                colSel[column] = newID
                guard let id = newID, let entry = model.entry(for: id) else { return }
                handleSelect(entry)
            }
        )
    }

    private func handleSelect(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            tab.showFolder(entry.path)
            model.selection = []
        } else {
            model.selection = [entry.id]
            if let idx = tab.columnPath.firstIndex(of: entry.parentPath) {
                tab.columnFocus = idx
            }
        }
    }

    private func handleDoubleClick(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            tab.showFolder(entry.path)
        } else if doubleClickOpensFile() {
            onOpenFile(entry)
        }
    }

    // MARK: - Keyboard

    private func focusParent() -> KeyPress.Result {
        guard tab.columnFocus > 0, tab.columnFocus < tab.columnPath.count else { return .ignored }
        let parent = tab.columnPath[tab.columnFocus]
        let grandParent = tab.columnPath[tab.columnFocus - 1]
        tab.showFolder(grandParent)
        colSel[grandParent] = parent
        return .handled
    }

    private func focusChildOrOpen() -> KeyPress.Result {
        guard tab.columnFocus < tab.columnPath.count else { return .ignored }
        let column = tab.columnPath[tab.columnFocus]
        guard let id = colSel[column], let entry = model.entry(for: id) else { return .ignored }
        if entry.isDirectory {
            handleSelect(entry)
        } else {
            onOpenFile(entry)
        }
        return .handled
    }

    private func openFocused() -> KeyPress.Result {
        if let file = selectedFile {
            onOpenFile(file)
            return .handled
        }
        return .ignored
    }
}

// MARK: - Một cột thư mục

private struct FolderColumn: View {
    var title: String
    var icon: String
    var children: [ArchiveEntry]
    var selection: Binding<String?>
    var onDoubleClick: (ArchiveEntry) -> Void
    var onDrag: (ArchiveEntry) -> NSItemProvider?
    var onExtract: (ArchiveEntry) -> Void
    var onDelete: ([ArchiveEntry]) -> Void
    var onRename: (ArchiveEntry) -> Void
    var onShowInfo: (ArchiveEntry) -> Void
    var onShare: ([ArchiveEntry]) -> Void
    var isZip: Bool
    @FocusState private var hasFocus: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text("\(children.count)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            Divider()
            if children.isEmpty {
                Text("Thư mục trống")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: selection) {
                    ForEach(children) { entry in
                        HStack(spacing: 8) {
                            Image(systemName: entry.systemIcon)
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            Text(entry.name)
                                .lineLimit(1)
                            if entry.isEncrypted == true {
                                Image(systemName: "lock.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if entry.isDirectory {
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .contentShape(Rectangle())
                        .tag(entry.id)
                        .onTapGesture(count: 2) { onDoubleClick(entry) }
                        .itemProvider { onDrag(entry) }
                        .contextMenu {
                            if entry.isDirectory {
                                Button("Mở thư mục") { onDoubleClick(entry) }
                            } else {
                                Button("Mở file") { onDoubleClick(entry) }
                            }
                            Button("Giải nén mục này…") { onExtract(entry) }
                            Divider()
                            Button("Thông tin") { onShowInfo(entry) }
                            Button("Chia sẻ…") { onShare([entry]) }
                            if isZip {
                                if !entry.isDirectory {
                                    Button("Đổi tên…") { onRename(entry) }
                                }
                                Button("Xóa", role: .destructive) { onDelete([entry]) }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .focusable()
                .focused($hasFocus)
                .onChange(of: selection.wrappedValue) { _, value in
                    if value != nil { hasFocus = true }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Bảng danh sách (chế độ List / kết quả tìm kiếm)

/// Table co giãn: cột Tên linh động, kéo divider chỉnh rộng, click tiêu đề để sort.
struct ResultsTableView: View {
    @Bindable var tab: ArchiveTab
    var onOpenFile: (ArchiveEntry) -> Void
    var onExtractFile: (ArchiveEntry) -> Void
    var onExtractSelection: () -> Void
    var onDelete: ([ArchiveEntry]) -> Void
    var onRename: (ArchiveEntry) -> Void
    var onShowInfo: (ArchiveEntry) -> Void
    var onShare: ([ArchiveEntry]) -> Void
    var onQuickLook: (ArchiveEntry) -> Void
    @FocusState private var hasFocus: Bool

    private var model: ArchiveModel { tab.model }

    var body: some View {
        Table(displayedEntries, selection: $tab.model.selection, sortOrder: $tab.sortOrder) {
            TableColumn("Tên", sortUsing: KeyPathComparator(\ArchiveEntry.name)) { entry in
                HStack(spacing: 8) {
                    Image(systemName: entry.systemIcon)
                        .foregroundStyle(.secondary)
                    if entry.isEncrypted == true {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("File mã hóa")
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(entry.name).lineLimit(1)
                        if model.isSearching, !entry.parentPath.isEmpty {
                            Text(entry.parentPath)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        if model.isSearching, let snip = model.contentSnippets[entry.id] {
                            Text("“\(snip)”")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                // Kéo-thả file ra Finder để giải nén nhanh.
                .itemProvider {
                    guard !entry.isDirectory,
                          let url = try? tab.model.extractedURL(for: entry),
                          let provider = NSItemProvider(contentsOf: url) else { return nil }
                    return provider
                }
            }
            .width(min: 150, ideal: 280)

            TableColumn("Loại", sortUsing: KeyPathComparator(\ArchiveEntry.kindDescription)) { entry in
                Text(entry.kindDescription).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 100)

            TableColumn("Dung lượng", sortUsing: KeyPathComparator(\ArchiveEntry.size)) { entry in
                Text(entry.isDirectory ? "—" : ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 95)

            TableColumn("Ngày sửa", sortUsing: KeyPathComparator(\ArchiveEntry.modifiedDate)) { entry in
                Text(dateString(for: entry)).foregroundStyle(.secondary)
            }
            .width(min: 110, ideal: 150)

        }
        .focusable()
        .focused($hasFocus)
        .onChange(of: model.selection) { _, selection in
            if !selection.isEmpty { hasFocus = true }
        }
        .onKeyPress(.space) {
            guard let id = model.selection.first, let entry = model.entry(for: id) else { return .ignored }
            onQuickLook(entry)
            return .handled
        }
        .onKeyPress(.return) {
            guard let id = model.selection.first, let entry = model.entry(for: id) else { return .ignored }
            if entry.isDirectory { tab.showFolder(entry.path) } else { onOpenFile(entry) }
            return .handled
        }
        .onTapGesture(count: 2) {
            if doubleClickOpensFile(),
               let id = model.selection.first, let entry = model.entry(for: id) {
                if entry.isDirectory {
                    tab.showFolder(entry.path)
                } else {
                    onOpenFile(entry)
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if ids.count == 1, let entry = model.entry(for: ids.first ?? "") {
                if entry.isDirectory {
                    Button("Mở thư mục") { tab.showFolder(entry.path) }
                    Button("Giải nén thư mục này…") { onExtractFile(entry) }
                } else {
                    Button("Mở file") { onOpenFile(entry) }
                    Button("Giải nén file này…") { onExtractFile(entry) }
                }
                Divider()
                Button("Thông tin") { onShowInfo(entry) }
                Button("Chia sẻ…") { onShare([entry]) }
                if model.format == .zip {
                    if !entry.isDirectory {
                        Button("Đổi tên…") { onRename(entry) }
                    }
                    Button("Xóa", role: .destructive) { onDelete([entry]) }
                }
            } else if !ids.isEmpty {
                Button("Giải nén \(ids.count) mục…") { onExtractSelection() }
                Button("Chia sẻ \(ids.count) mục…") {
                    onShare(ids.compactMap { model.entry(for: $0) })
                }
                if model.format == .zip {
                    Button("Xóa \(ids.count) mục", role: .destructive) {
                        onDelete(ids.compactMap { model.entry(for: $0) })
                    }
                }
            }
        }
    }

    private var displayedEntries: [ArchiveEntry] {
        let list = model.visibleEntries
        guard let first = tab.sortOrder.first else { return list }
        let isDefault = first.keyPath == \ArchiveEntry.name && first.order == .forward
            && tab.sortOrder.count == 1 && !model.isSearching
        if isDefault { return list }
        return list.sorted(using: tab.sortOrder)
    }

    private func dateString(for entry: ArchiveEntry) -> String {
        entry.modifiedDate?.formatted(date: .numeric, time: .shortened) ?? "—"
    }
}
