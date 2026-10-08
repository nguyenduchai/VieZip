import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var rarArchive: UTType { UTType(filenameExtension: "rar") ?? .data }
    static var cbrArchive: UTType { UTType(filenameExtension: "cbr") ?? .data }
    static var sevenZipArchive: UTType { UTType(filenameExtension: "7z") ?? .data }
    static var tarArchive: UTType { UTType(filenameExtension: "tar") ?? .data }
    static var tgzArchive: UTType { UTType(filenameExtension: "tgz") ?? .data }
    static var gzipArchive: UTType { UTType(filenameExtension: "gz") ?? .data }
    static var r00Archive: UTType { UTType(filenameExtension: "r00") ?? .data }
    static var z01Archive: UTType { UTType(filenameExtension: "z01") ?? .data }
}

/// Mọi loại archive mà hộp Open chấp nhận.
private let archiveContentTypes: [UTType] = [
    .zip, .rarArchive, .cbrArchive, .sevenZipArchive, .tarArchive, .tgzArchive, .gzipArchive,
    .r00Archive, .z01Archive,
]

// MARK: - Root (tab container)

/// Đọc rộng thực tế của panel preview để co/giãn cửa sổ cho vừa.
private struct PreviewWidthKey: PreferenceKey {
    static var defaultValue: Double = 0
    static func reduce(value: inout Double, nextValue: () -> Double) {
        value = nextValue()
    }
}

/// Lấy NSWindow chứa view (để resize theo nội dung).
private struct WindowAccessor: NSViewRepresentable {
    var callback: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { callback(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

struct ContentView: View {
    @State private var workspace = Workspace()

    var body: some View {
        VStack(spacing: 0) {
            TabBarView(workspace: workspace, onNewTab: openArchivePanel)
            Divider()
            if let tab = workspace.selectedTab {
                ArchiveBrowserView(tab: tab, workspace: workspace)
                    .id(tab.id)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openArchiveURLs)) { _ in
            drainPendingURLs()
        }
        .onOpenURL { url in
            // Đường SwiftUI-native cho Open With / double-click từ Finder.
            NSLog("[ZipBrowser] onOpenURL: \(url.lastPathComponent)")
            AppDelegate.debugMark("onOpenURL: \(url.path)")
            if ArchiveFormat(url: url) != nil {
                AppDelegate.pendingURLs.append(url)
                drainPendingURLs()
            }
        }
        .onAppear {
            let hadPending = !AppDelegate.pendingURLs.isEmpty
            drainPendingURLs()
            if !hadPending { restoreSessionIfNeeded() }
        }
    }

    /// Mở lại các archive của phiên trước (nếu bật trong Cài đặt).
    private func restoreSessionIfNeeded() {
        guard UserDefaults.standard.object(forKey: "restoreSession") as? Bool ?? true,
              workspace.tabs.count == 1,
              let t = workspace.selectedTab, !t.model.isArchiveOpen else { return }
        let paths = UserDefaults.standard.stringArray(forKey: "sessionArchives") ?? []
        let urls = paths.map { URL(fileURLWithPath: $0) }.filter {
            FileManager.default.fileExists(atPath: $0.path) && ArchiveFormat(url: $0) != nil
        }
        if !urls.isEmpty {
            NSLog("[ZipBrowser] restoring session: \(urls.map(\.lastPathComponent))")
            workspace.open(urls: urls)
        }
    }

    /// Lấy URL chờ mở (kể cả khi app khởi động lạnh) đưa vào tab.
    private func drainPendingURLs() {
        let urls = AppDelegate.pendingURLs
        AppDelegate.pendingURLs = []
        if !urls.isEmpty {
            NSLog("[ZipBrowser] opening in tabs: \(urls.map(\.lastPathComponent))")
            workspace.open(urls: urls)
        }
    }

    private func openArchivePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = archiveContentTypes
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            workspace.open(urls: panel.urls)
        }
    }
}

// MARK: - Thanh tab (nhiều archive chung 1 cửa sổ)

private struct TabBarView: View {
    @Bindable var workspace: Workspace
    var onNewTab: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(workspace.tabs) { tab in
                        TabItemView(
                            tab: tab,
                            isSelected: tab.id == workspace.selectedID,
                            onSelect: { workspace.selectedID = tab.id },
                            onClose: { workspace.close(id: tab.id) },
                            onCloseOthers: { workspace.closeOthers(except: tab.id) }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
            Divider()
                .frame(height: 20)
            // Nút + mở tab mới.
            Button {
                onNewTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("t")
            .help("Mở archive trong tab mới (⌘T)")
        }
        .padding(.horizontal, 8)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url, ArchiveFormat(url: url) != nil {
                        DispatchQueue.main.async { workspace.open(urls: [url]) }
                    }
                }
            }
            return true
        }
    }
}

