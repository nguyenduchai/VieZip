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

struct ContentView: View {
    @State private var workspace = Workspace()

    var body: some View {
        VStack(spacing: 0) {
            TabBarView(workspace: workspace, onNewTab: openArchivePanel)
                .disabled(workspace.selectedTab?.model.isLoading == true)
            Divider()
            if let tab = workspace.selectedTab {
                ArchiveBrowserView(tab: tab, workspace: workspace)
                    .id(tab.id)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openArchiveURLs)) { _ in
            drainPendingURLs()
        }
        .onChange(of: workspace.selectedTab?.model.isLoading) { _, isLoading in
            if isLoading == false { drainPendingURLs() }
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
        guard workspace.selectedTab?.model.isLoading != true else { return }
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
            .help("Mở tệp nén trong tab mới (⌘T)")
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

    @State private var renameTarget: ArchiveEntry?
    @State private var pendingDelete: [ArchiveEntry]?
    @State private var infoEntry: ArchiveEntry?
    @State private var extractionRequest: ExtractionRequest?
    @State private var retryExtraction: ExtractionOptions?
    @State private var conflictMessage = ""
    @State private var showConflicts = false
    @State private var completionMessage = ""
    @State private var showCompletion = false
    @State private var closeAfterCompletion = false
    @State private var showArchiveInfo = false
    @State private var quickLookEntry: ArchiveEntry?

    private var model: ArchiveModel { tab.model }

    var body: some View {
        mainColumn
            .navigationTitle(model.archiveName.isEmpty ? "ZipBrowser" : model.archiveName)
        .searchable(text: $tab.model.searchText, prompt: "Tìm trong tệp nén")
        .toolbar { toolbarContent }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: handleDrop)
        .onAppear { syncSettings() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            syncSettings()
        }
        .onChange(of: model.searchText) { _, query in
            model.runContentSearch(query: query)
        }
        .onChange(of: model.searchScope) { _, _ in
            model.runContentSearch(query: model.searchText)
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
        .sheet(isPresented: $showArchiveInfo) {
            VStack(spacing: 0) {
                ArchiveInformation(model: model, entry: nil)
                Button("Đóng") { showArchiveInfo = false }.padding()
                    .keyboardShortcut(.cancelAction)
            }.frame(width: 460, height: 420)
        }
        .sheet(item: $quickLookEntry) { entry in
            VStack(spacing: 0) {
                PreviewPane(model: model, entry: entry)
                Button("Đóng") { quickLookEntry = nil }.padding(10)
                    .keyboardShortcut(.cancelAction)
            }.frame(width: 720, height: 580)
        }
        .sheet(item: $extractionRequest) { request in
            if let archive = model.archiveURL {
                ExtractionOptionsSheet(archiveURL: archive, entries: model.allEntries,
                                       selectedPaths: request.selectedPaths, onExtract: runExtraction)
            }
        }
        .alert("Có mục trùng tên", isPresented: $showConflicts) {
            Button("Hủy", role: .cancel) { retryExtraction = nil }
            Button("Giữ cả hai") { retryWithPolicy(.keepBoth) }
            Button("Bỏ qua") { retryWithPolicy(.skip) }
            Button("Thay thế tệp", role: .destructive) { retryWithPolicy(.replace) }
        } message: { Text(conflictMessage) }
        .alert("Giải nén hoàn tất", isPresented: $showCompletion) {
            Button("OK") {
                if closeAfterCompletion { workspace.close(id: tab.id) }
            }
        } message: { Text(completionMessage) }
        .alert("Xóa khỏi tệp nén?", isPresented: Binding(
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

    /// Đồng bộ tùy chọn từ Cài đặt vào model của tab.
    private func syncSettings() {
        model.showHiddenFiles = UserDefaults.standard.bool(forKey: "showHiddenFiles")
    }

    private var passwordSheetBinding: Binding<Bool> {
        Binding(
            get: { model.needsPassword },
            set: { if !$0 { model.cancelPassword() } }
        )
    }

    /// Dùng chiều rộng nội bộ; không đổi frame cửa sổ khi chọn tệp hoặc bật xem trước.
    private func previewWidthBinding(total: Double) -> Binding<Double> {
        let maximum = max(240, total - 320)
        return Binding(
            get: { min(maximum, max(240, workspace.previewWidth ?? total * 0.34)) },
            set: { workspace.previewWidth = min(maximum, max(240, $0)) }
        )
    }

    private func sidebarWidthBinding(total: Double) -> Binding<Double> {
        Binding(get: { min(280, min(total * 0.26, max(160, workspace.sidebarWidth))) },
                set: { workspace.sidebarWidth = min(280, max(160, $0)) })
    }

    private var tableWithInspector: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                if workspace.showSidebar {
                    ArchiveSidebar(tab: tab, onArchiveInfo: { showArchiveInfo = true })
                        .frame(width: sidebarWidthBinding(total: geo.size.width).wrappedValue)
                    PreviewDivider(width: sidebarWidthBinding(total: geo.size.width), growsToRight: true) {
                        workspace.sidebarWidth = 200
                    }
                }
                detailWithInspector(total: geo.size.width - (workspace.showSidebar ? sidebarWidthBinding(total: geo.size.width).wrappedValue + 9 : 0))
            }
        }
    }

    private func detailWithInspector(total: Double) -> some View {
        HStack(spacing: 0) {
            Group {
                if model.visibleEntries.isEmpty {
                    if model.isSearching {
                        SearchEmptyView(query: model.searchText, archiveName: model.archiveName,
                                        totalFiles: model.fileCount, onClear: { model.searchText = "" })
                    } else { FolderEmptyView() }
                } else if workspace.viewMode == .gallery && !model.isSearching {
                    GalleryView(tab: tab, onOpenFile: { model.openEntry($0) },
                                onExtractFile: extractSingle,
                                onDelete: { confirmDelete($0) }, onRename: { renameTarget = $0 },
                                onShowInfo: showEntryInfo, onShare: shareEntries,
                                onQuickLook: { quickLookEntry = $0 })
                } else {
                    ResultsTableView(tab: tab, onOpenFile: { model.openEntry($0) },
                                     onExtractFile: extractSingle, onExtractSelection: extractSelected,
                                     onDelete: { confirmDelete($0) }, onRename: { renameTarget = $0 },
                                     onShowInfo: showEntryInfo, onShare: shareEntries,
                                     onQuickLook: { quickLookEntry = $0 })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if workspace.showPreview {
                PreviewDivider(width: previewWidthBinding(total: total)) { workspace.previewWidth = nil }
                ArchiveInspector(model: model, section: $tab.inspectorSection) { entries in
                    extractionRequest = ExtractionRequest(selectedPaths: Set(entries.map(\.path)))
                }
                .frame(width: previewWidthBinding(total: total).wrappedValue)
            }
        }
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            breadcrumbBar
            Divider()
            if !model.isArchiveOpen {
                welcomeView
            } else if workspace.viewMode == .columns && !model.isSearching {
                ColumnBrowserView(tab: tab, showPreview: workspace.showPreview,
                                  manualPreviewWidth: $workspace.columnPreviewWidth,
                                  onOpenFile: { model.openEntry($0) }, onExtractFile: extractSingle,
                                  onDelete: { confirmDelete($0) }, onRename: { renameTarget = $0 },
                                  onShowInfo: showEntryInfo, onShare: shareEntries,
                                  onQuickLook: { quickLookEntry = $0 })
            } else {
                tableWithInspector
            }
            Divider()
            statusBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func showEntryInfo(_ entry: ArchiveEntry) {
        model.selection = [entry.id]
        tab.inspectorSection = .info
        workspace.showPreview = true
        if workspace.viewMode == .columns { infoEntry = entry }
    }

    // MARK: - Breadcrumb + bộ lọc tìm kiếm

    private var breadcrumbBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button { tab.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!tab.canGoBack || model.isLoading)
                    .help("Thư mục trước")
                Button { tab.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!tab.canGoForward || model.isLoading)
                    .help("Thư mục tiếp theo")
                Divider().frame(height: 18)
                Button {
                    tab.showFolder("")
                } label: {
                    Image(systemName: model.archiveName.isEmpty ? "doc.zipper" : "archivebox")
                }
                .buttonStyle(.plain)
                .help("Về thư mục gốc")
                .disabled(!model.isArchiveOpen)

                Text(model.archiveName.isEmpty ? "Chưa mở tệp nén" : model.archiveName)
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
            Picker("Phạm vi", selection: $tab.model.searchScope) {
                ForEach(ArchiveSearchScope.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu).frame(maxWidth: 180)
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
                Button("Mở tệp nén…") { openArchivePanel() }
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
                Text("Chưa mở tệp nén")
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
                        Text(model.cancelRequested ? "Đang hủy… chờ mục đang xử lý hoàn tất" : "Đang giải nén \(done)/\(model.progressTotal) mục…")
                    }
                    .frame(width: 260)
                    Button("Hủy") { model.cancelRequested = true }
                        .buttonStyle(.borderless)
                        .disabled(model.cancelRequested)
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
        ToolbarItemGroup(placement: .navigation) {
            Button(action: openArchivePanel) { toolbarLabel("Mở…", icon: "folder") }
                .keyboardShortcut("o")
                .help("Mở một hoặc nhiều tệp nén")
            Button(action: createZipPanel) { toolbarLabel("Tạo ZIP…", icon: "doc.badge.plus") }
                .disabled(model.isLoading)
            Button(action: addFilesPanel) { toolbarLabel("Thêm…", icon: "plus") }
                .disabled(!model.isArchiveOpen || model.format != .zip || model.isLoading)
                .help(model.format?.isReadOnly == true ? "Định dạng này chỉ hỗ trợ đọc và giải nén" : "Thêm tệp hoặc thư mục vào ZIP")
        }
        ToolbarItem(placement: .primaryAction) {
            Button(action: extractAll) { toolbarLabel("Giải nén…", icon: "square.and.arrow.down") }
                .tint(.accentColor)
                .disabled(!model.isArchiveOpen || model.isLoading)
                .help("Chọn phạm vi, thư mục đích và cách xử lý trùng tên")
        }
        ToolbarItem(placement: .principal) {
            Picker("Chế độ xem", selection: $workspace.viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Image(systemName: mode.systemIcon).help(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 125)
            .disabled(!model.isArchiveOpen)
        }
        ToolbarItemGroup {
            Button { workspace.showSidebar.toggle() } label: {
                Label("Cây thư mục", systemImage: "sidebar.left")
            }
            .disabled(!model.isArchiveOpen || (workspace.viewMode == .columns && !model.isSearching))
            .help("Bật/tắt cây thư mục")
            Button { workspace.showPreview.toggle() } label: {
                Label("Xem trước", systemImage: "sidebar.right")
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .help("Bật/tắt vùng Xem trước và Thông tin")
        }
    }

    private func toolbarLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(title)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    // MARK: - Actions

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !model.isLoading else { return false }
        Task {
            var urls: [URL] = []
            for provider in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
                }
                if let url { urls.append(url) }
            }
            let archives = urls.filter { ArchiveFormat(url: $0) != nil }
            let sources = urls.filter { ArchiveFormat(url: $0) == nil }
            if !sources.isEmpty {
                if model.isArchiveOpen && model.format == .zip { addFiles(sources) }
                else { model.errorMessage = "Hãy mở một tệp ZIP để thêm tệp hoặc thư mục." }
            }
            if !archives.isEmpty { workspace.open(urls: archives) }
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
        guard model.isArchiveOpen, model.format == .zip else {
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
        addFiles(open.urls)
    }

    private func addFiles(_ urls: [URL]) {
        guard let zipURL = model.archiveURL, model.format == .zip, !model.isLoading else { return }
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
        extractionRequest = ExtractionRequest(selectedPaths: [entry.path])
    }

    private func extractSelected() {
        guard !model.selection.isEmpty else { return }
        extractionRequest = ExtractionRequest(selectedPaths: model.selection)
    }

    private func extractAll() {
        extractionRequest = ExtractionRequest(selectedPaths: nil)
    }

    private func retryWithPolicy(_ policy: ExtractionConflictPolicy) {
        guard var options = retryExtraction else { return }
        options.conflictPolicy = policy
        retryExtraction = nil
        runExtraction(options)
    }

    private func runExtraction(_ options: ExtractionOptions) {
        guard let archive = model.archiveURL, let reader = model.readerSnapshot() else { return }
        let entries = model.allEntries
        let threads = model.format == .zip ? max(1, UserDefaults.standard.integer(forKey: "extractThreads")) : 1
        model.isLoading = true
        model.cancelRequested = false
        model.progressDone = 0
        model.progressTotal = ExtractionPlan.expandedEntries(all: entries, selectedPaths: options.selectedPaths).count
        Task {
            defer {
                model.isLoading = false
                model.progressDone = nil
                model.cancelRequested = false
            }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await ExtractionService.run(reader: reader, archiveURL: archive,
                                                    allEntries: entries, options: options, threads: threads,
                                                    cancelled: { await MainActor.run { model.cancelRequested } },
                                                    progress: { done, total in
                                                        await MainActor.run {
                                                            model.progressDone = done
                                                            model.progressTotal = total
                                                        }
                                                    })
                }.value
                closeAfterCompletion = false
                completionMessage = "Đã giải nén \(result.completed) mục. Bỏ qua \(result.skipped) mục.\n\nĐích: \(result.destination.path)"
                if options.trashSource && result.mayTrashSource {
                    do {
                        try FileManager.default.trashItem(at: archive, resultingItemURL: nil)
                        closeAfterCompletion = true
                        completionMessage += "\n\nTệp nén gốc đã được chuyển vào Thùng rác."
                    } catch {
                        completionMessage += "\n\nTệp nén gốc được giữ lại: \(error.localizedDescription)"
                    }
                }
                if options.reveal { NSWorkspace.shared.open(result.destination) }
                showCompletion = true
            } catch let conflict as ExtractionConflict {
                retryExtraction = options
                conflictMessage = conflict.errorDescription ?? "Có mục trùng tên."
                conflictMessage += "\n\n" + conflict.paths.prefix(5).joined(separator: "\n")
                showConflicts = true
            } catch is CancellationError {
                model.errorMessage = "Đã hủy giải nén. Các mục đã hoàn tất được giữ tại thư mục đích; tệp nén gốc được giữ lại."
            } catch { reportError(error) }
        }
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
    var growsToRight = false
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
                            width.wrappedValue = (dragStart ?? width.wrappedValue) + (growsToRight ? value.translation.width : -value.translation.width)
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
            Text("Tệp nén được bảo vệ bằng mật khẩu")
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
                Button("Mở tệp nén") { model.retryWithPassword(password) }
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
