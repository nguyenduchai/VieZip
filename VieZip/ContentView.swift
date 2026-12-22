import AppKit
import Combine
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
    @Bindable var workspace: Workspace
    var onReady: (@escaping () -> Void) -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // Khung chia cột là GỐC của cửa sổ, như hệ thống mong đợi. Đặt view khác phía trên nó
        // làm hệ thống tưởng mép trên vẫn nằm dưới thanh công cụ và phủ mờ hàng đầu của nội dung.
        BrowserShell(workspace: workspace)
        .focusedSceneValue(\.isArchiveBrowserWindow, true)
        .onAppear {
            onReady { openWindow(id: "archive-browser") }
            workspace.refreshRecentArchives()
        }
    }
}

// MARK: - Hàng tab

/// Một hàng riêng trải hết bề rộng cửa sổ. Ít tab thì nhóm tab co gọn bên trái;
/// nhiều tab thì cuộn ngang, tự cuộn tới tab đang chọn và có thêm menu danh sách tab.
private struct TabStrip: View {
    @Bindable var workspace: Workspace
    /// Ống kính của tab đang chọn trượt giữa các tab (matched geometry).
    @Namespace private var lens

    private static let tabSpacing = CGFloat(TabStripMetrics.tabSpacing)
    private static let capsuleInset = CGFloat(TabStripMetrics.capsuleInset)

    var body: some View {
        GeometryReader { geo in
            let metrics = TabStripMetrics(width: geo.size.width, count: workspace.tabs.count)
            let tabWidth = CGFloat(metrics.tabWidth)
            let overflows = metrics.overflows
            HStack(spacing: 6) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Self.tabSpacing) {
                            ForEach(workspace.tabs) { tab in
                                CompactTabItem(tab: tab, workspace: workspace, lens: lens)
                                    .frame(width: tabWidth, height: UI.Tabs.itemHeight)
                                    .id(tab.id)
                            }
                        }
                        .padding(Self.capsuleInset)
                    }
                    .frame(width: CGFloat(metrics.visibleWidth), height: UI.Tabs.capsuleHeight)
                    .glassEffect(.regular, in: .capsule)
                    .onChange(of: workspace.selectedID) { _, id in
                        guard let id else { return }
                        withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(id) }
                    }
                    .onAppear { if let id = workspace.selectedID { proxy.scrollTo(id) } }
                }
                Button { workspace.requestMenuCommand(.open) } label: {
                    Image(systemName: "plus").frame(width: UI.Tabs.buttonSize, height: UI.Tabs.buttonSize).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .disabled(!workspace.canPerform(.open))
                .help("Mở tệp nén trong tab mới (⌘O)")
                .accessibilityLabel("Mở tab mới")
                if overflows {
                    Menu {
                        ForEach(workspace.tabs) { tab in
                            Button {
                                workspace.selectedID = tab.id
                            } label: {
                                Label(tab.title, systemImage: tab.id == workspace.selectedID ? "checkmark" : "doc.zipper")
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.down")
                            Text("\(workspace.tabs.count)").monospacedDigit()
                        }
                        .font(UI.Typeface.smallControl)
                        .frame(width: UI.Tabs.overflowWidth, height: UI.Tabs.capsuleHeight)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .disabled(workspace.dialogTabID != nil)
                    .help("Danh sách đầy đủ \(workspace.tabs.count) tab")
                    .accessibilityLabel("Tất cả \(workspace.tabs.count) tab")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, UI.Space.m)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: UI.Tabs.rowHeight)
        .animation(.smooth(duration: 0.25), value: workspace.selectedID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Các tệp nén đang mở")
    }
}

private struct CompactTabItem: View {
    var tab: ArchiveTab
    @Bindable var workspace: Workspace
    var lens: Namespace.ID
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovering = false
    private var selected: Bool { tab.id == workspace.selectedID }

    var body: some View {
        HStack(spacing: 6) {
            Button { workspace.selectedID = tab.id } label: {
                HStack(spacing: 6) {
                    if tab.model.isBusy {
                        ProgressView().controlSize(.mini).frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "doc.zipper").foregroundStyle(selected ? Color.accentColor : .secondary)
                    }
                    Text(tab.title)
                        .font(UI.Typeface.tabTitle(selected: selected))
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(workspace.dialogTabID != nil)
            .accessibilityLabel(tab.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
            Button { workspace.close(id: tab.id) } label: {
                Image(systemName: "xmark").font(.caption.weight(.medium))
                    .frame(width: 18, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(workspace.dialogTabID != nil || tab.model.isBusy)
            .opacity(selected || hovering ? 1 : 0)
            .accessibilityLabel("Đóng tab \(tab.title)")
            .help("Đóng tab")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if selected {
                // "Ống kính" sáng trên nền kính; trượt sang tab mới khi đổi tab.
                Capsule()
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.9))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 1.5, y: 1)
                    .matchedGeometryEffect(id: "selected-tab", in: lens)
            }
        }
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .help(tab.title)
        .accessibilityElement(children: .contain)

    }
}

// MARK: - Khung cửa sổ (dựng một lần cho cả cửa sổ)

/// Thanh công cụ, ô tìm kiếm, cây thư mục và vùng xem trước thuộc về CỬA SỔ, không thuộc từng tab.
/// Trước đây chúng nằm trong view của tab (gắn `.id(tab.id)`) nên mỗi lần đổi tab bị dựng lại:
/// nút trên thanh công cụ nhảy chỗ, cây thư mục và vùng xem trước về độ rộng mặc định.
/// Giờ đổi tab chỉ thay nội dung ở giữa và dữ liệu các vùng; khung giữ nguyên vị trí và kích thước.
private struct BrowserShell: View {
    @Bindable var workspace: Workspace
    @FocusState private var searchFocused: Bool

    /// Độ rộng "ideal" luôn là độ rộng người dùng kéo gần nhất. Mỗi lần khung dựng lại (đổi tab, chọn tệp…)
    /// hệ thống áp lại giá trị này; nếu giữ số cũ, cột sẽ bật về kích thước cũ.
    /// Hai giá trị không được theo dõi nên ghi khi kéo không làm khung dựng lại giữa chừng.
    private var sidebarIdeal: CGFloat { min(Self.sidebarMax, max(Self.sidebarMin, workspace.sidebarWidth)) }
    private var inspectorIdeal: CGFloat { min(Self.inspectorMax, max(Self.inspectorMin, workspace.previewWidth ?? 300)) }
    static let sidebarMin: CGFloat = 180, sidebarMax: CGFloat = 340
    static let inspectorMin: CGFloat = 240, inspectorMax: CGFloat = 760

    private var tab: ArchiveTab? { workspace.selectedTab }
    /// Khung (cây thư mục, vùng xem trước) hiện cùng lúc với hàng tab và giữ nguyên khi đổi tab,
    /// kể cả sang tab đang tải; chỉ ẩn ở màn hình bắt đầu khi chưa có tệp nào.
    private var hasArchiveChrome: Bool { workspace.isTabBarVisible }

    var body: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            Group {
                if let tab, tab.model.isArchiveOpen {
                    ArchiveSidebar(tab: tab).id(tab.id)
                } else {
                    Color.clear
                }
            }
            // Đo độ rộng TRƯỚC khi khai báo độ rộng cột: đặt `.onGeometryChange` bên ngoài
            // `…ColumnWidth` làm hệ thống ghim cột đúng bằng `ideal`, không kéo được nữa.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                if width >= Self.sidebarMin { workspace.sidebarWidth = width }
            }
            .navigationSplitViewColumnWidth(min: Self.sidebarMin, ideal: sidebarIdeal, max: Self.sidebarMax)
        } detail: {
            Group {
                if let tab {
                    ArchiveBrowserView(tab: tab, workspace: workspace)
                        .id(tab.id)
                }
            }
            // Hàng tab riêng là "thanh an toàn" của vùng nội dung: nội dung bắt đầu ngay dưới nó và chỉ
            // mờ khi thật sự cuộn xuống dưới nó. Nằm ngoài `.id(tab.id)` nên không dựng lại khi đổi tab.
            .safeAreaBar(edge: .top, spacing: 0) {
                if workspace.isTabBarVisible {
                    TabStrip(workspace: workspace)
                }
            }
        }
        .inspector(isPresented: inspectorVisibility) {
            Group {
                if let tab, tab.model.isArchiveOpen {
                    ArchiveInspector(model: tab.model, section: Binding(get: { tab.inspectorSection },
                                                                         set: { tab.inspectorSection = $0 }))
                } else {
                    Color.clear
                }
            }
            // Kéo mép trái của vùng xem trước để đổi độ rộng; độ rộng được nhớ cho lần mở sau.
            // Như cây thư mục: đo trước, khai báo độ rộng cột sau cùng, nếu không cột bị ghim cứng.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                if width >= Self.inspectorMin { workspace.previewWidth = width }
            }
            .inspectorColumnWidth(min: Self.inspectorMin, ideal: inspectorIdeal, max: Self.inspectorMax)
        }
        .toolbar { navigationItems; actionItems }
        // Ở màn hình bắt đầu, cùng ô tìm này lọc các thẻ "Tiếp tục duyệt".
        .searchable(text: searchText, placement: .toolbar,
                    prompt: hasArchiveChrome ? Text("Tìm trong tệp nén") : Text("Tìm tệp nén đã mở"))
        .searchFocused($searchFocused)
        .onChange(of: workspace.searchFocusRequest) { _, _ in searchFocused = true }
    }

    /// Cây thư mục theo lựa chọn của người dùng ở mọi kiểu xem; màn hình bắt đầu dùng toàn bộ bề rộng.
    /// Không phụ thuộc tab đang chọn đã tải xong hay chưa, để đổi tab không làm khung co giãn.
    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { hasArchiveChrome && workspace.showSidebar ? .all : .detailOnly },
            set: { visibility in if hasArchiveChrome { workspace.showSidebar = visibility != .detailOnly } }
        )
    }

    private var inspectorVisibility: Binding<Bool> {
        Binding(get: { hasArchiveChrome && workspace.showPreview },
                set: { visible in if hasArchiveChrome { workspace.showPreview = visible } })
    }

    private var searchText: Binding<String> {
        Binding(get: { workspace.selectedTab?.model.searchText ?? "" },
                set: { workspace.selectedTab?.model.searchText = $0 })
    }

    /// Trái vùng nội dung: chỉ Lùi/Tiến.
    @ToolbarContentBuilder
    private var navigationItems: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { tab?.goBack() } label: { Label("Quay lại", systemImage: "chevron.left") }
                .disabled(tab?.canGoBack != true || !workspace.canBrowse)
                .help("Thư mục trước")
            Button { tab?.goForward() } label: { Label("Tiến tới", systemImage: "chevron.right") }
                .disabled(tab?.canGoForward != true || !workspace.canBrowse)
                .help("Thư mục tiếp theo")
        }
    }

    /// Phải: kiểu xem → Giải nén… → nút Xem trước, rồi ô tìm kiếm (hệ thống đặt cuối).
    /// Luôn có đủ nút ở cùng chỗ; tab chưa có tệp thì nút chỉ mờ đi, không biến mất.
    /// Dùng `.automatic`: trên macOS `.primaryAction` bị dồn về mép trái thanh công cụ.
    @ToolbarContentBuilder
    private var actionItems: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Picker("Chế độ xem", selection: $workspace.viewMode) {
                ForEach([ViewMode.list, .columns, .gallery]) { mode in
                    Label(L10n.text(mode.rawValue), systemImage: mode.systemIcon).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .help("Chế độ xem")
            .disabled(!workspace.canBrowse)
        }
        ToolbarSpacer(.fixed, placement: .automatic)
        ToolbarItem(placement: .automatic) {
            let noSelection = tab?.model.selection.isEmpty ?? true
            Button {
                // Cùng đường với menu Tệp nén: lệnh đi tới đúng tab đang chọn.
                workspace.requestMenuCommand(noSelection ? .extractAll : .extractSelection)
            } label: {
                Label(L10n.text("action.extract") + "…", systemImage: "square.and.arrow.down")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.glassProminent)
            .help(noSelection ? "Giải nén toàn bộ…" : "Giải nén các mục đã chọn…")
            .disabled(!workspace.canUseArchiveCommands)
        }
        // Nút nổi bật tự vẽ viên kính xanh riêng, không chung nền kính với nút bên cạnh. Nếu dùng nền chung,
        // hệ thống có lúc bỏ qua khoảng cách (ToolbarSpacer) và gộp nút Xem trước vào cùng nhóm: cả nhóm bị
        // tô xanh khi mở tệp, kẹt luôn nếu mở lúc khởi động, hoặc nhấp nháy khi hệ thống tách nhóm lại.
        .sharedBackgroundVisibility(.hidden)
        // Nút thu gọn vùng xem trước: phía phải, cạnh vùng nó điều khiển (đối xứng với nút cây thư mục bên trái).
        ToolbarItem(placement: .automatic) {
            // Nút thường, cùng kiểu với nút thu gọn cây thư mục bên trái: bấm để ẩn/hiện, không tô xanh
            // như đang bấm (chỉ Giải nén… là nút nổi bật).
            Button { workspace.showPreview.toggle() } label: {
                Label("Xem trước", systemImage: "sidebar.right")
            }
            .help("Xem trước (⌥⌘P)")
            .accessibilityValue(Text(workspace.showPreview ? "Đang hiện" : "Đang ẩn"))
            .disabled(!workspace.canBrowse)
        }
    }
}