private struct TabItemView: View {
    var tab: ArchiveTab
    var isSelected: Bool
    var onSelect: () -> Void
    var onClose: () -> Void
    var onCloseOthers: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: tab.model.isArchiveOpen ? "doc.zipper" : "plus")
                .foregroundStyle(.secondary)
            Text(tab.title)
                .lineLimit(1)
            // Chấm báo tab có sửa đổi.
            if tab.model.isArchiveOpen, tab.model.isDirty {
                Circle()
                    .fill(.orange)
                    .frame(width: 6, height: 6)
            }
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
            }
            .buttonStyle(.borderless)
            .help("Đóng tab")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: 220)
        .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture { onSelect() }
        .contextMenu {
            Button("Đóng tab") { onClose() }
            Button("Đóng các tab khác") { onCloseOthers() }
        }
    }
}

// MARK: - Archive browser (nội dung 1 tab)

private struct ArchiveBrowserView: View {
    @Bindable var tab: ArchiveTab
    @Bindable var workspace: Workspace

    @State private var window: NSWindow?
    @State private var renameTarget: ArchiveEntry?
    @State private var pendingDelete: [ArchiveEntry]?
    @State private var infoEntry: ArchiveEntry?

    private var model: ArchiveModel { tab.model }

    /// Preview có đang hiện không (cả 2 chế độ + khi tìm kiếm) — để co/giãn cửa sổ theo.
    private var isPreviewVisible: Bool {
        guard workspace.showPreview, model.isArchiveOpen, !model.visibleEntries.isEmpty else { return false }
        if model.isSearching || workspace.viewMode == .list { return true }
        return model.selection.first.flatMap({ model.entry(for: $0) })?.isDirectory == false
    }

