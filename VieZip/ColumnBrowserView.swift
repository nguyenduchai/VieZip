import AppKit
import SwiftUI
import UniformTypeIdentifiers
import os

// MARK: - Kéo tệp ra Finder

/// Tệp nhỏ hoặc đã có trong bộ nhớ đệm: đưa tệp ngay (như trước).
/// Tệp lớn chưa giải nén: mở phiên kéo AppKit với "hứa tệp" — kéo không chờ gì,
/// khi thả Finder báo thư mục đích và VieZip giải nén ở nền rồi ghi vào đó.
enum ArchiveDrag {
    /// Giải nén đồng bộ lúc bắt đầu kéo chặn luồng giao diện: chỉ cho tệp nhỏ; tệp lớn hơn dùng lời hứa tệp.
    static let immediateLimit: UInt64 = 2 * 1024 * 1024

    static func provider(for entry: ArchiveEntry, model: ArchiveModel) -> NSItemProvider? {
        guard !entry.isDirectory, !entry.isLink else { return nil }
        if let cached = model.cachedExtractedURL(for: entry) { return NSItemProvider(contentsOf: cached) }
        if entry.size <= immediateLimit {
            guard let url = try? model.extractedURL(for: entry) else { return nil }
            return NSItemProvider(contentsOf: url)
        }
        // Trả nil để SwiftUI không tự kéo; phiên kéo hứa tệp bắt đầu từ chính sự kiện chuột này.
        MainActor.assumeIsolated { beginPromiseDrag(entry: entry, model: model) }
        return nil
    }

    @MainActor private static func beginPromiseDrag(entry: ArchiveEntry, model: ArchiveModel) {
        guard let event = NSApp.currentEvent,
              event.type == .leftMouseDragged || event.type == .leftMouseDown,
              let view = (event.window ?? NSApp.keyWindow)?.contentView else { return }
        let type = UTType(filenameExtension: entry.fileExtension) ?? .data
        let delegate = FilePromiseWriter(entry: entry, model: model)
        let promise = NSFilePromiseProvider(fileType: type.identifier, delegate: delegate)
        promise.userInfo = delegate  // giữ delegate sống tới khi Finder lấy tệp xong
        let item = NSDraggingItem(pasteboardWriter: promise)
        let icon = NSWorkspace.shared.icon(for: type)
        icon.size = NSSize(width: 32, height: 32)
        let point = view.convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32), contents: icon)
        view.beginDraggingSession(with: [item], event: event, source: DragSource.shared)
    }

    private final class DragSource: NSObject, NSDraggingSource {
        static let shared = DragSource()
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? .copy : []
        }
    }

    /// Ghi tệp khi Finder thực hiện lời hứa: giải nén nền (qua hàng đợi có giới hạn) rồi sao chép tới đích.
    private final class FilePromiseWriter: NSObject, NSFilePromiseProviderDelegate {
        let entry: ArchiveEntry
        let model: ArchiveModel
        private let queue: OperationQueue = {
            let queue = OperationQueue()
            queue.qualityOfService = .userInitiated
            return queue
        }()

        init(entry: ArchiveEntry, model: ArchiveModel) {
            self.entry = entry
            self.model = model
        }

        func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
            entry.name
        }

        func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

        func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL,
                                 completionHandler: @escaping (Error?) -> Void) {
            let entry = entry
            let model = model
            Task { @MainActor in
                model.preparingFileCount += 1
                defer { model.preparingFileCount -= 1 }
                do {
                    let source = try await model.extractedURLAsync(for: entry)
                    try await Task.detached(priority: .userInitiated) {
                        try FileManager.default.copyItem(at: source, to: Self.available(url))
                    }.value
                    completionHandler(nil)
                } catch {
                    model.errorMessage = error.localizedDescription
                    completionHandler(error)
                }
            }
        }

        /// Không ghi đè tệp đã có ở đích: thêm số như Finder ("Tên 2.ext").
        private static func available(_ url: URL) -> URL {
            let fm = FileManager.default
            guard fm.fileExists(atPath: url.path) else { return url }
            let ext = url.pathExtension
            let stem = url.deletingPathExtension().lastPathComponent
            var index = 2
            while true {
                let name = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
                let candidate = url.deletingLastPathComponent().appendingPathComponent(name)
                if !fm.fileExists(atPath: candidate.path) { return candidate }
                index += 1
            }
        }
    }
}

// MARK: - Column browser (kiểu Finder)

/// Duyệt archive dạng cột kiểu Finder: mỗi cột là một thư mục. Xem trước nằm ở vùng bên phải chung
/// của cửa sổ (như Danh sách và Lưới), không có cột xem trước riêng.
struct ColumnBrowserView: View {
    @Bindable var tab: ArchiveTab
    var actions: EntryActions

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