// MARK: - Archive browser (nội dung 1 tab)

private struct ArchiveBrowserView: View {
    @Bindable var tab: ArchiveTab
    @Bindable var workspace: Workspace

    @State private var extractionRequest: ExtractionRequest?
    @State private var retryExtraction: ExtractionOptions?
    @State private var conflictMessage = ""
    @State private var showConflicts = false
    @State private var completionMessage = ""
    /// Thư mục vừa giải nén; nil khi Finder đã được mở theo tùy chọn của lượt giải nén.
    @State private var completedDestination: URL?
    @State private var showCompletion = false
    @State private var showArchiveInfo = false
    @State private var quickLookEntry: ArchiveEntry?
    @State private var showHash = false
    @State private var showExport = false
    @State private var exportLatestResult = false
    @State private var isPanelOpen = false
    /// Đang kéo tệp vào cửa sổ: vùng "Thả tệp nén vào đây" của màn hình bắt đầu sáng lên.
    @State private var isDropTargeted = false
    @State private var zipSources: ZipSourceSelection?
    @State private var showVerification = false
    @State private var verificationMessage = ""

    private var model: ArchiveModel { tab.model }

    private var resumeKey: String {
        guard let url = model.archiveURL else { return "" }
        let file = model.selection.count == 1 ? (model.selection.first ?? "") : ""
        return url.path + "|" + model.currentPath + "|" + file
    }