    var body: some View {
        mainColumn
            .navigationTitle(model.archiveName.isEmpty ? "ZipBrowser" : model.archiveName)
        .searchable(text: $tab.model.searchText, prompt: "Tìm trong archive")
        .toolbar { toolbarContent }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: handleDrop)
        .background(WindowAccessor { window = $0 })
        .onPreferenceChange(PreviewWidthKey.self) { newWidth in
            if workspace.measuredPreviewWidth != newWidth {
                workspace.measuredPreviewWidth = newWidth
            }
        }
        .onChange(of: isPreviewVisible) { _, visible in
            adjustWindowForPreview(visible: visible)
        }
        .onAppear { syncSettings() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            syncSettings()
        }
        .onChange(of: model.searchText) { _, query in
            model.runContentSearch(query: query)
        }
        .onChange(of: model.searchInContent) { _, _ in
            model.runContentSearch(query: model.searchText)
        }
        .sheet(isPresented: passwordSheetBinding) {
            PasswordSheet(model: model)
        }
        .sheet(item: $renameTarget) { entry in
            RenameSheet(model: model, entry: entry)
        }
        .sheet(item: $infoEntry) { entry in
            InfoSheet(model: model, entry: entry)
        }
        .alert("Xóa khỏi archive?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("Hủy", role: .cancel) { pendingDelete = nil }
            Button("Xóa", role: .destructive) {
                if let items = pendingDelete { deleteEntries(items) }
                pendingDelete = nil
            }
        } message: {
            Text(deleteMessage)
        }
        .overlay { if model.isLoading { loadingOverlay } }
        .alert(
            "Đã xảy ra lỗi",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.clearError() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var previewEntry: ArchiveEntry? {
        model.selection.first.flatMap { model.entry(for: $0) }
    }

    /// Đồng bộ tùy chọn từ Cài đặt vào model của tab.
    private func syncSettings() {
        model.showHiddenFiles = UserDefaults.standard.bool(forKey: "showHiddenFiles")
    }

    private var passwordSheetBinding: Binding<Bool> {
        Binding(
            get: { model.needsPassword },
            set: { if !$0 { model.cancelPassword() } }
        )
    }    /// Co/giãn cửa sổ vừa khít khi panel preview hiện hoặc mất (animate).
    private func adjustWindowForPreview(visible: Bool) {
        guard let window else { return }
        let measured = workspace.measuredPreviewWidth
        let delta = (measured > 0 ? measured + 9 : 420)
        var frame = window.frame
        if visible {
            let maxWidth = window.screen?.visibleFrame.width ?? 3000
            frame.size.width = min(maxWidth, frame.size.width + delta)
        } else {
            frame.size.width = max(760, frame.size.width - delta)
        }
        window.setFrame(frame, display: true, animate: true)
    }

    /// Rộng panel preview chế độ list: ~1/3 vùng chi tiết, tối thiểu 240,
    /// không trần trên để luôn cân đối khi nới rộng cửa sổ.
    /// User kéo divider để ghi đè trong [200, 640].
    private func previewWidthBinding(total: Double) -> Binding<Double> {
        Binding(
            get: {
                if let manual = workspace.previewWidth { return manual }
                return max(240, total * 0.32)
            },
            set: { workspace.previewWidth = min(640, max(200, $0)) }
        )
    }

    // MARK: - Main column (Columns kiểu Finder / List)

    /// Bảng + panel preview dùng chung cho chế độ List và khi tìm kiếm
    /// (kể cả tìm ở chế độ Columns/Lưới — kết quả phẳng vẫn xem preview được).
    private var tableWithInspector: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ResultsTableView(
                    tab: tab,
                    onOpenFile: { model.openEntry($0) },
                    onExtractFile: { extractSingle($0) },
                    onExtractSelection: { extractSelected() },
                    onDelete: { confirmDelete($0) },
                    onRename: { renameTarget = $0 },
                    onShowInfo: { infoEntry = $0 },
                    onShare: { shareEntries($0) }
                )
                // Rộng tự động theo cửa sổ, kéo divider để chỉnh tay, double-click để reset.
                if workspace.showPreview {
                    PreviewDivider(width: previewWidthBinding(total: geo.size.width)) {
                        workspace.previewWidth = nil
                    }
                    PreviewPane(model: model, entry: previewEntry)
                        .frame(width: previewWidthBinding(total: geo.size.width).wrappedValue)
                        .reportWidth()
                }
            }
        }
    }

    /// Lưới thumbnail + panel preview.
    private var galleryWithInspector: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                GalleryView(
                    tab: tab,
                    onOpenFile: { model.openEntry($0) },
                    onDelete: { confirmDelete($0) },
                    onRename: { renameTarget = $0 },
                    onShowInfo: { infoEntry = $0 },
                    onShare: { shareEntries($0) }
                )
                if workspace.showPreview {
                    PreviewDivider(width: previewWidthBinding(total: geo.size.width)) {
                        workspace.previewWidth = nil
                    }
                    PreviewPane(model: model, entry: previewEntry)
                        .frame(width: previewWidthBinding(total: geo.size.width).wrappedValue)
                        .reportWidth()
                }
            }
        }
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            breadcrumbBar
            Divider()
            if !model.isArchiveOpen {
                welcomeView
            } else if model.isSearching && model.visibleEntries.isEmpty {
                SearchEmptyView(
                    query: model.searchText.trimmingCharacters(in: .whitespaces),
                    archiveName: model.archiveName,
                    totalFiles: model.fileCount,
                    onClear: { model.searchText = "" }
                )
            } else if !model.isSearching && workspace.viewMode == .list && model.visibleEntries.isEmpty {
                FolderEmptyView()
            } else if model.isSearching || workspace.viewMode == .list {
                // Bảng kết quả + preview (cả khi tìm ở chế độ Columns/Lưới):
                // kết quả phẳng có path/snippet, preview bên phải kéo được.
                tableWithInspector
            } else if workspace.viewMode == .gallery {
                galleryWithInspector
            } else {
                ColumnBrowserView(
                    tab: tab,
                    showPreview: workspace.showPreview,
                    manualPreviewWidth: $workspace.columnPreviewWidth,
                    onOpenFile: { model.openEntry($0) },
                    onExtractFile: { extractSingle($0) },
                    onDelete: { confirmDelete($0) },
                    onRename: { renameTarget = $0 },
                    onShowInfo: { infoEntry = $0 },
                    onShare: { shareEntries($0) }
                )
            }
            Divider()
            statusBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Breadcrumb + bộ lọc tìm kiếm

    private var breadcrumbBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Button {
                    tab.showFolder("")
                } label: {
                    Image(systemName: model.archiveName.isEmpty ? "doc.zipper" : "archivebox")
                }
                .buttonStyle(.plain)
                .help("Về thư mục gốc")
                .disabled(!model.isArchiveOpen)

                Text(model.archiveName.isEmpty ? "Chưa mở archive" : model.archiveName)
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.trailing, 4)

                ForEach(model.breadcrumbs, id: \.path) { crumb in
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Button(crumb.name) {
                        tab.showFolder(crumb.path)
                    }
                    .buttonStyle(.link)
                    .lineLimit(1)
                }
                Spacer()
                if model.isSearching {
                    if model.isContentSearching {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 16, height: 16)
                    }
                    Text("\(model.visibleEntries.count) kết quả")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            if model.isSearching {
                searchFilterRow
            }
        }
    }

    /// Hàng lọc khi tìm kiếm: loại file, dung lượng, tìm trong nội dung.
    private var searchFilterRow: some View {
        HStack(spacing: 8) {
            Picker("Loại", selection: $tab.model.searchKind) {
                ForEach(SearchKindFilter.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 130)
            Picker("Dung lượng", selection: $tab.model.searchSize) {
                ForEach(SearchSizeFilter.allCases) { size in
                    Text(size.rawValue).tag(size)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 140)
            Picker("Ngày sửa", selection: $tab.model.searchDate) {
                ForEach(SearchDateFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 130)
            Toggle("Trong nội dung", isOn: $tab.model.searchInContent)
                .toggleStyle(.checkbox)
                .help("Tìm cả bên trong nội dung file văn bản (chậm hơn)")
                .onChange(of: model.searchInContent) { _, _ in
                    model.runContentSearch(query: model.searchText)
                }
            Spacer()
            if model.contentTruncated {
                Text("Nhiều file quá — kết quả có thể chưa đủ, hãy thu hẹp từ khóa")
                    .foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    // MARK: - Welcome / status / loading

    @State private var welcomeRecentsTick = 0

    private var welcomeView: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
            Text("ZipBrowser")
                .font(.largeTitle)
                .bold()
            Text("Xem, tìm kiếm và giải nén ZIP • RAR • 7Z • TAR")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Mở archive…") { openArchivePanel() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("o")
                Button("Tạo ZIP mới…") { createZipPanel() }
                    .buttonStyle(.bordered)
            }
            let recents = Workspace.recentArchives()
            if !recents.isEmpty {
                VStack(spacing: 6) {
                    HStack {
                        Text("Mở gần đây")
                            .font(.headline)
                        Spacer()
                        Button("Xóa hết") {
                            Workspace.clearRecents()
                            welcomeRecentsTick += 1
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                    .frame(maxWidth: 420)
                    ForEach(recents.prefix(6), id: \.self) { url in
                        HStack(spacing: 8) {
                            Image(systemName: "doc.zipper")
                                .foregroundStyle(.secondary)
                            Button(url.lastPathComponent) {
                                workspace.open(urls: [url])
                            }
                            .buttonStyle(.link)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            Spacer()
                            Button {
                                Workspace.removeRecent(url)
                                welcomeRecentsTick += 1
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.borderless)
                            .help("Xóa khỏi danh sách")
                        }
                        .frame(maxWidth: 420)
                    }
                    Text("…hoặc kéo thả file vào cửa sổ")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 8)
            }
        }
        .id(welcomeRecentsTick)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var statusBar: some View {
        HStack {
            if model.isArchiveOpen {
                if let format = model.format {
                    Text(format.displayName)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                }
                Text("\(model.folderCount) thư mục • \(model.fileCount) file")
                if !model.selection.isEmpty {
                    let sel = model.selection.compactMap { model.entry(for: $0) }.filter { !$0.isDirectory }
                    let bytes = sel.reduce(UInt64(0)) { $0 + $1.size }
                    Text("• Đã chọn \(sel.count): \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))")
                        .monospacedDigit()
                }
                Spacer()
                Text("Tổng: \(ByteCountFormatter.string(fromByteCount: Int64(model.totalUncompressed), countStyle: .file))")
            } else {
                Text("Chưa mở archive")
                Spacer()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.15)
            VStack(spacing: 10) {
                if let done = model.progressDone {
                    ProgressView(value: Double(done), total: Double(max(1, model.progressTotal))) {
                        Text("Đang giải nén \(done)/\(model.progressTotal)…")
                    }
                    .frame(width: 260)
                    Button("Hủy") { model.cancelRequested = true }
                        .buttonStyle(.borderless)
                } else {
                    ProgressView("Đang xử lý…")
                }
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button("Mở archive…") { openArchivePanel() }
                    .keyboardShortcut("o")
                Divider()
                Button("Archive ZIP mới từ thư mục…") { createZipPanel() }
                Button("Thêm file vào archive này…") { addFilesPanel() }
                    .disabled(!(model.isArchiveOpen && model.format == .zip))
            } label: {
                Label("Mở", systemImage: "folder")
                    .labelStyle(.titleAndIcon)
            }
            .help("Mở archive, tạo ZIP mới hoặc thêm file vào ZIP")

            Menu {
                Button("Giải nén mục đã chọn…") { extractSelected() }
                    .disabled(model.selection.isEmpty)
                Button("Giải nén tất cả…") { extractAll() }
                    .disabled(!model.isArchiveOpen)
            } label: {
                Label("Giải nén", systemImage: "square.and.arrow.down")
                    .labelStyle(.titleAndIcon)
            }
            .help("Giải nén ra thư mục")
            .disabled(!model.isArchiveOpen)
        }
        ToolbarItem(placement: .principal) {
            Picker("Chế độ xem", selection: $workspace.viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Image(systemName: mode.systemIcon)
                        .help(mode.rawValue)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 152)
            .help("Chuyển chế độ xem Cột / Danh sách / Lưới")
            .disabled(!model.isArchiveOpen)
        }
        ToolbarItem {
            Button {
                workspace.showPreview.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .help("Bật/tắt xem trước")
        }
    }

    // MARK: - Actions

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, ArchiveFormat(url: url) != nil {
                    DispatchQueue.main.async { tab.open(url: url) }
                }
            }
        }
        return true
    }

    private func openArchivePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = archiveContentTypes
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            workspace.open(urls: panel.urls)
        }
    }

    /// Tạo file .zip mới từ file/thư mục do user chọn.
    private func createZipPanel() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = true
        open.allowsMultipleSelection = true
        open.prompt = "Chọn để nén"
        open.message = "Chọn file hoặc thư mục cần nén thành .zip"
        guard open.runModal() == .OK, !open.urls.isEmpty else { return }
        let save = NSSavePanel()
        save.allowedContentTypes = [.zip]
        let firstName = (open.urls.first!.lastPathComponent as NSString).deletingPathExtension
        save.nameFieldStringValue = firstName + ".zip"
        save.directoryURL = open.urls.first!.deletingLastPathComponent()
        guard save.runModal() == .OK, let dest = save.url else { return }
        let urls = open.urls
        model.isLoading = true
        Task {
            do {
                let count = try await Task.detached(priority: .userInitiated) {
                    try ArchiveModel.createZip(containing: urls, to: dest)
                }.value
                model.isLoading = false
                if count == 0 {
                    model.errorMessage = "Không thêm được mục nào (có thể trùng tên)."
                } else {
                    workspace.open(urls: [dest])
                }
            } catch {
                model.isLoading = false
                reportError(error)
            }
        }
    }

    /// Thêm file/thư mục vào file .zip đang mở (đặt dưới thư mục hiện tại).
    private func addFilesPanel() {
        guard model.isArchiveOpen, model.format == .zip, let zipURL = model.archiveURL else {
            model.errorMessage = "Chỉ thêm được file vào archive .zip (RAR/7Z/TAR chỉ đọc)."
            return
        }
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = true
        open.allowsMultipleSelection = true
        open.prompt = "Thêm vào archive"
        open.message = "Chọn file hoặc thư mục để thêm dưới '\(model.currentPath.isEmpty ? "gốc" : model.currentPath)'"
        guard open.runModal() == .OK, !open.urls.isEmpty else { return }
        let urls = open.urls
        let basePath = model.currentPath
        let existing = Set(model.allEntries.map(\.path))
        model.isLoading = true
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ArchiveModel.addItems(urls, toZip: zipURL, basePath: basePath, existing: existing)
                }.value
                model.refresh()
                model.isDirty = true
                model.isLoading = false
                if result.added == 0 {
                    model.errorMessage = "Không thêm được mục nào (có thể đã tồn tại trong archive)."
                }
            } catch {
                model.isLoading = false
                reportError(error)
            }
        }
    }

    private func saveDirectoryPanel() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Giải nén vào đây"
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Đích giải nén theo Cài đặt: cạnh file (cùng tên) hoặc hỏi mỗi lần.
    private func extractionDestination() -> URL? {
        if UserDefaults.standard.bool(forKey: "extractBesideArchive"),
           let archive = model.archiveURL {
            return QuickExtractor.outputDirectory(for: archive)
        }
        return saveDirectoryPanel()
    }

    /// Hiện kết quả trong Finder nếu user bật tùy chọn.
    private func revealIfNeeded(_ url: URL) {
        if UserDefaults.standard.object(forKey: "revealAfterExtract") as? Bool ?? true {
            NSWorkspace.shared.open(url)
        }
    }

    /// Chia sẻ file qua Share sheet chuẩn macOS (AirDrop, Mail, Lưu…).
    private func shareEntries(_ entries: [ArchiveEntry]) {
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty else {
            model.errorMessage = "Hãy chọn ít nhất một file để chia sẻ."
            return
        }
        model.isLoading = true
        Task {
            do {
                var urls: [URL] = []
                for e in files { urls.append(try model.extractedURL(for: e)) }
                model.isLoading = false
                SharePresenter.share(urls: urls)
            } catch {
                model.isLoading = false
                reportError(error)
            }
        }
    }

    private func extractSingle(_ entry: ArchiveEntry) {
        guard !entry.isDirectory else { return }
        guard let dest = extractionDestination() else { return }
        extractWithProgress(entries: [entry], to: dest)
    }

    /// Giải nén từng file với tiến trình % + nút Hủy.
    /// ZIP nhiều file: chia N luồng song song (N theo Cài đặt, mặc định 4).
    /// RAR/7Z/TAR: tuần tự (tránh tranh chấp giải nén solid).
    private func extractWithProgress(entries: [ArchiveEntry], to dest: URL) {
        model.isLoading = true
        model.cancelRequested = false
        model.progressTotal = entries.count
        model.progressDone = 0
        let threads = max(1, UserDefaults.standard.integer(forKey: "extractThreads"))
        let parallel = entries.count >= 8 && model.format == .zip && threads > 1
        Task {
            do {
                guard let reader = model.readerSnapshot() else {
                    throw ArchiveReaderError.openFailed("Chưa mở archive.")
                }
                try await Task.detached(priority: .userInitiated) {
                    if parallel {
                        let chunks = entries.chunked(into: max(1, (entries.count + threads - 1) / threads))
                        var done = 0
                        try await withThrowingTaskGroup(of: Int.self) { group in
                            for chunk in chunks {
                                group.addTask {
                                    var n = 0
                                    for (i, e) in chunk.enumerated() {
                                        if i % 10 == 0 {
                                            let cancelled = await MainActor.run { model.cancelRequested }
                                            if cancelled { throw CancellationError() }
                                        }
                                        _ = try reader.extract(entry: e, to: dest)
                                        n += 1
                                    }
                                    return n
                                }
                            }
                            for try await n in group {
                                done += n
                                let d = done
                                await MainActor.run { model.progressDone = d }
                            }
                        }
                    } else {
                        for (i, e) in entries.enumerated() {
                            if i % 10 == 0 {
                                let cancelled = await MainActor.run { model.cancelRequested }
                                if cancelled { throw CancellationError() }
                            }
                            _ = try reader.extract(entry: e, to: dest)
                            let done = i + 1
                            if done % 5 == 0 || done == entries.count {
                                await MainActor.run { model.progressDone = done }
                            }
                        }
                    }
                }.value
                revealIfNeeded(dest)
                deleteSourceIfNeeded()
            } catch is CancellationError {
                model.errorMessage = "Đã hủy giải nén."
            } catch {
                reportError(error)
            }
            model.isLoading = false
            model.progressDone = nil
            model.cancelRequested = false
        }
    }

    /// Xóa file archive gốc sau khi giải nén xong (nếu bật trong Cài đặt),
    /// rồi đóng tab vì file không còn tồn tại.
    private func deleteSourceIfNeeded() {
        guard UserDefaults.standard.bool(forKey: "deleteSourceAfterExtract"),
              let src = model.archiveURL,
              FileManager.default.fileExists(atPath: src.path) else { return }
        do {
            try FileManager.default.removeItem(at: src)
            workspace.close(id: tab.id)
        } catch {
            model.errorMessage = "Giải nén xong nhưng không xóa được file gốc: \(error.localizedDescription)"
        }
    }

    private func extractSelected() {
        let entries = model.selection.compactMap { model.entry(for: $0) }.filter { !$0.isDirectory }
        guard !entries.isEmpty else {
            model.errorMessage = "Hãy chọn ít nhất một file để giải nén."
            return
        }
        guard let dest = extractionDestination() else { return }
        extractWithProgress(entries: entries, to: dest)
    }

    private func extractAll() {
        guard let dest = extractionDestination() else { return }
        let entries = model.allEntries.filter { !$0.isDirectory }
        guard !entries.isEmpty else {
            model.errorMessage = "Archive không có file nào để giải nén."
            return
        }
        extractWithProgress(entries: entries, to: dest)
    }

    // MARK: - Xóa / đổi tên (chỉ .zip)

    private func confirmDelete(_ entries: [ArchiveEntry]) {
        guard model.isArchiveOpen else { return }
        guard model.format == .zip else {
            model.errorMessage = "Chỉ xóa được file trong archive .zip (RAR/7Z/TAR chỉ đọc)."
            return
        }
        pendingDelete = entries.isEmpty ? nil : entries
    }

    private var deleteMessage: String {
        guard let items = pendingDelete else { return "" }
        let files = items.filter { !$0.isDirectory }.count
        let dirs = items.count - files
        var parts: [String] = []
        if files > 0 { parts.append("\(files) file") }
        if dirs > 0 { parts.append("\(dirs) thư mục (kèm toàn bộ bên trong)") }
        return "Các mục đã xóa không thể khôi phục.\n\(parts.joined(separator: ", ")) trong \(model.archiveName) sẽ bị xóa vĩnh viễn."
    }

    private func deleteEntries(_ entries: [ArchiveEntry]) {
        model.isLoading = true
        defer { model.isLoading = false }
        do {
            try model.deleteEntries(entries)
            model.isDirty = true
            model.refresh()
        } catch {
            reportError(error)
        }
    }

    /// Báo lỗi thống nhất: lỗi auth thì bật sheet mật khẩu + message thân thiện.
    private func reportError(_ error: Error) {
        if let e = error as? ArchiveReaderError, case .authRequired = e {
            model.flagAuth()
            model.errorMessage = "Archive này cần mật khẩu để mở."
        } else {
            model.errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Chia sẻ file (Share sheet chuẩn macOS)

private struct SharePresenter {
    @MainActor
    static func share(urls: [URL]) {
        guard let view = NSApp.keyWindow?.contentView else { return }
        NSSharingServicePicker(items: urls as [Any])
            .show(relativeTo: .zero, of: view, preferredEdge: .minY)
    }
}

// MARK: - Divider kéo co giãn panel preview

/// Vạch phân cách kéo được: hover hiện con trỏ resize, kéo chỉnh rộng,
/// double-click reset về tự động.
struct PreviewDivider: View {
    var width: Binding<Double>
    var onReset: () -> Void

    @State private var dragStart: Double?

    var body: some View {
        ZStack {
            Divider()
            Color.clear
                .frame(width: 9)
                .contentShape(Rectangle())
                .onHover { hovering in
                    if hovering {
                        NSCursor.resizeLeftRight.push()
                    } else {
                        NSCursor.pop()
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if dragStart == nil { dragStart = width.wrappedValue }
                            width.wrappedValue = (dragStart ?? width.wrappedValue) - value.translation.width
                        }
                        .onEnded { _ in dragStart = nil }
                )
                .onTapGesture(count: 2, perform: onReset)
        }
        .frame(width: 9)
        .help("Kéo để chỉnh rộng panel • Double-click để tự động")
    }
}

// MARK: - Empty states

/// Không có kết quả tìm kiếm: hiện từ khóa, phạm vi, nút xóa + gợi ý.
private struct SearchEmptyView: View {
    var query: String
    var archiveName: String
    var totalFiles: Int
    var onClear: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(.quaternary)
                    .frame(width: 88, height: 88)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            Text("Không tìm thấy kết quả")
                .font(.title3)
                .bold()
            Text("Không có file nào khớp với \"\(query)\"\nĐã tìm trong \(totalFiles) file của \(archiveName)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            VStack(alignment: .leading, spacing: 4) {
                Label("Kiểm tra lại chính tả", systemImage: "textformat.abc")
                Label("Thử từ khóa ngắn hơn hoặc ít từ hơn", systemImage: "scissors")
            }
            .font(.callout)
            .foregroundStyle(.tertiary)
            .padding(.top, 2)
            Button("Xóa tìm kiếm") { onClear() }
                .buttonStyle(.bordered)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

/// Thư mục hiện tại không có mục nào (chế độ Danh sách).
private struct FolderEmptyView: View {
    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(.quaternary)
                    .frame(width: 88, height: 88)
                Image(systemName: "folder")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            Text("Thư mục trống")
                .font(.title3)
                .bold()
            Text("Thư mục này không chứa file hay thư mục con nào")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

/// Báo rộng thực tế của panel preview lên PreferenceKey.
extension View {
    func reportWidth() -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: PreviewWidthKey.self, value: geo.size.width)
            }
        }
    }
}

