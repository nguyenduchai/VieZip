import CoreServices
import SwiftUI
import UniformTypeIdentifiers

/// Cài đặt: chỉnh trên bản nháp, bấm Lưu mới áp dụng, Thoát để hủy.
/// Nút Lưu chỉ sáng khi có thay đổi; Mặc định để về gốc.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    // Bản nháp (load từ UserDefaults khi mở, chỉ ghi khi Lưu).
    @State private var dShowPreview = true
    @State private var dFontSize = 12.0
    @State private var dMaxMB = 2.0
    @State private var dBeside = false
    @State private var dReveal = true
    @State private var dToolDir = ""
    @State private var dViewMode = ViewMode.columns.rawValue
    @State private var dHidden = false
    @State private var dWrap = true
    @State private var dImageBG = "auto"
    @State private var dRestore = true
    @State private var dDeleteSrc = false
    @State private var dDblClick = true
    @State private var dThumb = "medium"
    @State private var dThreads = 4
    @State private var showDefaultResult = false
    @State private var defaultResultMessage = ""
    @State private var cleanupMessage = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    settingsSection(icon: "gear", title: "Chung") { generalRows }
                    settingsSection(icon: "eye", title: "Hiển thị") { displayRows }
                    settingsSection(icon: "square.and.arrow.down", title: "Giải nén") { extractRows }
                    settingsSection(icon: "speedometer", title: "Hiệu năng") { performanceRows }
                    settingsSection(icon: "wrench", title: "Công cụ RAR") { toolsRows }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            Divider()
            HStack {
                Button("Mặc định") { resetDefaults() }
                    .buttonStyle(.link)
                    .help("Về toàn bộ giá trị gốc")
                Spacer()
                Button("Thoát") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Lưu") { saveAll(); dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s")
                    .disabled(!isDirty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 520, height: 520)
        .onAppear { loadDrafts() }
        .alert("Đặt app mặc định", isPresented: $showDefaultResult) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(defaultResultMessage)
        }
    }

    private func settingsSection<Content: View>(icon: String, title: String,
                                                @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon)
                .font(.headline)
            content()
        }
    }

    // MARK: - Đọc / ghi / so sánh

    private func loadDrafts() {
        let d = UserDefaults.standard
        dShowPreview = d.object(forKey: "showPreviewDefault") as? Bool ?? true
        dFontSize = d.object(forKey: "textPreviewFontSize") as? Double ?? 12
        dMaxMB = d.object(forKey: "maxTextPreviewMB") as? Double ?? 2
        dBeside = d.bool(forKey: "extractBesideArchive")
        dReveal = d.object(forKey: "revealAfterExtract") as? Bool ?? true
        dToolDir = d.string(forKey: "toolDirOverride") ?? ""
        dViewMode = d.string(forKey: "defaultViewMode") ?? ViewMode.columns.rawValue
        dHidden = d.bool(forKey: "showHiddenFiles")
        dWrap = d.object(forKey: "textWrap") as? Bool ?? true
        dImageBG = d.string(forKey: "imageBackground") ?? "auto"
        dRestore = d.object(forKey: "restoreSession") as? Bool ?? true
        dDeleteSrc = d.bool(forKey: "deleteSourceAfterExtract")
        dDblClick = d.object(forKey: "doubleClickOpensFile") as? Bool ?? true
        dThumb = d.string(forKey: "galleryThumbSize") ?? "medium"
        dThreads = d.object(forKey: "extractThreads") as? Int ?? 4
    }

    private func saveAll() {
        let d = UserDefaults.standard
        d.set(dShowPreview, forKey: "showPreviewDefault")
        d.set(dFontSize, forKey: "textPreviewFontSize")
        d.set(dMaxMB, forKey: "maxTextPreviewMB")
        d.set(dBeside, forKey: "extractBesideArchive")
        d.set(dReveal, forKey: "revealAfterExtract")
        d.set(dToolDir, forKey: "toolDirOverride")
        d.set(dViewMode, forKey: "defaultViewMode")
        d.set(dHidden, forKey: "showHiddenFiles")
        d.set(dWrap, forKey: "textWrap")
        d.set(dImageBG, forKey: "imageBackground")
        d.set(dRestore, forKey: "restoreSession")
        d.set(dDeleteSrc, forKey: "deleteSourceAfterExtract")
        d.set(dDblClick, forKey: "doubleClickOpensFile")
        d.set(dThumb, forKey: "galleryThumbSize")
        d.set(dThreads, forKey: "extractThreads")
    }

    private var isDirty: Bool {
        let d = UserDefaults.standard
        return dShowPreview != (d.object(forKey: "showPreviewDefault") as? Bool ?? true)
            || dFontSize != (d.object(forKey: "textPreviewFontSize") as? Double ?? 12)
            || dMaxMB != (d.object(forKey: "maxTextPreviewMB") as? Double ?? 2)
            || dBeside != d.bool(forKey: "extractBesideArchive")
            || dReveal != (d.object(forKey: "revealAfterExtract") as? Bool ?? true)
            || dToolDir != (d.string(forKey: "toolDirOverride") ?? "")
            || dViewMode != (d.string(forKey: "defaultViewMode") ?? ViewMode.columns.rawValue)
            || dHidden != d.bool(forKey: "showHiddenFiles")
            || dWrap != (d.object(forKey: "textWrap") as? Bool ?? true)
            || dImageBG != (d.string(forKey: "imageBackground") ?? "auto")
            || dRestore != (d.object(forKey: "restoreSession") as? Bool ?? true)
            || dDeleteSrc != d.bool(forKey: "deleteSourceAfterExtract")
            || dDblClick != (d.object(forKey: "doubleClickOpensFile") as? Bool ?? true)
            || dThumb != (d.string(forKey: "galleryThumbSize") ?? "medium")
            || dThreads != (d.object(forKey: "extractThreads") as? Int ?? 4)
    }

    private func resetDefaults() {
        dShowPreview = true
        dFontSize = 12
        dMaxMB = 2
        dBeside = false
        dReveal = true
        dToolDir = ""
        dViewMode = ViewMode.columns.rawValue
        dHidden = false
        dWrap = true
        dImageBG = "auto"
        dRestore = true
        dDeleteSrc = false
        dDblClick = true
        dThumb = "medium"
        dThreads = 4
    }

    // MARK: - Các nhóm

    @ViewBuilder
    private var generalRows: some View {
        SettingRow(
            title: "Xem trước",
            subtitle: "Hiện panel xem trước khi mở archive",
            content: { Toggle("", isOn: $dShowPreview).labelsHidden() }
        )
        SettingRow(
            title: "Cỡ chữ văn bản",
            subtitle: "Áp dụng khi xem trước file text",
            content: {
                HStack(spacing: 8) {
                    Slider(value: $dFontSize, in: 10...18, step: 1)
                    Text("\(Int(dFontSize))pt")
                        .frame(width: 40, alignment: .trailing)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        )
        SettingRow(
            title: "Giới hạn text",
            subtitle: "File lớn hơn mở bằng QuickLook",
            content: {
                HStack(spacing: 8) {
                    Slider(value: $dMaxMB, in: 1...10, step: 1)
                    Text("\(Int(dMaxMB)) MB")
                        .frame(width: 52, alignment: .trailing)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        )
        SettingRow(
            title: "Phiên làm việc",
            subtitle: "Mở lại các archive của lần chạy trước",
            content: { Toggle("", isOn: $dRestore).labelsHidden() }
        )
        SettingRow(
            title: "Double-click",
            subtitle: "Tắt: chỉ chọn + xem trước (mở bằng Enter)",
            content: { Toggle("", isOn: $dDblClick).labelsHidden() }
        )
        SettingRow(
            title: "App mặc định",
            subtitle: "Mở ZIP/RAR/7Z/TAR bằng ZipBrowser",
            content: { Button("Đặt…") { setDefaultApp() } }
        )
    }

    @ViewBuilder
    private var displayRows: some View {
        SettingRow(
            title: "Chế độ xem",
            subtitle: "Áp dụng cho tab mới mở",
            content: {
                Picker("", selection: $dViewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        )
        SettingRow(
            title: "File ẩn",
            subtitle: "Hiện file tên bắt đầu bằng dấu chấm",
            content: { Toggle("", isOn: $dHidden).labelsHidden() }
        )
        SettingRow(
            title: "Xuống dòng",
            subtitle: "Tự động xuống dòng khi xem văn bản",
            content: { Toggle("", isOn: $dWrap).labelsHidden() }
        )
        SettingRow(
            title: "Nền xem ảnh",
            content: {
                Picker("", selection: $dImageBG) {
                    Text("Tự động").tag("auto")
                    Text("Trắng").tag("white")
                    Text("Đen").tag("black")
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        )
        SettingRow(
            title: "Thumbnail lưới",
            subtitle: "Cỡ ô xem ở chế độ Lưới",
            content: {
                Picker("", selection: $dThumb) {
                    Text("Nhỏ").tag("small")
                    Text("Vừa").tag("medium")
                    Text("Lớn").tag("large")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
        )
    }

    @ViewBuilder
    private var extractRows: some View {
        SettingRow(
            title: "Vị trí giải nén",
            subtitle: "Bật: thư mục cùng tên cạnh file. Tắt: hỏi mỗi lần",
            content: { Toggle("", isOn: $dBeside).labelsHidden() }
        )
        SettingRow(
            title: "Hiện kết quả",
            subtitle: "Mở thư mục kết quả trong Finder sau khi xong",
            content: { Toggle("", isOn: $dReveal).labelsHidden() }
        )
        SettingRow(
            title: "Xóa file gốc",
            subtitle: "Xóa archive sau khi giải nén thành công (chỉ trong app)",
            content: { Toggle("", isOn: $dDeleteSrc).labelsHidden() }
        )
    }

    @ViewBuilder
    private var performanceRows: some View {
        SettingRow(
            title: "Luồng giải nén",
            subtitle: "ZIP nhiều file nhỏ nhanh hơn. RAR/7Z/TAR luôn tuần tự",
            content: {
                Stepper("\(dThreads)", value: $dThreads, in: 1...8)
                    .monospacedDigit()
            }
        )
        SettingRow(
            title: "Bộ nhớ tạm",
            subtitle: "Tự dọn file quá 7 ngày, tối đa 2GB",
            content: { Button("Dọn ngay") { cleanupTemp() } }
        )
        SettingRow(
            title: "Cache thumbnail",
            subtitle: "Ảnh xem trước ở chế độ Lưới (tối đa ~500MB)",
            content: { Button("Xóa cache") { clearThumbs() } }
        )
        if !cleanupMessage.isEmpty {
            Text(cleanupMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var toolsRows: some View {
        Text("Đọc file .rar cần `lsar` và `unar`. App tự tìm trong /opt/homebrew, /usr/local và PATH.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        ToolStatusRow(name: "lsar", path: ExternalTool.find("lsar")?.path)
        ToolStatusRow(name: "unar", path: ExternalTool.find("unar")?.path)
        SettingRow(
            title: "Thư mục công cụ",
            subtitle: "Để trống = tự động tìm (vd /opt/homebrew/bin)",
            content: { Button("Chọn…") { chooseToolDir() } }
        )
        if !dToolDir.isEmpty {
            HStack {
                Text(dToolDir)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Xóa") { dToolDir = "" }
                    .buttonStyle(.link)
            }
        }
        HStack {
            Spacer()
            Button("Sao chép lệnh cài đặt") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("brew install unar", forType: .string)
            }
            .help("Sao chép: brew install unar")
        }
    }

    // MARK: - Actions

    private func cleanupTemp() {
        Task.detached(priority: .background) {
            TempJanitor.cleanup()
            await MainActor.run { cleanupMessage = "Đã dọn bộ nhớ tạm." }
        }
    }

    private func clearThumbs() {
        let freed = ThumbDiskCache.clearAll()
        cleanupMessage = freed > 0
            ? "Đã xóa cache thumbnail (\(ByteCountFormatter.string(fromByteCount: freed, countStyle: .file)))."
            : "Cache thumbnail đang trống."
    }

    private func chooseToolDir() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            dToolDir = url.path
        }
    }

    /// Gán ZipBrowser làm app mặc định mở các loại archive.
    private func setDefaultApp() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.example.ZipBrowser"
        let types = [
            "public.zip-archive",
            "public.tar-archive",
            UTType(filenameExtension: "rar")?.identifier,
            UTType(filenameExtension: "7z")?.identifier,
            UTType(filenameExtension: "tgz")?.identifier,
            UTType(filenameExtension: "gz")?.identifier,
        ].compactMap { $0 }
        var failed: [String] = []
        for type in types {
            let status = LSSetDefaultRoleHandlerForContentType(
                type as CFString, .viewer, bundleID as CFString)
            if status != noErr { failed.append(type) }
        }
        if failed.isEmpty {
            defaultResultMessage = "Đã đặt ZipBrowser làm app mặc định cho ZIP, RAR, 7Z và TAR."
        } else {
            defaultResultMessage = "Không đặt được cho: \(failed.joined(separator: ", ")).\nBạn có thể đặt thủ công: chuột phải file → Get Info → Open with → Change All."
        }
        showDefaultResult = true
    }
}

// MARK: - Hàng cài đặt chuẩn: label trái, control phải thẳng hàng

private struct SettingRow<Content: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            content()
                .frame(minWidth: 150, maxWidth: 200, alignment: .trailing)
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct ToolStatusRow: View {
    var name: String
    var path: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: path == nil ? "xmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(path == nil ? .red : .green)
            Text(name)
                .monospaced()
                .frame(width: 44, alignment: .leading)
            Text(path ?? "không tìm thấy — chạy: brew install unar")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        Divider()
    }
}
