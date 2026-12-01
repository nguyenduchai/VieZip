import SwiftUI
import UniformTypeIdentifiers

struct ZipSourceSelection: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct CaseworkHashSheet: View {
    var model: ArchiveModel
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var actual = ""
    @State private var expected = ""
    @State private var message = ""
    @State private var cancellation = WorkCancellation()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("SHA-256 archive nguồn", systemImage: "number").font(.headline)
            Text(model.archiveName).foregroundStyle(.secondary)
            if working { ProgressView("Đang đọc tệp nguồn…") }
            Text(actual.isEmpty ? L10n.text("Chưa tính") : actual)
                .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            TextField("SHA-256 cần đối chiếu (64 ký tự)", text: $expected).textFieldStyle(.roundedBorder)
            HStack {
                Button("Đối chiếu") {
                    do { message = try FileHash.compare(actual: actual, expected: expected) ? "KHỚP — nội dung byte tương ứng với hash đã nhập." : "KHÔNG KHỚP — hãy kiểm tra lại nguồn và hash tham chiếu." }
                    catch { message = error.localizedDescription }
                }.disabled(actual.isEmpty || working)
                Button("Sao chép SHA-256") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(actual, forType: .string)
                }.disabled(actual.isEmpty || working)
                Button("Tính lại", action: calculate).disabled(working)
            }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            Text("Hash đối chiếu nội dung byte; thông tin nguồn gốc và tiếp nhận cần ghi nhận riêng.")
                .font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button(L10n.text(working ? "Hủy tính" : "Đóng")) { if working { cancellation.cancel() } else { dismiss() } }.keyboardShortcut(.cancelAction) }
        }.padding(UI.Space.sheet).frame(width: UI.Sheet.formWidth)
            .onAppear(perform: calculate).interactiveDismissDisabled(working)
    }
    private func calculate() {
        guard let url = model.archiveURL else { return }
        let token = WorkCancellation()
        cancellation = token
        working = true
        model.isLoading = true
        message = ""
        Task {
            defer { working = false; model.isLoading = false }
            do {
                actual = try await Task.detached(priority: .userInitiated) { try FileHash.sha256(url, cancellation: token) }.value
                model.sourceSHA256 = actual
            } catch is CancellationError { actual = ""; message = String(localized: "Đã hủy tính hash.", bundle:L10n.bundle, locale:L10n.locale) }
            catch { actual = ""; message = error.localizedDescription }
        }
    }
}

struct CaseworkExportSheet: View {
    var model: ArchiveModel
    var protectedSources: [URL]
    @Environment(\.dismiss) private var dismiss
    init(model: ArchiveModel, protectedSources: [URL], latestResult: Bool = false) {
        self.model = model
        self.protectedSources = protectedSources
        let p=BrowserPreferences.current
        let last=p.bool("rememberExport") ? UserDefaults.standard.dictionary(forKey:"lastExportChoices") ?? [:] : [:]
        let selected=(last["selected"] as? Bool ?? (p["reportScope"] == "selected")) && !model.selection.isEmpty
        _scope=State(initialValue:latestResult && model.lastOperationReport != nil ? "Kết quả giải nén gần nhất" : selected ? "Các mục đã chọn" : "Toàn bộ danh mục")
        _csv=State(initialValue:last["csv"] as? Bool ?? (p["reportFormat"] == "csv"))
        _sourceHash=State(initialValue:last["sourceHash"] as? Bool ?? p.bool("archiveHash"))
        _outputHashes=State(initialValue:last["outputHashes"] as? Bool ?? p.bool("fileHashes"))
    }