// MARK: - Sheet nhập mật khẩu

private struct PasswordSheet: View {
    var model: ArchiveModel
    @State private var password = ""

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.quaternary)
                    .frame(width: 56, height: 56)
                Image(systemName: "lock.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
            }
            Text("Archive được bảo vệ bằng mật khẩu")
                .font(.headline)
            if model.passwordRejected {
                Text("Mật khẩu chưa đúng, vui lòng thử lại.")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            SecureField("Mật khẩu", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
            HStack {
                Button("Hủy") { model.cancelPassword() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Mở archive") { model.retryWithPassword(password) }
                    .buttonStyle(.borderedProminent)
                    .disabled(password.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: 260)
            Text("Mật khẩu chỉ giữ trong phiên làm việc, không lưu ra đĩa.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(width: 340)
    }
}

// MARK: - Sheet đổi tên (chỉ .zip)

private struct RenameSheet: View {
    var model: ArchiveModel
    var entry: ArchiveEntry

    @Environment(\.dismiss) private var dismiss
    @State private var newName: String = ""

    var body: some View {
        VStack(spacing: 14) {
            Text("Đổi tên")
                .font(.headline)
            Text(entry.path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
            TextField("Tên mới", text: $newName)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 300)
                .onAppear { newName = entry.name }
            HStack {
                Button("Hủy") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Lưu") {
                    do {
                        try model.renameEntry(entry, to: newName)
                        model.isDirty = true
                        model.refresh()
                        dismiss()
                    } catch {
                        model.errorMessage = error.localizedDescription
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: 300)
        }
        .padding(20)
        .frame(width: 360)
    }
}

// MARK: - Sheet thông tin file (⌘I)

private struct InfoSheet: View {
    var model: ArchiveModel
    var entry: ArchiveEntry

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: entry.systemIcon)
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                    .frame(width: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(entry.kindDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
                infoRow("Vị trí", entry.parentPath.isEmpty ? "(gốc archive)" : entry.parentPath)
                if !entry.isDirectory {
                    infoRow("Dung lượng", ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                    infoRow("Đã nén", entry.compressedSize == 0 ? "—" : ByteCountFormatter.string(fromByteCount: Int64(entry.compressedSize), countStyle: .file))
                    infoRow("Tỉ lệ nén", ratioString)
                    if let crc = entry.checksum {
                        infoRow("CRC32", String(format: "%08X", crc))
                    }
                    infoRow("Nén bằng", entry.compressionName ?? "—")
                }
                infoRow("Ngày sửa", entry.modifiedDate?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                infoRow("Mã hóa", encryptionString)
            }
            .font(.callout)
            .padding(16)
        }
        .frame(width: 400)
    }

    private var ratioString: String {
        guard !entry.isDirectory, entry.size > 0, entry.compressedSize > 0 else { return "—" }
        let ratio = 100 * (1 - Double(entry.compressedSize) / Double(entry.size))
        return String(format: "%.1f%%", max(0, ratio))
    }

    private var encryptionString: String {
        switch entry.isEncrypted {
        case .some(true): return "Có"
        case .some(false): return "Không"
        case .none: return "Không rõ"
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .lineLimit(3)
                .textSelection(.enabled)
                .gridColumnAlignment(.leading)
        }
    }
}

