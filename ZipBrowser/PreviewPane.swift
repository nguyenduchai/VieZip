import AppKit
import ImageIO
import PDFKit
import Quartz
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
        VStack(spacing: 0) {
            if let entry {
                PreviewHeader(entry: entry)
                Divider()
                PreviewBody(model: model, entry: entry)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
}

private struct PreviewHeader: View {
    var entry: ArchiveEntry

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.systemIcon)
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(metaLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var metaLine: String {
        var parts = [entry.kindDescription]
        if !entry.isDirectory {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
        }
        if let d = entry.modifiedDate {
            parts.append(d.formatted(date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: "  •  ")
    }
}

private struct PreviewBody: View {
    var model: ArchiveModel
    var entry: ArchiveEntry

    @AppStorage("textPreviewFontSize") private var baseFontSize = 12.0
    @AppStorage("maxTextPreviewMB") private var maxTextPreviewMB = 2.0

    @State private var localURL: URL?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var textContent: String?
    @State private var previewImage: NSImage?
    @State private var pdfURL: URL?
    @State private var officeHTML: String?
    @State private var fontDelta = 0.0
    @State private var zoom = 1.0
    @State private var pinchBase = 1.0
    @State private var pdfHolder = PDFHolder()
    @State private var webHolder = WebHolder()
    @State private var officeFontSize = 15.0

    private var fontSize: Double { min(32, max(8, baseFontSize + fontDelta)) }

    private var isOfficeDoc: Bool {
        ["doc", "docx", "rtf", "odt"].contains(entry.fileExtension)
    }

    var body: some View {
        VStack(spacing: 0) {
            zoomBar
            Group {
                if entry.isDirectory {
                    DirectoryPreview(model: model, entry: entry)
                } else if isLoading {
                    ProgressView("Đang giải nén để xem trước…")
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
                    PDFPreview(url: pdfURL, holder: pdfHolder)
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
        }
        .task(id: "\(entry.id)#\(model.previewEpoch)") {
            await load()
        }
    }

    // MARK: - Zoom controls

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
            .padding(.vertical, 4)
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
            .padding(.vertical, 4)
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
            .padding(.vertical, 4)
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
            .padding(.vertical, 4)
        }
    }

    private func clampZoom(_ value: Double) -> Double {
        min(8, max(0.1, value))
    }

    /// Thumbnail qua ImageIO: không decode full ảnh vào RAM.
    private static func downsampledImage(at url: URL, maxPixel: CGFloat) -> NSImage? {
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

    @ViewBuilder
    private func textView(_ text: String) -> some View {
        let wrap = UserDefaults.standard.object(forKey: "textWrap") as? Bool ?? true
        let content = Text(text)
            .font(.system(size: fontSize, design: .monospaced))
            .textSelection(.enabled)
            .padding(8)
        if wrap {
            ScrollView {
                content.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ScrollView([.horizontal, .vertical]) {
                content.fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    // MARK: - Load

    @MainActor
    private func load() async {
        localURL = nil
        loadError = nil
        textContent = nil
        previewImage = nil
        pdfURL = nil
        officeHTML = nil
        fontDelta = 0
        zoom = 1
        pinchBase = 1
        officeFontSize = 15
        guard !entry.isDirectory else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            guard let reader = model.readerSnapshot() else {
                throw ArchiveReaderError.openFailed("Chưa mở archive.")
            }
            let staging = try model.newStagingDir()
            defer { model.discardStaging(staging) }
            let produced = try await Task.detached(priority: .userInitiated) {
                try reader.extract(entry: entry, to: staging)
            }.value
            let url = try model.commitStaging(produced, for: entry)
            let maxInline = UInt64(maxTextPreviewMB * 1024 * 1024)
            if entry.isPreviewableAsImage {
                // Ảnh nhỏ: load full để zoom nét. Ảnh lớn: thumbnail ImageIO (nhẹ RAM).
                if entry.size <= 32 * 1024 * 1024,
                   let img = NSImage(contentsOf: url) {
                    previewImage = img
                } else if let img = Self.downsampledImage(at: url, maxPixel: 4096) {
                    previewImage = img
                } else if let img = NSImage(contentsOf: url) {
                    previewImage = img
                }
            } else if entry.fileExtension == "pdf",
                      PDFDocument(url: url) != nil {
                pdfURL = url
            } else if isOfficeDoc,
                      entry.size <= maxInline,
                      let html = await officeHTML(for: url) {
                officeHTML = html
            } else if entry.isPreviewableAsText,
                      entry.size <= maxInline,
                      let text = try? String(contentsOf: url, encoding: .utf8) {
                textContent = text
            } else {
                localURL = url
            }
            if previewImage != nil {
                preloadNeighbors(of: entry)
            }
        } catch {
            if let e = error as? ArchiveReaderError, case .authRequired = e {
                model.flagAuth()
                loadError = "Archive này cần mật khẩu để mở."
            } else {
                loadError = error.localizedDescription
            }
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
        guard !targets.isEmpty, let reader = model.readerSnapshot() else { return }
        Task.detached(priority: .background) {
            for t in targets {
                do {
                    let staging = try await MainActor.run { try model.newStagingDir() }
                    do {
                        let produced = try reader.extract(entry: t, to: staging)
                        _ = try await MainActor.run { try model.commitStaging(produced, for: t) }
                    } catch {}
                    await MainActor.run { model.discardStaging(staging) }
                } catch {}
            }
        }
    }

    /// Chuyển Word/RTF sang HTML full-width bằng textutil (có sẵn trên macOS).
    private func officeHTML(for url: URL) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
            process.arguments = ["-stdout", "-convert", "html", "-encoding", "UTF-8", url.path]
            let pipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = pipe
            process.standardError = errPipe
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return nil
            }
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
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

private struct DirectoryPreview: View {
    var model: ArchiveModel
    var entry: ArchiveEntry

    var body: some View {
        let kids = model.children(of: entry.path)
        let files = kids.filter { !$0.isDirectory }.count
        let dirs = kids.filter { $0.isDirectory }.count
        VStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(.system(size: 48))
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
    var url: URL?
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
        if let url, view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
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
