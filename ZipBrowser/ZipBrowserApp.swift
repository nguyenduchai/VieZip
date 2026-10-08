import AppKit
import SwiftUI

@main
struct ZipBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        if UserDefaults.standard.integer(forKey: "browserLayoutRevision") < 1 {
            UserDefaults.standard.set("Danh sách", forKey: "defaultViewMode")
            UserDefaults.standard.set(1, forKey: "browserLayoutRevision")
        }
        UserDefaults.standard.register(defaults: [
            "revealAfterExtract": true,
            "extractBesideArchive": false,
            "showPreviewDefault": true,
            "maxTextPreviewMB": 2.0,
            "textPreviewFontSize": 12.0,
            "toolDirOverride": "",
            "defaultViewMode": "Danh sách",
            "showHiddenFiles": false,
            "textWrap": true,
            "imageBackground": "auto",
            "restoreSession": true,
            "deleteSourceAfterExtract": false,
            "doubleClickOpensFile": true,
            "galleryThumbSize": "medium",
            "extractThreads": 4,
        ])
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1000, minHeight: 600)
        }
        .defaultSize(width: 1240, height: 760)
        Settings {
            SettingsView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    /// URL chờ mở khi app khởi động lạnh (openFiles đến trước khi UI sẵn sàng).
    static var pendingURLs: [URL] = []

    static func debugMark(_ text: String) {
        let line = "\(Date()): \(text)\n"
        let url = URL(fileURLWithPath: "/tmp/zb-open.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8) ?? Data())
            try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Đăng ký Finder Service (menu chuột phải) ngay, không cần đăng nhập lại.
        NSApp.servicesProvider = QuickExtractServiceProvider()
        NSUpdateDynamicServices()
        NSLog("[ZipBrowser] launched, services registered")
        Self.debugMark("launched")
        // Dọn bộ nhớ tạm cũ dưới nền (không block khởi động).
        Task.detached(priority: .background) {
            TempJanitor.cleanup()
        }
    }

    /// Mở file từ Finder (double-click khi đã gán mặc định) hoặc từ Service khác.
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames
            .map { URL(fileURLWithPath: $0) }
            .filter { ArchiveFormat(url: $0) != nil }
        NSLog("[ZipBrowser] openFiles: \(urls.map(\.lastPathComponent))")
        Self.debugMark("openFiles: \(filenames)")
        if !urls.isEmpty {
            Self.pendingURLs.append(contentsOf: urls)
            NotificationCenter.default.post(name: .openArchiveURLs, object: urls)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

/// Xử lý Finder Service "Giải nén nhanh với ZipBrowser" (menu chuột phải > Services).
final class QuickExtractServiceProvider: NSObject {
    @objc func quickExtractFiles(_ pboard: NSPasteboard, userData: String, error: NSErrorPointer) {
        NSLog("[ZipBrowser] quickExtract service invoked")
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            setError(error, "Không đọc được danh sách file.")
            return
        }
        let archives = urls.filter { ArchiveFormat(url: $0) != nil }
        guard !archives.isEmpty else {
            setError(error, "Hãy chọn ít nhất một file .zip hoặc .rar.")
            return
        }
        // Chạy nền để không treo menu Services.
        DispatchQueue.global(qos: .userInitiated).async {
            var outputs: [URL] = []
            var firstError: Error?
            for archive in archives {
                do {
                    outputs.append(try QuickExtractor.extract(archive: archive))
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
            DispatchQueue.main.async {
                let shouldReveal = UserDefaults.standard.object(forKey: "revealAfterExtract") as? Bool ?? true
                if shouldReveal, !outputs.isEmpty {
                    // Hiện thư mục kết quả trong Finder — phản hồi trực quan cho user.
                    NSWorkspace.shared.activateFileViewerSelecting(outputs)
                }
                if let firstError {
                    let alert = NSAlert()
                    alert.messageText = "Giải nén nhanh thất bại"
                    alert.informativeText = firstError.localizedDescription
                    alert.alertStyle = .warning
                    alert.runModal()
                }
            }
        }
    }

    private func setError(_ error: NSErrorPointer, _ message: String) {
        error?.pointee = NSError(
            domain: "ZipBrowser.QuickExtract",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