    /// Mỗi cột rộng vừa tên dài nhất của chính nó (200–340). Còn chỗ thì mỗi cột giãn thêm
    /// tối đa một nửa độ rộng của nó, phần còn lại để trống như Finder (không kéo một cột hết cửa sổ).
    private func columnWidths(viewport: Double) -> [String: Double] {
        let fits = visibleColumns.map(fittedWidth)
        let used = fits.reduce(0, +) + Double(max(0, fits.count - 1))
        let share = max(0, viewport - used) / Double(max(1, fits.count))
        return Dictionary(zip(visibleColumns, fits.map { $0 + min(share, $0 * 0.5) }), uniquingKeysWith: { a, _ in a })
    }

    /// Độ rộng vừa tên dài nhất của một cột; đo một lần cho mỗi thư mục (nhớ trong model).
    private func fittedWidth(_ path: String) -> Double {
        model.cachedLayoutValue("column-fit|\(NSFont.systemFontSize)|" + path) {
            autoFitWidth(for: model.children(of: path))
        }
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
        // Đo bề rộng ở NGOÀI ScrollView để chia cột theo cửa sổ.
        GeometryReader { geo in
            let widths = columnWidths(viewport: geo.size.width)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(visibleColumns, id: \.self) { path in
                            FolderColumn(
                                title: path.isEmpty ? L10n.text("Tất cả nội dung") : (path as NSString).lastPathComponent,
                                icon: path.isEmpty ? "archivebox" : "folder",
                                children: model.children(of: path),
                                selection: binding(for: path),
                                selectedIDs: model.selection,
                                actions: actions,
                                onDrag: { entry in ArchiveDrag.provider(for: entry, model: tab.model) }
                            )
                            .frame(width: widths[path] ?? 240)
                            .background(TabScrollMemory(tab:tab,key:"column-list:"+path))
                            .id(path)
                            Divider()
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .onChange(of: tab.columnPath) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(tab.columnPath.last, anchor: .trailing)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TabScrollMemory(tab:tab,key:"columns"))
        .onKeyPress(.leftArrow, action: focusParent)
        .onKeyPress(.rightArrow, action: focusChildOrOpen)
        .onKeyPress(.return, action: openFocused)
        .onKeyPress(.space) {
            guard let file = selectedFile else { return .ignored }
            actions.quickLook(file)
            return .handled
        }
    }

    // MARK: - Selection

    /// Mục tô sáng của mỗi cột suy ra từ trạng thái chung (đường dẫn cột + lựa chọn), không giữ bản sao riêng:
    /// chọn ở Danh sách/Lưới rồi chuyển sang Cột vẫn khớp.
    private func binding(for column: String) -> Binding<String?> {
        Binding(
            get: { selectedID(inColumn: column) },
            set: { newID in
                guard let id = newID, let entry = model.entry(for: id) else { return }
                tab.selectInColumns(entry)
            }
        )
    }

    private func selectedID(inColumn column: String) -> String? {
        if let index = tab.columnPath.firstIndex(of: column), index + 1 < tab.columnPath.count {
            return tab.columnPath[index + 1]
        }
        return model.selection.sorted().first { model.entry(for: $0)?.parentPath == column }
    }

    // MARK: - Keyboard

    /// ←: chọn thư mục chứa mục đang chọn (lùi một cột).
    private func focusParent() -> KeyPress.Result {
        guard let current = model.selection.sorted().first.flatMap({ model.entry(for: $0) }),
              !current.parentPath.isEmpty, let parent = model.entry(for: current.parentPath) else { return .ignored }
        tab.selectInColumns(parent)
        return .handled
    }

    /// →: vào thư mục đang chọn và chọn mục đầu tiên của nó; với tệp thì mở như trước.
    private func focusChildOrOpen() -> KeyPress.Result {
        guard let current = model.selection.sorted().first.flatMap({ model.entry(for: $0) }) else { return .ignored }
        if current.isDirectory {
            guard let first = model.children(of: current.path).first else { return .handled }
            tab.selectInColumns(first)
        } else {
            actions.open(current)
        }
        return .handled
    }

    private func openFocused() -> KeyPress.Result {
        if let id=model.selection.sorted().first, let file=model.entry(for:id) {
            actions.open(file)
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
    var selectedIDs: Set<String>
    var actions: EntryActions
    var onDrag: (ArchiveEntry) -> NSItemProvider?
    @AppStorage("browserFontSize") private var browserFontSize = 13.0
    @AppStorage("listDensity") private var density = "comfortable"
    private var compactRows: Bool { density == "compact" }
    @FocusState private var hasFocus: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Cùng chiều cao và kiểu chữ với hàng tiêu đề của bảng Danh sách.
            HStack(spacing: UI.Space.s) {
                Image(systemName: icon)
                    .font(UI.Typeface.columnHeader)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(UI.Typeface.columnHeader)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: UI.Space.xs)
                Text("\(children.count)")
                    .font(UI.Typeface.columnCount)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .padding(.horizontal, UI.Space.m)
            .frame(height: 28)
            Divider()
            if children.isEmpty {
                Text("Thư mục trống")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: selection) {
                    ForEach(children) { entry in
                        HStack(spacing: UI.Space.s) {
                            FileIcon(entry: entry, size: 18)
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
                        .itemProvider { onDrag(entry) }
                    }
                }
                // Bấm đúp như bảng Danh sách: hành động chính của hệ thống, không thêm cử chỉ cho từng hàng.
                .contextMenu(forSelectionType: String.self) { ids in
                    EntryContextMenu(entries: menuEntries(ids), actions: actions)
                } primaryAction: { ids in
                    guard ids.count == 1, let entry = menuEntries(ids).first else { return }
                    actions.open(entry)
                }
                .listStyle(.plain)
                .font(UI.Typeface.browser(browserFontSize))
                .environment(\.defaultMinListRowHeight, UI.Row.height(compact: compactRows))
                .focusable()
                .focusEffectDisabled()
                .focused($hasFocus)
                .onChange(of: selection.wrappedValue) { _, value in
                    if value != nil { hasFocus = true }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// Mục của menu: khi bấm vào một mục đang thuộc lựa chọn nhiều mục thì dùng cả lựa chọn.
    private func menuEntries(_ ids: Set<String>) -> [ArchiveEntry] {
        let wanted = ids.count == 1 && selectedIDs.count > 1 && selectedIDs.isSuperset(of: ids) ? selectedIDs : ids
        return children.filter { wanted.contains($0.id) }
    }
}

// MARK: - Bảng danh sách (chế độ List / kết quả tìm kiếm)

/// Table co giãn: cột Tên linh động, kéo divider chỉnh rộng, click tiêu đề để sort.
struct ResultsTableView: View {
    @Bindable var tab: ArchiveTab
    var actions: EntryActions
    @AppStorage("browserFontSize") private var browserFontSize = 13.0
    @AppStorage("listDensity") private var density = "comfortable"
    private var compactRows: Bool { density == "compact" }
    @FocusState private var hasFocus: Bool

    private var model: ArchiveModel { tab.model }

    var body: some View {
        Table(displayedEntries, selection: $tab.model.selection, sortOrder: $tab.sortOrder) {
            TableColumn("Tên", sortUsing: KeyPathComparator(\ArchiveEntry.name)) { entry in
                HStack(spacing: UI.Space.s) {
                    FileIcon(entry: entry, size: 18)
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
                .itemProvider { ArchiveDrag.provider(for: entry, model: tab.model) }
            }
            .width(min: 150, ideal: 280)

            TableColumn("Loại", sortUsing: KeyPathComparator(\ArchiveEntry.kindDescription)) { entry in
                Text(entry.kindDescription).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 100)

            TableColumn("Dung lượng", sortUsing: KeyPathComparator(\ArchiveEntry.size)) { entry in
                Text(entry.isDirectory ? "—" : ByteCountFormatter.string(fromByteCount: Int64(clamping: entry.size), countStyle: .file))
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
        // Hàng đang chọn đã được tô sáng; viền tiêu điểm bao cả bảng là thừa.
        .focusEffectDisabled()
        .focused($hasFocus)
        .onChange(of: model.selection) { _, selection in
            if !selection.isEmpty { hasFocus = true }
        }
        .onKeyPress(.space) {
            guard let id = model.selection.first, let entry = model.entry(for: id), !entry.isDirectory else { return .ignored }
            actions.quickLook(entry)
            return .handled
        }
        .onKeyPress(.return) {
            guard let id = model.selection.first, let entry = model.entry(for: id) else { return .ignored }
            actions.open(entry)
            return .handled
        }
        .contextMenu(forSelectionType: String.self) { ids in
            EntryContextMenu(entries: ids.compactMap { model.entry(for: $0) }
                                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending },
                             actions: actions)
        } primaryAction: { ids in
            guard ids.count == 1, let id=ids.first,let entry=model.entry(for:id) else { return }
            actions.open(entry)
        }
        .font(UI.Typeface.browser(browserFontSize))
        .environment(\.defaultMinListRowHeight, UI.Row.height(compact: compactRows))
        .background(TabScrollMemory(tab:tab,key:"list:"+model.currentPath))
    }


    private var displayedEntries: [ArchiveEntry] {
        model.presentedEntries(sortedBy: tab.sortOrder)
    }

    private func dateString(for entry: ArchiveEntry) -> String {
        entry.modifiedDate?.formatted(date: .numeric, time: .shortened) ?? "—"
    }
}

/// Records native scrolling per tab without keeping all archive views alive.
struct TabScrollMemory:NSViewRepresentable {
    var tab:ArchiveTab
    var key:String
    func makeNSView(context:Context)->Probe { let view=Probe();view.tab=tab;view.key=key;return view }
    func updateNSView(_ view:Probe,context:Context) { if view.key != key { view.detach();view.key=key };view.tab=tab;view.connect() }
    final class Probe:NSView {
        weak var tab:ArchiveTab?
        var key=""
        var token:NSObjectProtocol?
        weak var clip:NSClipView?
        var restoring=false
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow();connect() }
        override func setFrameSize(_ newSize:NSSize) { super.setFrameSize(newSize);connect() }
        override func viewWillMove(toWindow newWindow:NSWindow?) { if newWindow == nil { detach() };super.viewWillMove(toWindow:newWindow) }
        func detach() { if let token { NotificationCenter.default.removeObserver(token) };token=nil;clip=nil;restoring=false }
        func connect() {
            guard token == nil, window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.token == nil else { return }
                guard self.bounds.width > 1,self.bounds.height > 1 else { return }
                func scrolls(in view:NSView)->[NSScrollView] {
                    ((view as? NSScrollView).map { [$0] } ?? [])
                        + view.subviews.filter { $0 !== self }.flatMap { scrolls(in:$0) }
                }
                var parent=self.superview
                var chosen:NSScrollView?
                let probe=self.convert(self.bounds,to:nil)
                while let view=parent,chosen == nil {
                    chosen=scrolls(in:view).filter { candidate in
                        let wantsHorizontal=self.key == "columns"
                        guard wantsHorizontal ? candidate.hasHorizontalScroller : candidate.hasVerticalScroller else { return false }
                        let frame=candidate.convert(candidate.bounds,to:nil)
                        return frame.contains(NSPoint(x:probe.midX,y:probe.midY))
                    }.max { left,right in
                        let l=left.convert(left.bounds,to:nil).intersection(probe)
                        let r=right.convert(right.bounds,to:nil).intersection(probe)
                        if self.key == "columns" { return l.width*l.height < r.width*r.height }
                        // A vertical list can be nested inside the horizontal columns scroller.
                        // Choose the smallest enclosing scroll view, not its full-window ancestor.
                        let leftArea=left.bounds.width*left.bounds.height
                        let rightArea=right.bounds.width*right.bounds.height
                        return leftArea > rightArea
                    }
                    parent=view.superview
                }
                guard let scroll=chosen else { return }
                let clip=scroll.contentView;self.clip=clip;clip.postsBoundsChangedNotifications=true
                let kind=String(self.key.split(separator:":").first ?? "")
                let savedY=Double(self.tab?.scrollPositions[self.key]?.y ?? -1)
                Logger(subsystem:"com.example.VieZip",category:"Scroll").debug("Connect kind=\(kind,privacy:.public) savedY=\(savedY) height=\(Double(clip.bounds.height))")
                if Self.remembersLocation,let point=self.tab?.scrollPositions[self.key] {
                    self.restoring=true
                    let restoreKey=self.key
                    // Native List finishes assigning its row geometry after the hosting view mounts.
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.05) { [weak self,weak clip,weak scroll] in
                        guard let self,let clip,let scroll,self.window != nil,self.clip === clip,self.key == restoreKey,self.tab?.isActive == true else { return }
                        clip.scroll(to:clip.constrainBoundsRect(NSRect(origin:point,size:clip.bounds.size)).origin)
                        scroll.reflectScrolledClipView(clip)
                        self.restoring=false
                        self.tab?.scrollPositions[restoreKey]=clip.bounds.origin
                    }
                }
                self.token=NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:clip,queue:.main) { [weak self] _ in
                    guard let self,self.window != nil,!self.restoring,self.tab?.isActive == true,let clip=self.clip,Self.remembersLocation else { return }
                    self.tab?.scrollPositions[self.key]=clip.bounds.origin
                }
            }
        }
        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
        /// Đọc một khóa thay vì dựng lại toàn bộ cài đặt ở mỗi sự kiện cuộn.
        static var remembersLocation: Bool { UserDefaults.standard.object(forKey:"rememberTabLocation") as? Bool ?? true }
    }
}
