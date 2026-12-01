import AppKit
import ImageIO
import PDFKit
import Quartz
import QuickLookThumbnailing
import SwiftUI
import WebKit

/// Panel preview bên phải:
/// - ảnh: render trực tiếp + zoom.
/// - văn bản: render trực tiếp + cỡ chữ.
/// - PDF: PDFKit tự fit ngang.
/// - Word (doc/docx/rtf/odt): textutil chuyển HTML, hiển thị full-width.
/// - còn lại: QuickLook.
struct PreviewPane: View {
    var model: ArchiveModel
    var entry: ArchiveEntry?

    var body: some View {
        if let entry {
            PreviewBody(model: model, entry: entry)
        } else {
            ContentUnavailableView(
                "Không có gì để xem trước",
                systemImage: "eye.slash",
                description: Text("Chọn một file trong danh sách")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PreviewBody: View {
    var model: ArchiveModel
    var entry: ArchiveEntry

    /// Cùng mặc định với Cài đặt ("Cỡ chữ xem trước" = 13 pt).
    @AppStorage("textPreviewFontSize") private var baseFontSize = 13.0
    @AppStorage("maxTextPreviewMB") private var maxTextPreviewMB = 2.0

    @State private var localURL: URL?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var textContent: String?
    @State private var previewImage: NSImage?
    @State private var pdfURL: URL?
    @State private var pdfDocument: PDFDocument?
    /// Ảnh đang hiện là bản giảm độ phân giải; bản gốc chỉ tải khi phóng to cần thêm điểm ảnh.
    @State private var reducedImage: (url: URL, pixelWidth: Int, fullSize: Bool)?
    @State private var officeHTML: String?
    @State private var fontDelta = 0.0
    @State private var zoom = 1.0
    @State private var pinchBase = 1.0
    @State private var pdfHolder = PDFHolder()
    @State private var webHolder = WebHolder()
    @State private var officeFontSize = 15.0
    /// Người dùng đã đồng ý giải nén tệp lớn để xem trước.
    @State private var allowLarge = false
    @State private var needsConfirmation = false
    /// Người dùng đã hủy lượt giải nén đang chạy để xem trước.
    @State private var userCancelled = false
    /// Lần tải hiện hành; lần tải cũ bị hủy không được tắt trạng thái của lần mới.
    @State private var loadToken = UUID()

    /// Trên ngưỡng này, xem trước phải bấm nút (tránh giải nén cả GB chỉ vì chọn hàng).
    static let autoPreviewLimit: UInt64 = 64 * 1024 * 1024

    private var fontSize: Double { min(32, max(8, baseFontSize + fontDelta)) }

    private var isOfficeDoc: Bool {
        ["doc", "docx", "rtf", "odt"].contains(entry.fileExtension)
    }

    /// Bố cục giống hệt thẻ Thông tin: đầu mục (biểu tượng, tên, loại • dung lượng • ngày) chiếm cả hàng,
    /// nội dung trong một thẻ bo góc; nút cỡ chữ/thu phóng nổi ở góc dưới phải của thẻ (không chèn vào đầu mục).
    var body: some View {
        VStack(alignment: .leading, spacing: UI.Space.s) {
            EntryHeader(entry: entry)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, UI.Space.pane)
                .padding(.top, UI.Space.pane)
            Group {
                if entry.isDirectory {
                    DirectoryPreview(model: model, entry: entry)
                } else if needsConfirmation {
                    largeFilePrompt
                } else if isLoading {
                    VStack(spacing: UI.Space.s) {
                        ProgressView("Đang giải nén để xem trước…")
                        // Tệp lớn: cho phép dừng giữa chừng (engine dừng khi task bị hủy).
                        if entry.size > 8 * 1024 * 1024 {
                            Button("Hủy") { userCancelled = true }
                        }
                    }
                } else if let message = loadError {
                    ContentUnavailableView(
                        "Không xem trước được",
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                } else if let img = previewImage {
                    imageView(img)
                } else if let text = textContent {
                    textView(text)
                } else if pdfURL != nil {
                    PDFPreview(document: pdfDocument, holder: pdfHolder)
                } else if let html = officeHTML {
                    OfficeWebView(html: html, holder: webHolder)
                } else if let url = localURL {
                    QuickLookView(url: url)
                } else {
                    ContentUnavailableView(
                        "Không xem trước được",
                        systemImage: "doc",
                        description: Text("Định dạng này chưa được hỗ trợ preview")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inspectorCard()
            .overlay(alignment: .bottomTrailing) {
                if hasZoomControls {
                    zoomBar
                        .padding(.horizontal, UI.Space.s)
                        .padding(.vertical, UI.Space.xs)
                        .glassEffect(.regular, in: .capsule)
                        .padding(UI.Space.s)
                }
            }
            .padding([.horizontal, .bottom], UI.Space.pane)
        }
        .task(id: "\(entry.id)#\(model.previewEpoch)#\(allowLarge)#\(userCancelled)") {
            await load()
        }
        .onChange(of: zoom) { _, value in loadFullResolutionIfNeeded(zoom: value) }
        .onChange(of: entry.id) { _, _ in allowLarge = false; userCancelled = false }
    }

    private var largeFilePrompt: some View {
        VStack(spacing: UI.Space.s) {
            Image(systemName: "doc.badge.ellipsis")
                .font(UI.Typeface.previewPromptIcon)
                .foregroundStyle(.secondary)
            Text(L10n.format("Tệp lớn (%@). Xem trước cần giải nén toàn bộ tệp.",
                             ByteCountFormatter.string(fromByteCount: Int64(clamping: entry.size), countStyle: .file)))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Xem trước") { allowLarge = true; userCancelled = false }
                .buttonStyle(.bordered)
        }
        .padding()
    }

    // MARK: - Zoom controls

    private var hasZoomControls: Bool {
        previewImage != nil || textContent != nil || officeHTML != nil || pdfURL != nil
    }

    @ViewBuilder
    private var zoomBar: some View {
        if previewImage != nil {
            HStack(spacing: 2) {
                Button { zoom = clampZoom(zoom - 0.25) } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .help("Thu nhỏ")
                Button { zoom = 1 } label: {
                    Text("\(Int(zoom * 100))%")
                        .frame(minWidth: 48)
                        .monospacedDigit()
                }
                .help("Về 100%")
                Button { zoom = clampZoom(zoom + 0.25) } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .help("Phóng to")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        } else if textContent != nil {
            HStack(spacing: 2) {
                Button { fontDelta -= 1 } label: { Image(systemName: "textformat.size.smaller") }
                    .help("Chữ nhỏ hơn")
                    .disabled(fontSize <= 8)
                Text("\(Int(fontSize))pt")
                    .frame(minWidth: 44)
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button { fontDelta += 1 } label: { Image(systemName: "textformat.size.larger") }
                    .help("Chữ lớn hơn")
                    .disabled(fontSize >= 32)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        } else if officeHTML != nil {
            HStack(spacing: 2) {
                Button { setOfficeFont(officeFontSize - 1) } label: {
                    Image(systemName: "textformat.size.smaller")
                }
                .help("Chữ nhỏ hơn")
                Text("\(Int(officeFontSize))pt")
                    .frame(minWidth: 44)
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button { setOfficeFont(officeFontSize + 1) } label: {
                    Image(systemName: "textformat.size.larger")
                }
                .help("Chữ lớn hơn")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        } else if pdfURL != nil {
            HStack(spacing: 2) {
                Button { pdfHolder.view?.zoomOut(nil) } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .help("Thu nhỏ")
                Button { pdfHolder.view?.scaleFactor = pdfHolder.view?.scaleFactorForSizeToFit ?? 1 } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help("Vừa trang")
                Button { pdfHolder.view?.zoomIn(nil) } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .help("Phóng to")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
    }

    private func clampZoom(_ value: Double) -> Double {
        min(8, max(0.1, value))
    }

    /// Thumbnail qua ImageIO: không decode full ảnh vào RAM.
    nonisolated private static func downsampledImage(at url: URL, maxPixel: CGFloat) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// Đổi cỡ chữ Word trực tiếp bằng JS (giữ nguyên vị trí cuộn).
    private func setOfficeFont(_ size: Double) {
        let clamped = min(28, max(10, size))
        officeFontSize = clamped
        webHolder.view?.evaluateJavaScript(
            "document.body.style.fontSize='\(Int(clamped))px'"
        )
    }

    // MARK: - Content views

    private func imageView(_ img: NSImage) -> some View {
        GeometryReader { geo in
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: img)
                    .resizable()
                    .frame(
                        width: max(1, img.size.width * zoom),
                        height: max(1, img.size.height * zoom)
                    )
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
            .background(imageBG)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        zoom = clampZoom(pinchBase * value.magnification)
                    }
                    .onEnded { _ in
                        pinchBase = zoom
                    }
            )
            .onTapGesture(count: 2) {
                let fit = fitScale(for: img, in: geo.size)
                zoom = abs(zoom - fit) < 0.01 ? 1 : fit
                pinchBase = zoom
            }
        }
    }

    private var imageBG: Color {
        switch UserDefaults.standard.string(forKey: "imageBackground") {
        case "white": return .white
        case "black": return .black
        default: return Color(nsColor: .textBackgroundColor)
        }
    }

    private func fitScale(for img: NSImage, in size: CGSize) -> Double {
        guard img.size.width > 0, img.size.height > 0,
              size.width > 0, size.height > 0 else { return 1 }
        return clampZoom(min(size.width / img.size.width, size.height / img.size.height))
    }

    /// Văn bản dài hiển thị bằng NSTextView: SwiftUI Text dựng cả chuỗi vài MB rất chậm.
    private func textView(_ text: String) -> some View {
        PlainTextView(text: text, fontSize: fontSize,
                      wrap: UserDefaults.standard.object(forKey: "textWrap") as? Bool ?? true)
    }

    // MARK: - Load

    @MainActor
    private func load() async {
        localURL = nil
        loadError = nil
        textContent = nil
        previewImage = nil
        pdfURL = nil
        pdfDocument = nil
        reducedImage = nil
        officeHTML = nil
        fontDelta = 0
        zoom = 1
        pinchBase = 1
        officeFontSize = 15
        needsConfirmation = false
        let token = UUID()
        loadToken = token
        guard !entry.isDirectory else { return }
        if userCancelled || (entry.size > Self.autoPreviewLimit && !allowLarge) {
            needsConfirmation = true
            return
        }
        isLoading = true
        defer { if loadToken == token { isLoading = false } }
        do {
            // Dùng tệp đã giải nén nếu có; đổi lựa chọn thì task bị hủy và engine dừng.
            let url = try await model.extractedURLAsync(for: entry)
            guard loadToken == token, !Task.isCancelled else { return }
            if let archive = model.archiveURL, model.selection == [entry.id] {
                ResumeThumbnail.capture(archive: archive, entryPath: entry.path, file: url)
            }
            let entry = self.entry
            let maxInline = UInt64(maxTextPreviewMB * 1024 * 1024)
            enum Loaded { case image(NSImage?, reducedPixelWidth: Int?), pdf(PDFDocument), office(String), text(String), other }
            var loaded = Loaded.other
            if entry.isPreviewableAsImage {
                // Giải mã ở nền. Ảnh lớn hiện bản tối đa 2048 điểm ảnh với đúng kích thước logic của bản gốc
                // (100% không đổi); bản gốc chỉ được giải mã khi phóng to cần thêm điểm ảnh.
                let decoded = await Task.detached(priority: .userInitiated) { () -> (NSImage?, Int?) in
                    if entry.size <= 32 * 1024 * 1024, let img = NSImage(contentsOf: url) {
                        if let reduced = Self.reducedImage(at: url, logicalSize: img.size, maxPixel: 2048) {
                            return (reduced.image, reduced.pixelWidth)
                        }
                        _ = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
                        return (img, nil)
                    }
                    return (Self.downsampledImage(at: url, maxPixel: 4096) ?? NSImage(contentsOf: url), nil)
                }.value
                loaded = .image(decoded.0, reducedPixelWidth: decoded.1)
            } else if entry.fileExtension == "pdf",
                      let document = await Task.detached(priority: .userInitiated, operation: { PDFDocument(url: url) }).value {
                // Mở một lần ở nền rồi giao luôn cho PDFView (không phân tích lại trên luồng giao diện).
                loaded = .pdf(document)
            } else if isOfficeDoc, entry.size <= maxInline, let html = await officeHTML(for: url) {
                loaded = .office(html)
            } else if entry.isPreviewableAsText, entry.size <= maxInline,
                      let text = await Task.detached(priority: .userInitiated, operation: { Self.readText(url) }).value {
                loaded = .text(text)
            }
            // Chỉ lần tải mới nhất được ghi kết quả.
            guard loadToken == token, !Task.isCancelled else { return }
            switch loaded {
            case .image(let image, let reducedWidth):
                previewImage = image
                reducedImage = reducedWidth.map { (url, $0, entry.size <= 32 * 1024 * 1024) }
            case .pdf(let document): pdfDocument = document; pdfURL = url
            case .office(let html): officeHTML = html
            case .text(let text): textContent = text
            case .other: localURL = url
            }
            if previewImage != nil {
                preloadNeighbors(of: entry)
            }
        } catch is CancellationError {
            // Đã chọn mục khác.
        } catch {
            guard loadToken == token else { return }
            if let e = error as? ArchiveReaderError, case .authRequired = e {
                model.flagAuth()
                loadError = L10n.text("Archive này cần mật khẩu để mở.")
            } else {
                loadError = error.localizedDescription
            }
        }
    }

    /// UTF-8, mã có BOM, rồi Windows-1258 cho văn bản tiếng Việt cũ (dùng chung với tìm trong nội dung).
    nonisolated private static func readText(_ url: URL) -> String? {
        (try? String(contentsOf: url, encoding: .utf8)) ?? TextDecoding.read(url)
    }

    /// Ảnh lớn hơn `maxPixel`: bản giảm độ phân giải mang kích thước logic của bản gốc (nil nếu không cần giảm).
    nonisolated private static func reducedImage(at url: URL, logicalSize: NSSize, maxPixel: Int) -> (image: NSImage, pixelWidth: Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) > maxPixel else { return nil }
        let options: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options) else { return nil }
        // Kích thước logic theo NSImage của bản gốc; nếu hướng EXIF xoay ảnh thì đổi chiều cho khớp bản thu nhỏ.
        var size = logicalSize
        if (cg.width > cg.height) != (size.width > size.height), size.width != size.height {
            size = NSSize(width: size.height, height: size.width)
        }
        return (NSImage(cgImage: cg, size: size), cg.width)
    }

    /// Phóng to vượt mật độ của bản giảm: tải bản gốc ở nền một lần (giữ nguyên kích thước logic).
    private func loadFullResolutionIfNeeded(zoom: Double) {
        guard let reduced = reducedImage, let image = previewImage else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard image.size.width * zoom * scale > Double(reduced.pixelWidth) * 1.05 else { return }
        reducedImage = nil
        let entryID = entry.id
        Task {
            let full = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                if reduced.fullSize, let img = NSImage(contentsOf: reduced.url) {
                    _ = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    return img
                }
                return Self.downsampledImage(at: reduced.url, maxPixel: 4096)
            }.value
            guard entry.id == entryID, previewImage != nil,
                  let cg = full?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            previewImage = NSImage(cgImage: cg, size: image.size)
        }
    }

    /// Tải sẵn ảnh trước/sau trong cùng thư mục (nền, ưu tiên thấp) để lướt không chờ.
    private func preloadNeighbors(of entry: ArchiveEntry) {
        guard entry.isPreviewableAsImage else { return }
        let images = model.children(of: entry.parentPath).filter { $0.isPreviewableAsImage }
        guard let idx = images.firstIndex(where: { $0.id == entry.id }) else { return }
        var targets: [ArchiveEntry] = []
        if idx > 0 { targets.append(images[idx - 1]) }
        if idx + 1 < images.count { targets.append(images[idx + 1]) }
        targets = targets.filter { $0.size <= 8 * 1024 * 1024 }
        let model = self.model
        Task(priority: .background) { @MainActor in
            for target in targets { _ = try? await model.extractedURLAsync(for: target) }
        }
    }

    /// Chuyển Word/RTF sang HTML full-width bằng textutil (có sẵn trên macOS).
    private func officeHTML(for url: URL) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
            process.arguments = ["-stdout", "-convert", "html", "-encoding", "UTF-8", url.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            // stderr không được đọc: bỏ đi để textutil không bị chặn khi ghi cảnh báo.
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                return nil
            }
            // Đọc hết stdout TRƯỚC khi chờ: HTML lớn hơn bộ đệm pipe (~64 KB) sẽ làm
            // textutil chặn khi ghi, còn ứng dụng chặn khi chờ — treo vĩnh viễn.
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            guard var html = String(data: data, encoding: .utf8),
                  !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            // Ép full-width + cỡ chữ mặc định (zoom sau đổi bằng JS, giữ vị trí cuộn).
            let override = """
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <style>body{font-size:15px !important;line-height:1.55 !important;margin:14px 18px !important;}table{max-width:100% !important;}img{max-width:100% !important;height:auto !important;}</style>
            """
            if let headRange = html.range(of: "<head>") {
                html.insert(contentsOf: override, at: headRange.upperBound)
            } else {
                html = "<head>\(override)</head>" + html
            }
            return html
        }.value
    }
}

/// NSTextView chỉ đọc, chọn được chữ; dựng lại chỉ khi nội dung/cỡ chữ/xuống dòng đổi.
private struct PlainTextView: NSViewRepresentable {
    var text: String
    var fontSize: Double
    var wrap: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.textContainerInset = NSSize(width: 8, height: 8)
            view.drawsBackground = false
        }
        scroll.drawsBackground = false
        apply(to: scroll, context: context, force: true)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        apply(to: scroll, context: context, force: false)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var text: String?; var fontSize = 0.0; var wrap: Bool? }

    private func apply(to scroll: NSScrollView, context: Context, force: Bool) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let state = context.coordinator
        if force || state.wrap != wrap {
            state.wrap = wrap
            let container = view.textContainer
            container?.widthTracksTextView = wrap
            container?.containerSize = NSSize(width: wrap ? scroll.contentSize.width : CGFloat.greatestFiniteMagnitude,
                                              height: CGFloat.greatestFiniteMagnitude)
            view.isHorizontallyResizable = !wrap
            view.autoresizingMask = wrap ? [.width] : []
            view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
        if force || state.fontSize != fontSize {
            state.fontSize = fontSize
            view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        if force || state.text != text {
            state.text = text
            view.string = text
            view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            view.textColor = .labelColor
            view.scrollToBeginningOfDocument(nil)
        }
    }
}

private struct DirectoryPreview: View {
    var model: ArchiveModel
    var entry: ArchiveEntry

    var body: some View {
        let kids = model.children(of: entry.path)
        let files = kids.filter { !$0.isDirectory }.count
        let dirs = kids.filter { $0.isDirectory }.count
        VStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(UI.Typeface.directoryIcon)
                .foregroundStyle(.secondary)
            Text("\(dirs) thư mục, \(files) file")
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

// MARK: - PDF (PDFKit, tự fit ngang)

private final class PDFHolder {
    var view: PDFView?
}

private struct PDFPreview: NSViewRepresentable {
    var document: PDFDocument?
    var holder: PDFHolder

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        holder.view = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if let document, view.document !== document {
            view.document = document
        }
    }
}

// MARK: - Word/RTF (WKWebView, HTML full-width)

private final class WebHolder {
    var view: WKWebView?
}

private struct OfficeWebView: NSViewRepresentable {
    var html: String
    var holder: WebHolder

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView()
        holder.view = view
        context.coordinator.lastHTML = html
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            view.loadHTMLString(html, baseURL: nil)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastHTML = ""
    }
}

// MARK: - QuickLook (fallback cho mọi định dạng còn lại)

private struct QuickLookView: NSViewRepresentable {
    var url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        let current = (view.previewItem as? NSURL) as URL?
        if current != url {
            view.previewItem = url as NSURL
        }
    }
}

/// Ảnh thu nhỏ của tệp đang xem cho thẻ "Tiếp tục duyệt" ở màn hình bắt đầu (như trang đang đọc của PDF).
enum ResumeThumbnail {
    @MainActor static func capture(archive: URL, entryPath: String, file: URL) {
        guard BrowserPreferences.current.bool("recordRecent") else { return }
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: 260, height: 260),
                                                   scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            guard let image = representation?.cgImage else { return }
            DispatchQueue.main.async {
                ArchiveResumeStore.storeThumbnail(image, archive: archive, entryPath: entryPath)
            }
        }
    }
}
