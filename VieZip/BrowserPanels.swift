import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Biểu tượng loại tệp của macOS, nhớ theo đuôi tệp. Dùng chung cho Danh sách, Cột, Lưới và vùng bên phải.
@MainActor enum FileTypeIcon {
    private static var cache: [String: NSImage] = [:]
    static func image(isDirectory: Bool, fileExtension: String) -> NSImage {
        let key = isDirectory ? "/" : fileExtension
        if let cached = cache[key] { return cached }
        let type: UTType = isDirectory ? .folder : (UTType(filenameExtension: fileExtension) ?? .data)
        let image = NSWorkspace.shared.icon(for: type)
        cache[key] = image
        return image
    }
}

struct FileIcon: View {
    let entry: ArchiveEntry
    let size: CGFloat
    var body: some View {
        Image(nsImage: FileTypeIcon.image(isDirectory: entry.isDirectory, fileExtension: entry.fileExtension))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Thao tác trên mục của tệp nén, dùng chung cho Danh sách, Cột và Lưới (menu chuột phải, bấm đúp, phím).
struct EntryActions {
    /// Tệp: mở bằng ứng dụng mặc định; thư mục: vào thư mục.
    var open: (ArchiveEntry) -> Void
    var openWith: (ArchiveEntry) -> Void
    var quickLook: (ArchiveEntry) -> Void
    var extract: (ArchiveEntry) -> Void
    var extractPaths: (Set<String>) -> Void
    var info: (ArchiveEntry) -> Void
    var share: ([ArchiveEntry]) -> Void
}

/// Một menu chuột phải cho mọi kiểu xem: cùng mục, cùng thứ tự, cùng nhãn.
struct EntryContextMenu: View {
    let entries: [ArchiveEntry]
    let actions: EntryActions

    var body: some View {
        if entries.count == 1, let entry = entries.first {
            Button(entry.isDirectory ? L10n.text("Mở thư mục") : L10n.text("Mở tệp")) { actions.open(entry) }
            if !entry.isDirectory {
                Button(L10n.text("Mở bằng…")) { actions.openWith(entry) }
                Button(L10n.text("Xem nhanh")) { actions.quickLook(entry) }
            }
            Divider()
            Button(entry.isDirectory ? L10n.text("Giải nén thư mục này…") : L10n.text("Giải nén tệp này…")) { actions.extract(entry) }
            Divider()
            Button(L10n.text("Thông tin")) { actions.info(entry) }
            Button(L10n.text("Chia sẻ…")) { actions.share([entry]) }
            Button(L10n.text("Sao chép đường dẫn")) { Self.copyPaths([entry]) }
        } else if !entries.isEmpty {
            Button(L10n.format("Giải nén %lld mục…", entries.count)) { actions.extractPaths(Set(entries.map(\.id))) }
            Button(L10n.format("Chia sẻ %lld mục…", entries.count)) { actions.share(entries) }
            Divider()
            Button(L10n.text("Sao chép đường dẫn")) { Self.copyPaths(entries) }
        }
    }

    static func copyPaths(_ entries: [ArchiveEntry]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entries.map(\.path).joined(separator: "\n"), forType: .string)
    }
}

/// Đầu mục dùng chung cho Xem trước và Thông tin: biểu tượng loại tệp của macOS, tên, dòng mô tả.
struct EntryHeader: View {
    let title: String
    let subtitle: String
    let icon: NSImage

    init(entry: ArchiveEntry) {
        title = entry.name
        var parts = [entry.kindDescription]
        if !entry.isDirectory {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(clamping: entry.size), countStyle: .file))
        }
        if let date = entry.modifiedDate { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        subtitle = parts.joined(separator: " • ")
        icon = MainActor.assumeIsolated { FileTypeIcon.image(isDirectory: entry.isDirectory, fileExtension: entry.fileExtension) }
    }

    init(archiveName: String, format: ArchiveFormat?) {
        title = archiveName
        subtitle = format.map { $0.displayName + " • " + L10n.text("Chỉ đọc") } ?? L10n.text("Chỉ đọc")
        let type = UTType(filenameExtension: (archiveName as NSString).pathExtension) ?? .archive
        icon = NSWorkspace.shared.icon(for: type)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Text(verbatim: subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

extension View {
    /// Thẻ nội dung của vùng bên phải: cùng nền, bo góc và viền cho xem trước lẫn thông tin.
    func inspectorCard() -> some View {
        background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: UI.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: UI.Radius.card, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor)))
    }
}