    @State private var scope = "Toàn bộ danh mục"
    @State private var csv = true
    @State private var sourceHash = false
    @State private var outputHashes = false
    @State private var working = false
    @State private var message = ""
    @State private var cancellation = WorkCancellation()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Xuất danh mục / Kết quả thao tác", systemImage: "list.bullet.rectangle").font(.headline)
            Picker("Phạm vi", selection: $scope) {
                Text("Toàn bộ danh mục").tag("Toàn bộ danh mục")
                Text("Các mục đã chọn").tag("Các mục đã chọn")
                if model.lastOperationReport != nil { Text("Kết quả giải nén gần nhất").tag("Kết quả giải nén gần nhất") }
            }
            Picker("Định dạng", selection: $csv) { Text("CSV UTF-8").tag(true); Text("TXT UTF-8").tag(false) }
                .pickerStyle(.segmented)
            Toggle("Tính SHA-256 archive nguồn khi xuất", isOn: $sourceHash)
            Toggle("Tính SHA-256 các tệp đã giải nén", isOn: $outputHashes)
                .disabled(scope != "Kết quả giải nén gần nhất")
            Text("Danh mục giữ cả mục ẩn. Ngày trong archive là metadata của archive. Báo cáo được lưu riêng và luôn dùng tên mới.")
                .font(.caption).foregroundStyle(.secondary)
            if working { ProgressView("Đang chuẩn bị báo cáo…") }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            HStack {
                Button(L10n.text(working ? "Hủy xuất" : "Đóng")) { if working { cancellation.cancel() } else { dismiss() } }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Xuất…", action: export).buttonStyle(.borderedProminent)
                    .disabled(working || (scope == "Các mục đã chọn" && model.selection.isEmpty))
            }
        }.padding(UI.Space.sheet).frame(width: UI.Sheet.formWidth).interactiveDismissDisabled(working)
    }
    private func export() {
        guard let archive = model.archiveURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [csv ? .commaSeparatedText : .plainText]
        if BrowserPreferences.current.bool("rememberExport"),let path=UserDefaults.standard.string(forKey:"lastReportDirectory") { panel.directoryURL=URL(fileURLWithPath:path) }
        else { panel.directoryURL=archive.deletingLastPathComponent() }
        panel.nameFieldStringValue = archive.deletingPathExtension().lastPathComponent + "-danh-muc." + (csv ? "csv" : "txt")
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        // Dựng danh mục ở nền (archive lớn: mở rộng lựa chọn/sắp xếp mất vài giây).
        let previousReport = scope == "Kết quả giải nén gần nhất" ? model.lastOperationReport : nil
        let allEntries = model.allEntries
        let selection = model.selection
        let scopeName = scope
        if BrowserPreferences.current.bool("rememberExport") {
            UserDefaults.standard.set(destination.deletingLastPathComponent().path,forKey:"lastReportDirectory")
            UserDefaults.standard.set(["csv":csv,"selected":scope == "Các mục đã chọn","sourceHash":sourceHash,"outputHashes":outputHashes],forKey:"lastExportChoices")
        }
        let includeSource = sourceHash
        let includeOutputs = outputHashes && scope == "Kết quả giải nén gần nhất"
        let formatCSV = csv
        let protected = protectedSources
        let token = WorkCancellation()
        cancellation = token
        working = true
        model.isLoading = true
        message = ""
        Task {
            defer { working = false; model.isLoading = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    var result: OperationReport
                    if let previousReport { result = previousReport }
                    else {
                        // Danh mục toàn bộ theo thứ tự đường dẫn như Finder (danh mục khi mở giữ thứ tự trong tệp nén).
                        let entries = scopeName == "Các mục đã chọn"
                            ? ExtractionPlan.expandedEntries(all: allEntries, selectedPaths: selection)
                            : allEntries.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                        result = OperationReport(archiveURL: archive, scope: scopeName, outcome: "Danh mục — chưa kiểm tra toàn vẹn",
                                                 items: entries.map { OperationItem(entry: $0, status: "Liệt kê") })
                    }
                    try token.check()
                    if includeSource { result.sourceSHA256 = try FileHash.sha256(archive, cancellation: token) }
                    if includeOutputs { result = try result.hashingOutputs(cancellation: token) }
                    try token.check()
                    try result.write(to: destination, csv: formatCSV, protectedSources: protected)
                }.value
                message = String(localized: "Đã xuất: ", bundle:L10n.bundle, locale:L10n.locale) + destination.path
            } catch is CancellationError { message = String(localized: "Đã hủy xuất báo cáo.", bundle:L10n.bundle, locale:L10n.locale) }
            catch { message = error.localizedDescription }
        }
    }
}

struct CreateZipSheet: View {
    var model: ArchiveModel
    var sources: [URL]
    var protectedSources: [URL]
    var onCreated: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var encrypted = false
    @State private var password = ""
    @State private var confirmation = ""
    @State private var working = false
    @State private var message = ""
    @State private var cancellation = WorkCancellation()
    private var hasAES: Bool { ExternalTool.find("7zz", "7z") != nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Tạo ZIP mới để bàn giao", systemImage: "doc.zipper").font(.headline)
            Text("Đã chọn \(sources.count) tệp/thư mục. Giữ nguyên các nguồn đầu vào.").foregroundStyle(.secondary)
            ScrollView { VStack(alignment: .leading) { ForEach(sources, id: \.self) { Text($0.path).font(.caption).textSelection(.enabled) } } }.frame(maxHeight: 120)
            Toggle("Mật khẩu AES-256", isOn: $encrypted).disabled(!hasAES || working)
            if encrypted {
                SecureField("Mật khẩu", text: $password).textFieldStyle(.roundedBorder)
                SecureField("Nhập lại mật khẩu", text: $confirmation).textFieldStyle(.roundedBorder)
                Text("ZIP AES bảo vệ nội dung; tên tệp vẫn có thể được nhìn thấy. Mật khẩu tạo mới: 1–99 ký tự ASCII (không dấu), số và ký hiệu. Mật khẩu chỉ dùng trong phiên thao tác.").font(.caption).foregroundStyle(.secondary)
            } else if !hasAES { Text("ZIP AES-256 cần công cụ 7zz. Có thể chọn thư mục công cụ trong Cài đặt.").font(.caption).foregroundStyle(.secondary) }
            if working { ProgressView("Đang tạo và kiểm tra ZIP mới…") }
            if !message.isEmpty { Text(message).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Button(L10n.text(working ? "Hủy tạo" : "Hủy")) { if working { cancellation.cancel() } else { dismiss() } }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Chọn nơi lưu và tạo…", action: create).buttonStyle(.borderedProminent)
                    .disabled(working || (encrypted && (password.isEmpty || password != confirmation)))
            }
        }.padding(UI.Space.sheet).frame(width: UI.Sheet.formWidth).interactiveDismissDisabled(working)
    }
    private func create() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = (sources.first?.deletingPathExtension().lastPathComponent ?? "Ho-so") + "-ban-giao.zip"
        panel.directoryURL = sources.first?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let pass = encrypted ? password : nil
        let protected = protectedSources
        let token = WorkCancellation()
        cancellation = token
        working = true
        model.isLoading = true
        message = ""
        Task {
            defer { working = false; model.isLoading = false; password = ""; confirmation = "" }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try ZipCreation.create(items: sources, to: output, password: pass, protectedSources: protected, cancellation: token)
                }.value
                model.isLoading = false
                dismiss()
                onCreated(output)
            } catch is CancellationError { message = String(localized: "Đã hủy tạo ZIP; nguồn được giữ nguyên.", bundle:L10n.bundle, locale:L10n.locale) }
            catch { message = error.localizedDescription }
        }
    }
}
