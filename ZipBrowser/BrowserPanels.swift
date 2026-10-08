import SwiftUI

/// Cây thư mục dùng chung trạng thái điều hướng với danh sách và chế độ Cột.
struct ArchiveSidebar: View {
    @Bindable var tab: ArchiveTab
    var onArchiveInfo: () -> Void

    var body: some View {
        List(selection: folderSelection) {
            Section("Trong tệp nén") {
                Label("Tất cả nội dung", systemImage: "archivebox")
                    .tag("")
                OutlineGroup(tab.model.folderTree, children: \.outlineChildren) { node in
                    Label(node.name, systemImage: "folder")
                        .lineLimit(1)
                        .help(node.id)
                        .tag(node.id)
                }
            }
            Section("Tệp nén") {
                Button(action: onArchiveInfo) {
                    Label("Thông tin tệp nén", systemImage: "info.circle")
                }
                .buttonStyle(.plain)
                Label(tab.model.format?.isReadOnly == true ? "Chỉ đọc" : "Có thể sửa ZIP",
                      systemImage: tab.model.format?.isReadOnly == true ? "lock" : "pencil")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel("Cây thư mục trong tệp nén")
    }

    private var folderSelection: Binding<String?> {
        Binding(get: { tab.model.currentPath }, set: { path in
            if let path { tab.showFolder(path) }
        })
    }
}

extension FolderNode {
    var outlineChildren: [FolderNode]? { children.isEmpty ? nil : children }
}

struct ArchiveInspector: View {
    var model: ArchiveModel
    @Binding var section: InspectorSection
    var onExtract: ([ArchiveEntry]) -> Void

    private var entries: [ArchiveEntry] {
        model.selection.sorted().compactMap { model.entry(for: $0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Nội dung vùng bên phải", selection: $section) {
                ForEach(InspectorSection.allCases) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            Divider()
            if entries.count > 1 {
                selectionSummary
            } else if section == .preview {
                PreviewPane(model: model, entry: entries.first)
            } else {
                ArchiveInformation(model: model, entry: entries.first)
            }
            if !entries.isEmpty {
                Divider()
                Button {
                    onExtract(entries)
                } label: {
                    Label(entries.count == 1 ? "Giải nén mục này…" : "Giải nén các mục đã chọn…",
                          systemImage: "square.and.arrow.down")
                }
                .disabled(model.isLoading)
                .padding(10)
            }
        }
        .frame(maxHeight: .infinity)
        .background(.background)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Xem trước và thông tin")
    }

    private var selectionSummary: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("Đã chọn \(entries.count) mục").font(.headline)
            let expanded = ExtractionPlan.expandedEntries(all: model.allEntries,
                                                          selectedPaths: Set(entries.map(\.path)))
            Text("\(expanded.filter { !$0.isDirectory }.count) tệp • \(ArchiveInformation.byteString(expanded.reduce(0) { $0 + $1.size }))")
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
            VStack(alignment: .leading, spacing: 14) {
                Label(entry?.name ?? model.archiveName,
                      systemImage: entry?.systemIcon ?? "doc.zipper")
                    .font(.headline)
                    .textSelection(.enabled)
                row("Đường dẫn", entry?.path ?? model.archiveURL?.path ?? "—")
                row("Loại", entry?.kindDescription ?? model.format?.displayName ?? "—")
                if let entry {
                    if !entry.isDirectory {
                        row("Dung lượng", Self.byteString(entry.size))
                        row("Đã nén", entry.compressedSize > 0 ? Self.byteString(entry.compressedSize) : "—")
                        row("Phương pháp nén", entry.compressionName ?? "—")
                        row("CRC32", entry.checksum.map { String(format: "%08X", $0) } ?? "—")
                    } else {
                        let children = ExtractionPlan.expandedEntries(all: model.allEntries,
                                                                     selectedPaths: [entry.path])
                        row("Bên trong", "\(children.filter { !$0.isDirectory }.count) tệp")
                    }
                    row("Ngày sửa", entry.modifiedDate?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                    row("Mã hóa", entry.isEncrypted.map { $0 ? "Có" : "Không" } ?? "Không rõ")
                } else {
                    row("Nội dung", "\(model.folderCount) thư mục • \(model.fileCount) tệp")
                    row("Dung lượng giải nén", Self.byteString(model.totalUncompressed))
                    row("Khả năng sửa", model.format?.isReadOnly == true ? "Chỉ đọc" : "Thêm, xóa và đổi tên tệp trong ZIP")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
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
    var entries: [ArchiveEntry]
    var selectedPaths: Set<String>?
    var onExtract: (ExtractionOptions) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var all = false
    @State private var destination: URL?
    @State private var createFolder = true
    @State private var policy = ExtractionConflictPolicy.ask
    @State private var reveal = true
    @State private var trashSource = false

    private var expanded: [ArchiveEntry] {
        ExtractionPlan.expandedEntries(all: entries, selectedPaths: all ? nil : selectedPaths)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Giải nén \(archiveURL.lastPathComponent)", systemImage: "archivebox")
                .font(.headline)
                .lineLimit(2)
            Form {
                Picker("Phạm vi", selection: $all) {
                    Text("Toàn bộ tệp nén").tag(true)
                    if selectedPaths != nil { Text("Các mục đã chọn").tag(false) }
                }
                Text("\(expanded.filter { !$0.isDirectory }.count) tệp • \(expanded.filter(\.isDirectory).count) thư mục")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Text("Thư mục đích")
                    Spacer()
                    Text(destination?.path ?? "Chưa chọn thư mục")
                        .foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle)
                        .help(destination?.path ?? "")
                    Button("Chọn…") { chooseDestination() }
                        .accessibilityLabel("Chọn thư mục đích")
                }
                Toggle("Tạo thư mục bao ngoài", isOn: $createFolder)
                Picker("Khi trùng tên", selection: $policy) {
                    ForEach(ExtractionConflictPolicy.allCases) { item in Text(item.rawValue).tag(item) }
                }
                Toggle("Mở thư mục kết quả", isOn: $reveal)
                Toggle("Đưa tệp nén gốc vào Thùng rác sau khi giải nén toàn bộ", isOn: $trashSource)
                    .disabled(!all)
                Text(all ? "Tệp gốc chỉ được chuyển vào Thùng rác khi hoàn tất và không có mục bị bỏ qua."
                         : "Giải nén một phần luôn giữ tệp nén gốc.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            HStack {
                Button("Hủy") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Giải nén") {
                    guard let destination else { return }
                    onExtract(ExtractionOptions(selectedPaths: all ? nil : selectedPaths,
                                                destination: destination,
                                                createEnclosingFolder: createFolder,
                                                conflictPolicy: policy,
                                                reveal: reveal,
                                                trashSource: all && trashSource))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(destination == nil || expanded.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            all = selectedPaths == nil
            reveal = UserDefaults.standard.object(forKey: "revealAfterExtract") as? Bool ?? true
            trashSource = UserDefaults.standard.bool(forKey: "deleteSourceAfterExtract")
            if UserDefaults.standard.bool(forKey: "extractBesideArchive") {
                destination = archiveURL.deletingLastPathComponent()
            }
        }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Chọn thư mục đích"
        if panel.runModal() == .OK { destination = panel.url }
    }
}