/// Cây thư mục dùng chung trạng thái điều hướng với danh sách và chế độ Cột.
/// Chỉ để điều hướng: thông tin tệp nén nằm ở vùng xem trước (khi chưa chọn gì) và menu Tệp nén,
/// trạng thái chỉ đọc nằm ở thanh đáy — không lặp lại ở đây.
/// Nhánh mở/đóng lưu trong tab (không trong view): đổi tab rồi quay lại, cây giữ nguyên.
struct ArchiveSidebar: View {
    @Bindable var tab: ArchiveTab

    var body: some View {
        List(selection: folderSelection) {
            Section("Trong tệp nén") {
                Label("Tất cả nội dung", systemImage: "archivebox")
                    .tag("")
                ForEach(tab.model.folderTree) { node in
                    FolderTreeRow(node: node, tab: tab)
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel("Cây thư mục trong tệp nén")
        .onChange(of: tab.model.currentPath, initial: true) { _, path in tab.revealInTree(path) }
    }

    private var folderSelection: Binding<String?> {
        Binding(get: { tab.model.currentPath }, set: { path in
            if let path { tab.showFolder(path) }
        })
    }
}

private struct FolderTreeRow: View {
    let node: FolderNode
    @Bindable var tab: ArchiveTab

    var body: some View {
        if node.children.isEmpty {
            label.tag(node.id)
        } else {
            DisclosureGroup(isExpanded: Binding(
                get: { tab.expandedFolders.contains(node.id) },
                set: { open in if open { tab.expandedFolders.insert(node.id) } else { tab.expandedFolders.remove(node.id) } }
            )) {
                ForEach(node.children) { child in FolderTreeRow(node: child, tab: tab) }
            } label: {
                label
            }
            .tag(node.id)
        }
    }

    private var label: some View {
        Label(node.name, systemImage: "folder")
            .lineLimit(1)
            .help(node.id)
    }
}

struct ArchiveInspector: View {
    var model: ArchiveModel
    @Binding var section: InspectorSection

    private var entries: [ArchiveEntry] {
        model.selection.sorted().compactMap { model.entry(for: $0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Chỉ một tệp được chọn mới có hai cách xem; thư mục, nhiều mục hoặc chưa chọn thì chỉ có Thông tin.
            if entries.count == 1, let entry = entries.first, !entry.isDirectory {
                Picker("Nội dung vùng bên phải", selection: $section) {
                    ForEach(InspectorSection.allCases) { item in Text(L10n.text(item.rawValue)).tag(item) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 10)
            }
            if entries.count > 1 {
                selectionSummary
            } else if let entry = entries.first {
                if section == .preview && !entry.isDirectory { PreviewPane(model: model, entry: entry) }
                else { ArchiveInformation(model: model, entry: entry) }
            } else {
                // Chưa chọn gì: thông tin thư mục đang xem (gốc = thông tin tệp nén) thay vì để trống.
                ArchiveInformation(model: model, entry: model.currentPath.isEmpty ? nil : model.directoryEntry(for: model.currentPath))
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Xem trước và thông tin")
    }

    private var selectionSummary: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.on.doc")
                .font(UI.Typeface.selectionIcon)
                .foregroundStyle(.secondary)
            Text("Đã chọn \(entries.count) mục").font(.headline)
            let stats = model.selectionStats(Set(entries.map(\.path)))
            Text("\(stats.files) tệp • \(ArchiveInformation.byteString(stats.bytes))")
                .foregroundStyle(.secondary)
            Text("Giải nén thư mục sẽ bao gồm các mục bên trong.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ArchiveInformation: View {
    var model: ArchiveModel
    var entry: ArchiveEntry?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    if let entry { EntryHeader(entry: entry) }
                    else { EntryHeader(archiveName: model.archiveName, format: model.format) }
                }
                VStack(alignment: .leading, spacing: 10) {
                    row("Đường dẫn", entry?.path ?? model.archiveURL?.path ?? "—")
                    if let entry {
                        if !entry.isDirectory {
                            row("Dung lượng", Self.byteString(entry.size))
                            row("Đã nén", entry.compressedSize > 0 ? Self.byteString(entry.compressedSize) : "—")
                            row("Phương pháp nén", entry.compressionName ?? "—")
                            row("CRC32", entry.checksum.map { String(format: "%08X", $0) } ?? "—")
                        } else {
                            row("Bên trong", String(localized:"\(model.selectionStats([entry.path]).files) tệp",bundle:L10n.bundle,locale:L10n.locale))
                        }
                        row("Ngày sửa", entry.modifiedDate?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                        row("Mã hóa", L10n.text(entry.isEncrypted.map { $0 ? "Có" : "Không" } ?? "Không rõ"))
                    } else {
                        row("Nội dung", String(localized:"\(model.folderCount) thư mục • \(model.fileCount) tệp",bundle:L10n.bundle,locale:L10n.locale))
                        row("Dung lượng giải nén", Self.byteString(model.totalUncompressed))
                        row("Khả năng sửa", L10n.text("Chỉ đọc; xử lý trên bản giải nén"))
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inspectorCard()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.text(label)).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func byteString(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
    }
}

/// Bản lựa chọn trước khi ghi ra thư mục đích.
struct ExtractionRequest: Identifiable {
    let id = UUID()
    let selectedPaths: Set<String>?
}

struct ExtractionOptionsSheet: View {
    var archiveURL: URL
    var model: ArchiveModel
    var selectedPaths: Set<String>?
    var onExtract: (ExtractionOptions) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var all = false
    @State private var destination: URL?
    @State private var createFolder = true
    @State private var policy = ExtractionConflictPolicy.ask
    @State private var reveal = true
    @State private var showLargeWarning=false

    /// Số liệu phạm vi đang chọn, đọc từ tổng hợp tính sẵn (không dựng lại danh sách mục mỗi lần vẽ).
    private var stats: SelectionStats {
        model.selectionStats(all ? nil : selectedPaths)
    }

    var body: some View {
        let stats = stats
        VStack(alignment: .leading, spacing: 16) {
            Label("Giải nén \(archiveURL.lastPathComponent)", systemImage: "archivebox")
                .font(.headline)
                .lineLimit(2)
            Form {
                Picker("Phạm vi", selection: $all) {
                    Text("Toàn bộ tệp nén").tag(true)
                    if selectedPaths != nil { Text("Các mục đã chọn").tag(false) }
                }
                Text("\(stats.files) tệp • \(stats.directories) thư mục")
                    .foregroundStyle(.secondary)
                Text(L10n.format("Dung lượng khai báo: %@",ByteCountFormatter.string(fromByteCount:Int64(clamping:stats.bytes),countStyle:.file)))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Text("Thư mục đích")
                    Spacer()
                    Text(destination?.path ?? L10n.text("Chưa chọn thư mục"))
                        .foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle)
                        .help(destination?.path ?? "")
                    Button("Chọn…") { chooseDestination() }
                        .accessibilityLabel("Chọn thư mục đích")
                }
                Toggle("Tạo thư mục bao ngoài", isOn: $createFolder)
                Picker("Khi trùng tên", selection: $policy) {
                    ForEach(ExtractionConflictPolicy.allCases) { item in Text(L10n.text(item.rawValue)).tag(item) }
                }
                Toggle("Mở thư mục kết quả", isOn: $reveal)
                Text("Luôn giữ nguyên tệp nén nguồn. Giải nén toàn bộ giữ cả mục ẩn và metadata macOS.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            HStack {
                Button("Hủy") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L10n.text("action.extract")) {
                    if BrowserActionPolicy.largeExtractionSize(bytes:stats.bytes) != nil { showLargeWarning=true }
                    else { submit() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(destination == nil || stats.total == 0)
            }
        }
        .padding(UI.Space.sheet)
        .frame(width: UI.Sheet.formWidth)
        .alert("Giải nén dung lượng lớn?",isPresented:$showLargeWarning) {
            Button("Hủy",role:.cancel) {}
            Button("Tiếp tục giải nén") { submit() }
        } message: {
            Text(L10n.format("Tệp nén khai báo %@ sau giải nén. Kiểm tra dung lượng trống trước khi tiếp tục. Đây là ước tính từ metadata.",ByteCountFormatter.string(fromByteCount:Int64(clamping:stats.bytes),countStyle:.file)))
        }
        .onAppear {
            all = selectedPaths == nil
            let p=BrowserPreferences.current
            reveal=p.bool("reveal");createFolder=p.bool("enclosing")
            policy=p["conflict"] == "skip" ? .skip : p["conflict"] == "keepBoth" ? .keepBoth : .ask
            if p["destination"] == "beside" { destination=archiveURL.deletingLastPathComponent() }
            else if p["destination"] == "last", let path=UserDefaults.standard.string(forKey:"lastExtractionDirectory"),
                    (try? URL(fileURLWithPath:path).resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true { destination=URL(fileURLWithPath:path) }
        }
    }

    private func submit() {
        guard let destination else { return }
        UserDefaults.standard.set(destination.path,forKey:"lastExtractionDirectory")
        onExtract(ExtractionOptions(selectedPaths:all ? nil : selectedPaths,destination:destination,
                                    createEnclosingFolder:createFolder,conflictPolicy:policy,reveal:reveal,
                                    preserveDates:BrowserPreferences.current.bool("preserveDates")))
        dismiss()
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Chọn thư mục đích", bundle:L10n.bundle, locale:L10n.locale)
        if panel.runModal() == .OK { destination = panel.url }
    }
}