    var body: some View {
        mainColumn
        .navigationTitle(workspace.windowTitle)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .onReceive(NotificationCenter.default.publisher(for:.zipSettingsSaved)) { _ in
            model.applyPreferences();workspace.showPreview=BrowserPreferences.current.bool("preview")
        }
        .onAppear { syncSettings(); scheduleMenuCommand() }
        .onChange(of: workspace.menuRequest?.id) { _, _ in scheduleMenuCommand() }
        .onChange(of: isPresentingDialog, initial: true) { _, presented in
            if presented { workspace.dialogTabID = tab.id }
            else if workspace.dialogTabID == tab.id { workspace.dialogTabID = nil }
        }
        .onDisappear {
            if workspace.dialogTabID == tab.id { workspace.dialogTabID = nil }
        }
        // Gộp các lần ghi liên tiếp (ví dụ lưu bố cục, tệp gần đây) thành một lần đồng bộ.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)) { _ in
            syncSettings()
            workspace.refreshRecentArchives()
        }
        .onChange(of: model.searchText) { _, query in
            model.runContentSearch(query: query)
        }
        // Tìm theo tên ở nền: điều kiện đổi thì task cũ bị hủy, chỉ lượt cuối ghi kết quả.
        .task(id: searchTaskID) { await model.refreshSearchResults(searchTaskID) }
        .onChange(of: model.searchScope) { _, _ in
            model.runContentSearch(query: model.searchText)
        }
        .onChange(of: model.searchInContent) { _, _ in
            model.runContentSearch(query: model.searchText)
        }
        // Nhớ thư mục + tệp đang chọn (gộp thao tác liên tiếp) để lần sau mở lại đúng chỗ.
        .task(id: resumeKey) {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            tab.saveResumePosition()
        }
        .sheet(isPresented: passwordSheetBinding) {
            PasswordSheet(model: model)
        }
        .sheet(isPresented: $showArchiveInfo) {
            VStack(spacing: 0) {
                ArchiveInformation(model: model, entry: nil)
                Button("Đóng") { showArchiveInfo = false }.padding()
                    .keyboardShortcut(.cancelAction)
            }.frame(width: UI.Sheet.formWidth, height: 440)
        }
        .sheet(item: $quickLookEntry) { entry in
            VStack(spacing: 0) {
                PreviewPane(model: model, entry: entry)
                Button("Đóng") { quickLookEntry = nil }.padding(UI.Space.s)
                    .keyboardShortcut(.cancelAction)
            }.frame(width: UI.Sheet.quickLook.width, height: UI.Sheet.quickLook.height)
        }
        .sheet(item: $extractionRequest) { request in
            if let archive = model.archiveURL {
                ExtractionOptionsSheet(archiveURL: archive, model: model,
                                       selectedPaths: request.selectedPaths, onExtract: runExtraction)
            }
        }
        .alert("Có mục trùng tên", isPresented: $showConflicts) {
            Button("Hủy", role: .cancel) { retryExtraction = nil }
            Button("Giữ cả hai") { retryWithPolicy(.keepBoth) }
            Button("Bỏ qua") { retryWithPolicy(.skip) }
            Button("Thay thế tệp", role: .destructive) { retryWithPolicy(.replace) }
        } message: { Text(conflictMessage) }
        .alert("Kết quả giải nén", isPresented: $showCompletion) {
            if let folder = completedDestination {
                Button("Hiện trong Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            }
            Button("OK", role: .cancel) {}
        } message: { Text(completionMessage) }
        .sheet(isPresented: $showHash) { CaseworkHashSheet(model: model) }
        .sheet(isPresented: $showExport) {
            CaseworkExportSheet(model: model, protectedSources: protectedArchives,
                                latestResult: exportLatestResult)
        }
        .sheet(item: $zipSources) { sources in
            CreateZipSheet(model: model, sources: sources.urls, protectedSources: protectedArchives,
                           onCreated: { workspace.open(urls: [$0]) })
        }
        .alert("Kiểm tra toàn vẹn", isPresented: $showVerification) {
            Button("OK", role: .cancel) {}
        } message: { Text(verificationMessage) }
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

    private var searchTaskID: ArchiveModel.SearchRequest? {
        model.isArchiveOpen && model.isSearching ? model.searchRequest(order: tab.sortOrder) : nil
    }

    /// Lượt tìm đầu tiên chưa có kết quả: hiện chỉ báo thay vì báo "không tìm thấy".
    private var awaitingFirstResults: Bool {
        model.isSearching && (model.isFilteringNames || model.searchResults == nil)
    }

    /// Đồng bộ tùy chọn từ Cài đặt vào model của tab.
    private func syncSettings() {
        model.syncDisplayPreferences()
    }

    private var isPresentingDialog: Bool {
        isPanelOpen || extractionRequest != nil || showConflicts || showCompletion ||
        showArchiveInfo || quickLookEntry != nil || showHash || showExport || zipSources != nil ||
        showVerification || model.needsPassword || model.errorMessage != nil
    }

    private func scheduleMenuCommand() {
        // Không chạy NSOpenPanel.runModal trong lượt cập nhật cây SwiftUI.
        // Request vẫn được kiểm tra lại theo tab khi lượt sự kiện kế tiếp đến.
        DispatchQueue.main.async { consumeMenuCommand() }
    }

    private func consumeMenuCommand() {
        guard let command = workspace.takeMenuCommand(for: tab.id) else { return }
        switch command {
        case .open: openArchivePanel()
        case .createZIP: createZipPanel()
        case .extractAll: extractAll()
        case .extractSelection: extractSelected()
        case .verify: verifyArchive()
        case .hash: showHash = true
        case .exportCatalog: exportLatestResult = false; showExport = true
        case .exportResult: exportLatestResult = true; showExport = true
        case .archiveInfo: showArchiveInfo = true
        case .openSelected, .openWith, .quickLook:
            guard let id=model.selection.sorted().first,let entry=model.entry(for:id) else { return }
            if command == .quickLook { quickLookEntry=entry }
            else if entry.isDirectory { tab.showFolder(entry.path) }
            else if command == .openWith { openWith(entry) }
            else { model.openEntry(entry) }
        }
    }

    private func openWith(_ entry:ArchiveEntry) {
        let panel=NSOpenPanel();panel.allowedContentTypes=[.application];panel.directoryURL=URL(fileURLWithPath:"/Applications");panel.prompt=L10n.text("Mở bằng…")
        guard panel.runModal() == .OK,let app=panel.url else { return }
        model.preparingFileCount += 1
        Task {
            defer { model.preparingFileCount -= 1 }
            do { let url=try await model.extractedURLAsync(for:entry);TemporaryDocumentLease.protect(url,application:app)
                guard BrowserActionPolicy.approveOpening(url) else { return }
                NSWorkspace.shared.open([url],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration()) { _,error in
                    if let error { DispatchQueue.main.async { model.errorMessage=error.localizedDescription } }
                }
            } catch { model.errorMessage=error.localizedDescription }
        }
    }

    private var passwordSheetBinding: Binding<Bool> {
        Binding(
            get: { model.needsPassword },
            set: { if !$0 { model.cancelPassword() } }
        )
    }

    /// Thao tác chung cho Danh sách, Cột và Lưới (menu chuột phải, bấm đúp, Return, Space).
    private var entryActions: EntryActions {
        EntryActions(
            open: { entry in if entry.isDirectory { tab.showFolder(entry.path) } else { model.openEntry(entry) } },
            openWith: { openWith($0) },
            quickLook: { quickLookEntry = $0 },
            extract: extractSingle,
            extractPaths: { extractionRequest = ExtractionRequest(selectedPaths: $0) },
            info: showEntryInfo,
            share: shareEntries)
    }

    /// Nội dung chế độ Danh sách/Lưới (và kết quả tìm kiếm); cột hệ thống lo phần hai bên.
    private var detailContent: some View {
        HStack(spacing: 0) {
            Group {
                if model.presentedEntries(sortedBy: tab.sortOrder).isEmpty {
                    if awaitingFirstResults {
                        ProgressView().controlSize(.small)
                    } else if model.isSearching {
                        SearchEmptyView(query: model.searchText, archiveName: model.archiveName,
                                        totalFiles: model.fileCount, onClear: { model.searchText = "" })
                    } else { FolderEmptyView() }
                } else if workspace.viewMode == .gallery && !model.isSearching {
                    GalleryView(tab: tab, actions: entryActions)
                } else {
                    ResultsTableView(tab: tab, actions: entryActions)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            if model.isArchiveOpen && model.isSearching {
                searchFilterRow
                Divider()
            }
            if !model.isArchiveOpen {
                welcomeView
            } else if workspace.viewMode == .columns && !model.isSearching {
                // Xem trước do inspector hệ thống đảm nhận ở mọi kiểu xem.
                ColumnBrowserView(tab: tab, actions: entryActions)
            } else {
                detailContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Đổi kiểu xem: mờ dần thay vì nhảy khung.
        .animation(.easeInOut(duration: 0.18), value: workspace.viewMode)
        // Thanh kính nổi: nội dung cuộn xuống dưới nó (safe area), không chiếm một hàng riêng.
        // Thanh kính ở đáy là "thanh an toàn": hệ thống tự làm mờ đúng phần nội dung cuộn dưới nó.
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if model.isArchiveOpen {
                bottomBar
                    .padding(.horizontal, UI.Space.m)
                    .padding(.bottom, UI.Space.s)
            }
        }
    }

    private func showEntryInfo(_ entry: ArchiveEntry) {
        model.selection = [entry.id]
        tab.inspectorSection = .info
        workspace.showPreview = true
    }

    // MARK: - Đường dẫn + bộ lọc tìm kiếm

    /// Đường dẫn kiểu Finder: gốc là tên tệp nén; đường dài thì gộp các cấp giữa vào menu "…".
    private var pathBar: some View {
        let crumbs = model.breadcrumbs
        let collapsed = crumbs.count > 3 ? Array(crumbs.dropLast(2)) : []
        let shown = crumbs.count > 3 ? Array(crumbs.suffix(2)) : crumbs
        return HStack(spacing: 1) {
            // Tên tệp nén đã là tiêu đề tab; gốc dùng nhãn chung giống cây thư mục.
            crumbButton(L10n.text("Tất cả nội dung"), path: "", icon: "archivebox", isCurrent: crumbs.isEmpty)
                .accessibilityLabel(Text("Về thư mục gốc"))
            if !collapsed.isEmpty {
                pathSeparator
                Menu {
                    ForEach(collapsed, id: \.path) { crumb in
                        Button(crumb.name) { tab.showFolder(crumb.path) }
                    }
                } label: {
                    Text(verbatim: "…").foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            ForEach(shown, id: \.path) { crumb in
                pathSeparator
                crumbButton(crumb.name, path: crumb.path, icon: nil, isCurrent: crumb.path == crumbs.last?.path)
            }
        }
    }

    private var pathSeparator: some View {
        Image(systemName: "chevron.compact.right")
            .font(UI.Typeface.crumbSeparator)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 1)
    }

    private func crumbButton(_ name: String, path: String, icon: String?, isCurrent: Bool) -> some View {
        Button { tab.showFolder(path) } label: {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).foregroundStyle(.secondary) }
                Text(verbatim: name)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(UI.Typeface.crumb(current: isCurrent))
            .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: path.isEmpty ? model.archiveName : path))
    }

    /// Hàng lọc khi tìm kiếm: phạm vi đầu hàng, một nút Bộ lọc (Loại/Dung lượng/Ngày sửa),
    /// bộ lọc đang bật hiện thành thẻ bỏ được, cảnh báo kết quả chưa đủ nằm ở dòng phụ.
    private var searchFilterRow: some View {
        VStack(alignment: .leading, spacing: UI.Space.xs) {
            HStack(spacing: UI.Space.s) {
                Picker("Phạm vi", selection: $tab.model.searchScope) {
                    ForEach(ArchiveSearchScope.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                filterMenu
                ForEach(activeFilters, id: \.title) { filter in
                    Button(action: filter.clear) {
                        HStack(spacing: UI.Space.xs) {
                            Text(verbatim: filter.title)
                            Image(systemName: "xmark").font(.caption2.weight(.semibold))
                        }
                        .padding(.horizontal, UI.Space.s)
                        .padding(.vertical, UI.Space.xxs)
                        .background(.quaternary, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.text("Bỏ bộ lọc"))
                }
                // Đổi lựa chọn này đã chạy lại tìm nội dung qua `.onChange` của view (một lần).
                Toggle("Trong nội dung", isOn: $tab.model.searchInContent)
                    .toggleStyle(.checkbox)
                    .help("Tìm cả bên trong nội dung file văn bản (chậm hơn)")
                Spacer(minLength: 0)
            }
            if model.contentTruncated {
                Text("Nhiều file quá — kết quả có thể chưa đủ, hãy thu hẹp từ khóa")
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout)
        .padding(.horizontal, UI.Space.m)
        .padding(.vertical, UI.Space.s)
    }

    /// Bộ lọc khác "tất cả", kèm thao tác bỏ từng cái.
    private var activeFilters: [(title: String, clear: () -> Void)] {
        var result: [(String, () -> Void)] = []
        if model.searchKind != .all { result.append((L10n.text(model.searchKind.rawValue), { model.searchKind = .all })) }
        if model.searchSize != .all { result.append((L10n.text(model.searchSize.rawValue), { model.searchSize = .all })) }
        if model.searchDate != .all { result.append((L10n.text(model.searchDate.rawValue), { model.searchDate = .all })) }
        return result
    }

    private var filterMenu: some View {
        Menu {
            Picker("Loại", selection: $tab.model.searchKind) {
                ForEach(SearchKindFilter.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Dung lượng", selection: $tab.model.searchSize) {
                ForEach(SearchSizeFilter.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Ngày sửa", selection: $tab.model.searchDate) {
                ForEach(SearchDateFilter.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
            }
            .pickerStyle(.inline)
            if !activeFilters.isEmpty {
                Divider()
                Button(L10n.text("Xóa bộ lọc")) {
                    model.searchKind = .all; model.searchSize = .all; model.searchDate = .all
                }
            }
        } label: {
            Label(activeFilters.isEmpty ? L10n.text("Bộ lọc") : L10n.format("Bộ lọc (%lld)", activeFilters.count),
                  systemImage: "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    // MARK: - Welcome / status / loading

    private var welcomeView: some View {
        StartScreen(workspace: workspace, isDropTargeted: isDropTargeted,
                    onOpen: openArchivePanel, onCreateZip: createZipPanel)
    }

    /// Đường dẫn bên trái (ưu tiên giữ chỗ); một vùng trạng thái bên phải theo thứ tự ưu tiên
    /// tiến trình → lựa chọn → số mục; huy hiệu định dạng mang thông tin chỉ đọc trong chú thích.
    private var bottomBar: some View {
        HStack(spacing: UI.Space.s) {
            pathBar
                .layoutPriority(1)
            Spacer(minLength: UI.Space.s)
            statusZone
                .fixedSize()
            if let format = model.format {
                Text(format.displayName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, UI.Space.s)
                    .padding(.vertical, UI.Space.xxs)
                    .background(.quaternary, in: Capsule())
                    .fixedSize()
                    .help(archiveSummary)
                    .accessibilityLabel(Text(verbatim: format.displayName + ", " + archiveSummary))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, UI.Space.s)
        .padding(.trailing, UI.Space.m)
        .frame(height: UI.Bar.height)
        .glassEffect(.regular, in: .capsule)
    }

    private var archiveSummary: String {
        L10n.format("Chỉ đọc • %lld thư mục • %lld tệp", model.folderCount, model.fileCount) + "\n"
            + L10n.format("Tổng: %@", ByteCountFormatter.string(fromByteCount: Int64(clamping: model.totalUncompressed), countStyle: .file))
    }

    @ViewBuilder
    private var statusZone: some View {
        HStack(spacing: UI.Space.s) {
            if model.isOperationRunning, let done = model.progressDone {
                // Tiến trình không chặn: vẫn duyệt và xem trước trong lúc giải nén/kiểm tra.
                // Chưa biết tổng số mục (RAR/7Z kiểm tra bằng công cụ ngoài): thanh chạy liên tục, không hiện "0/1".
                ProgressView(value: model.progressTotal > 0 ? Double(done) : nil, total: Double(max(1, model.progressTotal)))
                    .progressViewStyle(.linear)
                    .frame(width: 110)
                Text(model.cancelRequested ? L10n.text("Đang hủy…")
                     : model.progressTotal == 0 ? L10n.text("Đang xử lý…")
                     : L10n.format("Đang xử lý %lld/%lld mục…", done, model.progressTotal))
                    .monospacedDigit()
                Button("Hủy") { model.cancelRequested = true }
                    .buttonStyle(.link)
                    .disabled(model.cancelRequested)
            } else {
                if model.isContentSearching || model.isFilteringNames || model.preparingFileCount > 0 {
                    ProgressView().controlSize(.mini)
                        .help(model.preparingFileCount > 0 ? L10n.text("Đang chuẩn bị tệp…") : "")
                        .accessibilityLabel(Text(model.preparingFileCount > 0 ? L10n.text("Đang chuẩn bị tệp…") : ""))
                }
                if !model.selection.isEmpty {
                    // Gồm cả nội dung bên trong thư mục được chọn, khớp với bảng thông tin và lượt giải nén.
                    let bytes = model.selectionStats(model.selection).bytes
                    Text("Đã chọn \(model.selection.count): \(ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file))")
                        .monospacedDigit()
                } else {
                    let shownCount = model.presentedEntries(sortedBy: tab.sortOrder).count
                    Text(model.isSearching ? L10n.format("%lld kết quả", shownCount)
                         : L10n.format("%lld mục", shownCount))
                        .monospacedDigit()
                }
            }
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            // Chặn thao tác nhưng chỉ làm tối nhẹ; thẻ kính nổi ở giữa.
            Color.black.opacity(0.04)
                .contentShape(Rectangle())
            VStack(spacing: UI.Space.m) {
                if model.isOpeningArchive {
                    ProgressView()
                    Text(L10n.format("Đang mở %@…", tab.title))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                    Button("Hủy") { workspace.cancelOpening(tab) }
                        .keyboardShortcut(.cancelAction)
                } else if let done = model.progressDone {
                    ProgressView(value: Double(done), total: Double(max(1, model.progressTotal))) {
                        Text(model.cancelRequested ? "Đang hủy…" : "Đang xử lý \(done)/\(model.progressTotal) mục…")
                    }
                    .frame(width: 260)
                    Button("Hủy") { model.cancelRequested = true }
                        .buttonStyle(.borderless)
                        .disabled(model.cancelRequested)
                } else {
                    ProgressView("Đang xử lý…")
                }
            }
            .padding(.horizontal, UI.Space.xxl)
            .padding(.vertical, UI.Space.l)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
        }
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
                zipSources = ZipSourceSelection(urls: sources)
            }
            if !archives.isEmpty { workspace.open(urls: archives) }
        }
        return true
    }

    private func openArchivePanel() {
        beginPanel()
        defer { endPanel() }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = archiveContentTypes
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            workspace.open(urls: panel.urls)
        }
    }

    private func beginPanel() {
        isPanelOpen = true
        workspace.dialogTabID = tab.id
    }

    private func endPanel() {
        isPanelOpen = false
        if !isPresentingDialog, workspace.dialogTabID == tab.id { workspace.dialogTabID = nil }
    }

    private var protectedArchives: [URL] { workspace.tabs.compactMap { $0.model.archiveURL } }

    private func createZipPanel() {
        beginPanel()
        defer { endPanel() }
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = true
        open.allowsMultipleSelection = true
        open.prompt = String(localized: "Chọn để nén", bundle:L10n.bundle, locale:L10n.locale)
        open.message = String(localized: "Chọn tệp hoặc thư mục làm việc để tạo ZIP mới", bundle:L10n.bundle, locale:L10n.locale)
        if open.runModal() == .OK, !open.urls.isEmpty { zipSources = ZipSourceSelection(urls: open.urls) }
    }

    private func verifyArchive() {
        guard let archive = model.archiveURL, !model.isBusy else { return }
        let password = model.password
        let cancellation = WorkCancellation()
        model.workCancellation = cancellation
        model.isOperationRunning = true
        model.cancelRequested = false
        model.progressDone = 0
        model.progressTotal = 0
        Task {
            // Chỉ giữ giá trị mới nhất để archive nhiều tệp không dồn việc lên giao diện.
            let (ticks, tick) = AsyncStream.makeStream(of: (done: Int, total: Int).self, bufferingPolicy: .bufferingNewest(1))
            let pump = Task {
                for await value in ticks where model.workCancellation === cancellation && value.done > (model.progressDone ?? .max) {
                    model.progressDone = value.done
                    model.progressTotal = value.total
                }
            }
            defer { tick.finish(); pump.cancel() }
            defer { model.isOperationRunning = false; model.progressDone = nil; model.cancelRequested = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ArchiveVerification.test(url: archive, password: password, cancellation: cancellation) { done, total in
                        tick.yield((done, total))
                    }
                }.value
                verificationMessage = String(localized: "PASS — \(result.checkedFiles) tệp.\n\n\(result.method)\n\nTệp nguồn được giữ nguyên. SHA-256 là thao tác đối chiếu riêng.", bundle:L10n.bundle, locale:L10n.locale)
                showVerification = true
            } catch is CancellationError { model.errorMessage = String(localized: "Đã hủy kiểm tra. Tệp nguồn được giữ nguyên.", bundle:L10n.bundle, locale:L10n.locale) }
            catch { reportError(error) }
        }
    }

    /// Chia sẻ file qua Share sheet chuẩn macOS (AirDrop, Mail, Lưu…).
    private func shareEntries(_ entries: [ArchiveEntry]) {
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty else {
            model.errorMessage = String(localized: "Hãy chọn ít nhất một file để chia sẻ.", bundle:L10n.bundle, locale:L10n.locale)
            return
        }
        model.preparingFileCount += 1
        Task {
            defer { model.preparingFileCount -= 1 }
            do {
                // Giải nén nền, song song có giới hạn; cửa sổ vẫn dùng được trong lúc chờ.
                let urls = try await withThrowingTaskGroup(of: (Int, URL).self) { group in
                    for (index, entry) in files.enumerated() {
                        group.addTask { @MainActor in (index, try await model.extractedURLAsync(for: entry)) }
                    }
                    var results: [(Int, URL)] = []
                    for try await item in group { results.append(item) }
                    return results.sorted { $0.0 < $1.0 }.map(\.1)
                }
                SharePresenter.share(urls: urls)
            } catch {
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
        guard let archive = model.archiveURL, let reader = model.readerSnapshot(), !model.isBusy else { return }
        let entries = model.allEntries
        let cancellation = WorkCancellation()
        model.workCancellation = cancellation
        model.isOperationRunning = true
        model.cancelRequested = false
        model.progressDone = 0
        model.progressTotal = model.selectionStats(options.selectedPaths).total
        Task {
            defer {
                model.isOperationRunning = false
                model.progressDone = nil
                model.cancelRequested = false
            }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await ExtractionService.run(reader: reader, archiveURL: archive,
                                                    allEntries: entries, options: options, cancellation: cancellation,
                                                    cancelled: { await MainActor.run { model.cancelRequested } },
                                                    progress: { done, total in
                                                        await MainActor.run {
                                                            model.progressDone = done
                                                            model.progressTotal = total
                                                        }
                                                    })
                }.value
                var report = result.report
                report.sourceSHA256 = model.sourceSHA256
                model.lastOperationReport = report
                completionMessage = String(localized: "\(L10n.text(report.outcome)): \(result.completed) mục đã giải nén; \(result.skipped) mục bỏ qua.\n\nĐích: \(result.destination.path)\n\nTệp nguồn được giữ nguyên. Có thể xuất kết quả từ menu Tệp nén → Xuất kết quả giải nén.", bundle:L10n.bundle, locale:L10n.locale)
                CompletionNotifier.post(completed:result.completed,skipped:result.skipped,wasActive:NSApp.isActive)
                completedDestination = options.reveal ? nil : result.destination
                if options.reveal { NSWorkspace.shared.open(result.destination) }
                showCompletion = true
            } catch let conflict as ExtractionConflict {
                retryExtraction = options
                conflictMessage = conflict.errorDescription ?? L10n.text("Có mục trùng tên")
                conflictMessage += "\n\n" + conflict.paths.prefix(5).joined(separator: "\n")
                showConflicts = true
            } catch let failure as ExtractionFailure {
                var report = failure.report
                report.sourceSHA256 = model.sourceSHA256
                model.lastOperationReport = report
                if failure.isCancellation {
                    model.errorMessage = String(localized: "Đã hủy giải nén. Các mục hoàn tất được giữ tại đích; tệp nguồn được giữ nguyên. Có thể xuất kết quả từ menu Tệp nén → Xuất kết quả giải nén.", bundle:L10n.bundle, locale:L10n.locale)
                } else { reportError(failure.underlying) }
            } catch { reportError(error) }
        }
    }

    /// Báo lỗi thống nhất: lỗi auth thì bật sheet mật khẩu + message thân thiện.
    private func reportError(_ error: Error) {
        if let e = error as? ArchiveReaderError, case .authRequired = e {
            model.flagAuth()
            model.errorMessage = String(localized: "Archive này cần mật khẩu để mở.", bundle:L10n.bundle, locale:L10n.locale)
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

// MARK: - Empty states

/// Không có kết quả tìm kiếm: trạng thái trống chuẩn của hệ thống, kèm phạm vi đã tìm và nút xóa.
// MARK: - Màn hình bắt đầu

/// Thông tin hiển thị của một tệp gần đây: vị trí kiểu Finder, dung lượng, lần mở gần nhất, nhãn định dạng.
struct RecentArchiveInfo: Identifiable {
    let url: URL
    var id: String { url.path }
    let name: String
    let location: String
    let size: String
    let opened: String
    let kind: String
    /// Lần dùng gần nhất dạng tương đối ("2 giờ trước").
    let relative: String
    /// Chỗ đã dừng lần trước: "Hồ sơ › 2026 › Biên bản.pdf"; nil = thư mục gốc, chưa chọn tệp.
    let position: String?
    let thumbnailFile: URL?
    let thumbnailKey: String

    init(url: URL, now: Date = Date(), defaults: UserDefaults = .standard) {
        self.url = url
        name = url.lastPathComponent
        location = Self.location(of: url.deletingLastPathComponent())
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        size = bytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
        let openDate = Workspace.recentOpenDate(url, defaults: defaults)
        opened = openDate.map { Self.openedText($0, now: now) } ?? ""
        kind = Self.kind(of: url)
        let resume = ArchiveResumeStore.state(for: url, defaults: defaults)
        let used = [openDate, resume?.savedAt].compactMap { $0 }.max()
        relative = used.map { Self.relativeText($0, now: now) } ?? ""
        position = resume.flatMap { Self.position(folder: $0.folder, file: $0.file) }
        thumbnailFile = resume?.hasThumbnail == true ? ArchiveResumeStore.thumbnailURL(for: url) : nil
        thumbnailKey = url.path + "|" + (resume?.thumbnailEntry ?? "") + "|" + String(resume?.savedAt.timeIntervalSince1970 ?? 0)
    }

    /// "ZIP · 12,4 MB · 2 giờ trước".
    var summary: String { [kind, size, relative].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// Lọc theo ô tìm của thanh công cụ: tên, vị trí trong Finder và chỗ đã dừng, không phân biệt dấu.
    func matches(_ query: String) -> Bool {
        let words = Self.folded(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let text = Self.folded([name, location, position ?? ""].joined(separator: " "))
        return words.allSatisfy { text.contains($0) }
    }

    static func folded(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
    }

    /// Ba cấp cuối của thư mục + tên tệp đang chọn.
    static func position(folder: String, file: String?) -> String? {
        var parts = folder.split(separator: "/").map(String.init)
        if let file, let last = file.split(separator: "/").last { parts.append(String(last)) }
        guard !parts.isEmpty else { return nil }
        return (parts.count > 3 ? ["…"] + parts.suffix(3) : parts).joined(separator: " › ")
    }

    static func relativeText(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return L10n.text("Vừa xong") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = L10n.locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// Nhãn ngắn theo đuôi tệp; tệp chia phần (.7z.001) lấy đuôi đứng trước số thứ tự.
    static func kind(of url: URL) -> String {
        let name = url.lastPathComponent.lowercased()
        if [".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tar.xz"].contains(where: { name.hasSuffix($0) }) { return "TAR" }
        var ext = url.pathExtension.lowercased()
        if Int(ext) != nil { ext = url.deletingPathExtension().pathExtension.lowercased() }
        switch ext {
        case "rar", "r00", "cbr": return "RAR"
        case "7z": return "7Z"
        case "gz": return "GZ"
        default: return "ZIP"
        }
    }

    /// "Màn hình nền › Công việc", "iCloud Drive › Dự án": tên hiển thị của Finder, tối đa ba cấp cuối.
    static func location(of folder: URL) -> String {
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser.standardizedFileURL.path
        let iCloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        let path = folder.standardizedFileURL.path
        var parts: [String] = []
        let root: String
        if path == iCloud || path.hasPrefix(iCloud + "/") { root = iCloud; parts = ["iCloud Drive"] }
        else if path == home || path.hasPrefix(home + "/") { root = home }
        else { root = "/" }
        var current = root
        for component in path.dropFirst(root.count).split(separator: "/") {
            current = (current as NSString).appendingPathComponent(String(component))
            parts.append(manager.displayName(atPath: current))
        }
        if parts.isEmpty { parts = [manager.displayName(atPath: path)] }
        return (parts.count > 3 ? ["…"] + parts.suffix(3) : parts).joined(separator: " › ")
    }

    static func openedText(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: L10n.locale))
        if calendar.isDate(date, inSameDayAs: now) { return L10n.format("Hôm nay, %@", time) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return L10n.format("Hôm qua, %@", time)
        }
        return date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: L10n.locale))
    }
}

/// Màn hình khi chưa mở tệp nào (theo bố cục màn hình mở đầu của ViePDF, 01/12/2026):
/// đầu trang có tên ứng dụng và nút Mở/Tạo ZIP; phần chính là lưới thẻ "Tiếp tục duyệt" — mỗi tệp nén
/// gần đây một thẻ với ảnh tệp đang xem, vị trí đã dừng và lần mở gần nhất; bấm thẻ để mở lại đúng chỗ.
/// Ô tìm trên thanh công cụ lọc các thẻ. Lần đầu chưa có tệp nào thì hiện vùng thả và ba bước làm quen.
private struct StartScreen: View {
    var workspace: Workspace
    var isDropTargeted: Bool
    var onOpen: () -> Void
    var onCreateZip: () -> Void
    @State private var gridWidth: CGFloat = 900
    @State private var restoreOnLaunch = BrowserPreferences.current.bool("restore")

    /// Đọc đĩa và cài đặt một lần cho mỗi lần hiện màn hình, không lặp lại theo từng phím gõ, đổi cỡ hay kéo thả.
    @State private var loadedRecents: [RecentArchiveInfo]?

    private var query: String { workspace.selectedTab?.model.searchText ?? "" }

    private func loadRecents() -> [RecentArchiveInfo] { workspace.recentArchiveURLs.map { RecentArchiveInfo(url: $0) } }

    var body: some View {
        let recents = loadedRecents ?? loadRecents()
        let shown = recents.filter { $0.matches(query) }
        ScrollView {
            VStack(alignment: .leading, spacing: UI.Start.sectionGap) {
                header(firstRun: recents.isEmpty)
                if recents.isEmpty {
                    firstRun
                } else {
                    continueSection(shown, total: recents.count)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UI.Start.padding)
        }
        // Luôn bắt đầu ở đầu trang (không để hệ thống khôi phục vị trí cuộn cũ làm khuất đầu trang).
        .defaultScrollAnchor(.top)
        // Nền xám rất nhạt (cả dưới thanh công cụ) như màn hình mở đầu của ViePDF.
        .background(Color.primary.opacity(UI.Start.backgroundTint))
        .overlay { if isDropTargeted && !recents.isEmpty { dropHighlight } }
        .animation(.easeOut(duration: 0.15), value: isDropTargeted)
        .onReceive(NotificationCenter.default.publisher(for: .zipSettingsSaved)) { _ in
            restoreOnLaunch = BrowserPreferences.current.bool("restore")
            loadedRecents = loadRecents()
        }
        .onAppear { loadedRecents = loadRecents() }
        .onChange(of: workspace.recentArchiveURLs) { loadedRecents = loadRecents() }
        // Tệp có thể đã đổi trong Finder, thời gian "2 giờ trước" cũng cần tính lại.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loadedRecents = loadRecents()
        }
    }

    // MARK: Đầu trang

    private func header(firstRun: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: UI.Space.l) {
                brand(firstRun: firstRun)
                Spacer(minLength: UI.Space.l)
                headerButtons
            }
            VStack(alignment: .leading, spacing: UI.Space.m) {
                brand(firstRun: firstRun)
                headerButtons
            }
        }
    }

    private func brand(firstRun: Bool) -> some View {
        HStack(spacing: UI.Space.m) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: UI.Start.appIcon, height: UI.Start.appIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UI.Space.xxs) {
                (firstRun ? Text("Chào mừng đến với VieZip") : Text(verbatim: "VieZip"))
                    .font(UI.Start.title)
                    .accessibilityAddTraits(.isHeader)
                Text("Duyệt, xem trước và giải nén tệp nén ngay trên máy")
                    .font(UI.Start.subtitle)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var headerButtons: some View {
        HStack(spacing: UI.Space.s) {
            Button(action: onCreateZip) {
                Label("Tạo ZIP mới…", systemImage: "doc.zipper")
            }
            .buttonStyle(.glass)
            .help("Nén tệp và thư mục thành một tệp ZIP (⇧⌘N)")
            Button(action: onOpen) {
                Label("Mở tệp nén…", systemImage: "plus")
            }
            .buttonStyle(.glassProminent)
            .help("ZIP, RAR, 7Z, TAR, GZ — mỗi tệp một tab (⌘O)")
        }
        .controlSize(.large)
        .fixedSize()
    }

    // MARK: Tiếp tục duyệt

    private func continueSection(_ shown: [RecentArchiveInfo], total: Int) -> some View {
        VStack(alignment: .leading, spacing: UI.Start.titleGap) {
            HStack(alignment: .firstTextBaseline, spacing: UI.Space.m) {
                Text("Tiếp tục duyệt")
                    .font(UI.Start.pageTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("\(total) tệp").font(UI.Start.detail).foregroundStyle(.secondary)
                Spacer(minLength: UI.Space.s)
                Toggle("Mở lại phiên trước khi khởi động", isOn: Binding(get: { restoreOnLaunch }, set: setRestoreOnLaunch))
                    .toggleStyle(.checkbox)
                    .font(UI.Start.detail)
                    .help("Mở lại các tệp nén đang mở khi thoát VieZip lần trước")
                    .fixedSize()
                Button("Xóa danh sách") {
                    Workspace.clearRecents()
                    workspace.refreshRecentArchives()
                }
                .buttonStyle(.link)
                .font(UI.Start.detail)
                .fixedSize()
            }
            if shown.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxWidth: .infinity, minHeight: UI.Start.thumbHeight)
            } else {
                cardGrid(shown)
            }
        }
    }

    /// Lưới thẻ chia đều bề rộng (không dùng lưới lười: danh sách ngắn, và lưới lười có lúc bỏ sót hàng đầu).
    private func cardGrid(_ items: [RecentArchiveInfo]) -> some View {
        let columns = max(1, Int((gridWidth + UI.Start.gridSpacing) / (UI.Start.cardMinWidth + UI.Start.gridSpacing)))
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return VStack(alignment: .leading, spacing: UI.Start.gridRowSpacing) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(alignment: .top, spacing: UI.Start.gridSpacing) {
                    ForEach(row) { info in
                        ResumeArchiveCard(info: info,
                                          open: { workspace.open(urls: [info.url]) },
                                          openAtRoot: { workspace.open(urls: [info.url], resume: false) },
                                          remove: {
                                              Workspace.removeRecent(info.url)
                                              workspace.refreshRecentArchives()
                                          })
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(row.count..<columns, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if abs(width - gridWidth) > 0.5 { gridWidth = width }
        }
    }

    private func setRestoreOnLaunch(_ value: Bool) {
        restoreOnLaunch = value
        var preferences = BrowserPreferences.current
        preferences["restore"] = value ? "true" : "false"
        preferences.save()
    }

    /// Thả vào bất kỳ đâu trong cửa sổ đều được; khi đang kéo tệp vào thì cả màn hình sáng viền.
    private var dropHighlight: some View {
        RoundedRectangle(cornerRadius: UI.Start.cardRadius)
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            .background(Color.accentColor.opacity(0.05), in: RoundedRectangle(cornerRadius: UI.Start.cardRadius))
            .overlay {
                Label("Thả tệp nén vào đây", systemImage: "tray.and.arrow.down")
                    .font(UI.Start.stepTitle)
                    .padding(.horizontal, UI.Space.l)
                    .padding(.vertical, UI.Space.s)
                    .glassEffect(.regular, in: .capsule)
            }
            .padding(UI.Space.m)
            .allowsHitTesting(false)
    }

    // MARK: Lần đầu (chưa có tệp gần đây)

    private var firstRun: some View {
        VStack(alignment: .leading, spacing: UI.Space.xl) {
            dropZone
                .frame(height: UI.Start.dropMinHeight)
            quickStart
        }
        .frame(maxWidth: UI.Start.singleColumnMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private var dropZone: some View {
        VStack(spacing: UI.Space.s) {
            Image(systemName: "tray.and.arrow.down")
                .font(UI.Start.tileIcon)
                .foregroundStyle(Color.accentColor)
                .frame(width: UI.Start.dropIcon, height: UI.Start.dropIcon)
                .background(Color.accentColor.opacity(isDropTargeted ? 0.2 : 0.1), in: Circle())
                .accessibilityHidden(true)
            Text("Thả tệp nén vào đây").font(UI.Start.stepTitle)
            Text("Hoặc trong Finder: chuột phải vào tệp › Mở bằng › VieZip")
                .font(UI.Start.detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: UI.Start.dropTextWidth)
        }
        .padding(UI.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isDropTargeted ? Color.accentColor.opacity(0.06) : Color.clear,
                    in: RoundedRectangle(cornerRadius: UI.Start.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: UI.Start.cardRadius)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.2),
                              style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .accessibilityElement(children: .combine)
    }

    private var quickStart: some View {
        VStack(alignment: .leading, spacing: 0) {
            step(1, "Mở tệp nén",
                 "Bấm Mở tệp nén… hoặc thả tệp vào cửa sổ. Mỗi tệp mở trong một tab riêng, có cây thư mục bên trái.")
            Divider()
            step(2, "Xem trước, không cần giải nén",
                 "Bấm một lần để xem ảnh, PDF, văn bản, Word ở vùng bên phải. Bấm đúp để mở bằng ứng dụng mặc định.")
            Divider()
            step(3, "Chỉ giải nén phần cần dùng",
                 "Chọn mục rồi bấm Giải nén… (⌘E). Tệp nén gốc không bị thay đổi.")
            Divider()
            formats
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .startCard()
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: UI.Space.l) {
            Text(verbatim: "\(number)")
                .font(UI.Start.stepNumber)
                .foregroundStyle(Color.accentColor)
                .frame(width: UI.Start.stepBadge, height: UI.Start.stepBadge)
                .background(Color.accentColor.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UI.Space.xs) {
                Text(title).font(UI.Start.stepTitle)
                Text(detail).font(UI.Start.detail).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, UI.Space.xxl)
        .padding(.vertical, UI.Space.xl)
        .accessibilityElement(children: .combine)
    }

    private var formats: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: UI.Space.s) {
                formatChips
                Spacer(minLength: UI.Space.s)
                toolsLink
            }
            VStack(alignment: .leading, spacing: UI.Space.s) {
                HStack(spacing: UI.Space.s) { formatChips }
                toolsLink
            }
        }
        .padding(.horizontal, UI.Space.xxl)
        .padding(.vertical, UI.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.025))
    }

    @ViewBuilder
    private var formatChips: some View {
        Text("Định dạng:").font(UI.Start.detail).foregroundStyle(.secondary)
        ForEach(["ZIP", "TAR", "GZ", "RAR", "7Z"], id: \.self) { kind in
            let colors = UI.Start.badgeColors(kind)
            Text(verbatim: kind)
                .font(UI.Start.badgeText)
                .foregroundStyle(colors.foreground)
                .padding(.horizontal, UI.Space.s)
                .padding(.vertical, 3)
                .background(colors.background, in: RoundedRectangle(cornerRadius: UI.Radius.badge))
        }
    }

    private var toolsLink: some View {
        SettingsLink {
            Text("RAR, 7Z cần công cụ hỗ trợ — xem Cài đặt").lineLimit(1).fixedSize()
        }
        .buttonStyle(.link)
        .font(UI.Start.detail)
    }
}

/// Một thẻ "Tiếp tục duyệt": ảnh tệp đang xem (hoặc biểu tượng định dạng), tên tệp nén,
/// định dạng · dung lượng · lần mở, và vị trí đã dừng (thư mục › tệp) — tương tự "Trang 3 / 20" của ViePDF.
private struct ResumeArchiveCard: View {
    let info: RecentArchiveInfo
    let open: () -> Void
    let openAtRoot: () -> Void
    let remove: () -> Void
    @State private var hovering = false
    @State private var thumbnail: NSImage?

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: UI.Space.m) {
                preview
                    .frame(maxWidth: .infinity)
                    .frame(height: UI.Start.thumbHeight)
                    .background(Color.primary.opacity(hovering ? 0.09 : 0.055),
                                in: RoundedRectangle(cornerRadius: UI.Start.cardRadius))
                    .clipShape(RoundedRectangle(cornerRadius: UI.Start.cardRadius))
                VStack(alignment: .leading, spacing: UI.Space.xs) {
                    Text(verbatim: info.name)
                        .font(UI.Start.cardTitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(verbatim: info.summary)
                        .font(UI.Start.cardDetail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Label {
                        Text(verbatim: info.position ?? L10n.text("Thư mục gốc"))
                            .lineLimit(1)
                            .truncationMode(.head)
                    } icon: {
                        Image(systemName: info.position == nil ? "archivebox" : "folder")
                    }
                    .font(UI.Start.detail)
                    .foregroundStyle(info.position == nil ? Color.secondary : Color.accentColor)
                    .padding(.top, UI.Space.xxs)
                }
                .padding(.horizontal, UI.Space.xxs)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StartActionButtonStyle())
        .overlay(alignment: .topTrailing) {
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(UI.Typeface.smallControl)
                    .frame(width: UI.Start.removeButton, height: UI.Start.removeButton)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(UI.Space.s)
            .opacity(hovering ? 1 : 0)
            .help("Xóa khỏi danh sách")
            .accessibilityLabel(Text("Xóa khỏi danh sách"))
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(info.url.path)
        .contextMenu {
            Button("Mở", action: open)
            if info.position != nil { Button("Mở từ thư mục gốc", action: openAtRoot) }
            Button("Hiện trong Finder") { NSWorkspace.shared.activateFileViewerSelecting([info.url]) }
            Divider()
            Button("Xóa khỏi danh sách", action: remove)
        }
        .task(id: info.thumbnailKey) {
            guard let file = info.thumbnailFile else { thumbnail = nil; return }
            thumbnail = await Task.detached(priority: .utility) { NSImage(contentsOf: file) }.value
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                .padding(.horizontal, UI.Space.xl)
                .padding(.vertical, UI.Space.l)
        } else {
            let colors = UI.Start.badgeColors(info.kind)
            VStack(spacing: UI.Space.s) {
                Image(systemName: "doc.zipper")
                    .font(UI.Start.cardIcon)
                    .foregroundStyle(colors.foreground)
                Text(verbatim: info.kind)
                    .font(UI.Start.badgeText)
                    .tracking(0.3)
                    .foregroundStyle(colors.foreground)
                    .padding(.horizontal, UI.Space.s)
                    .padding(.vertical, 3)
                    .background(colors.background, in: RoundedRectangle(cornerRadius: UI.Radius.badge))
            }
            .accessibilityHidden(true)
        }
    }
}

/// Nút hành động lớn: tự vẽ nền; khi nhấn chỉ mờ nhẹ.
private struct StartActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.82 : 1)
    }
}

private extension View {
    func startCard() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: UI.Start.cardRadius))
            .clipShape(RoundedRectangle(cornerRadius: UI.Start.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: UI.Start.cardRadius).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

private struct SearchEmptyView: View {
    var query: String
    var archiveName: String
    var totalFiles: Int
    var onClear: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Không tìm thấy kết quả", systemImage: "magnifyingglass")
        } description: {
            Text("Không có file nào khớp với \"\(query)\"\nĐã tìm trong \(totalFiles) file của \(archiveName)")
        } actions: {
            Button("Xóa tìm kiếm") { onClear() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Thư mục hiện tại không có mục nào (chế độ Danh sách/Lưới).
private struct FolderEmptyView: View {
    var body: some View {
        ContentUnavailableView("Thư mục trống", systemImage: "folder",
                               description: Text("Thư mục này không chứa file hay thư mục con nào"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .font(UI.Typeface.dialogIcon)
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
        .padding(UI.Space.sheet)
        .frame(width: UI.Sheet.password)
    }
}
