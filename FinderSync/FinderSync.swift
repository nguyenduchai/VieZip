import Cocoa
import FinderSync
import os.log

private let fsLog = OSLog(subsystem: "com.example.VieZip.QuickExtract", category: "FinderSync")

/// FinderSync Extension: menu chuột phải TOP-LEVEL trong Finder
/// (không nằm trong submenu Services).
final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        // Theo dõi thư mục cụ thể (root "/" có thể bị Finder bỏ qua):
        // home + /tmp + mọi volume đang mount.
        var watched = Set<URL>()
        watched.insert(FileManager.default.homeDirectoryForCurrentUser)
        watched.insert(URL(fileURLWithPath: "/tmp", isDirectory: true))
        watched.insert(URL(fileURLWithPath: "/", isDirectory: true))
        if let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) {
            for v in volumes { watched.insert(v) }
        }
        FIFinderSyncController.default().directoryURLs = watched
        os_log("ext launched, watching %{public}d dirs", log: fsLog, watched.count)
        NSLog("[VieZip FinderSync] ext launched")
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        os_log("menu requested kind=%{public}d", log: fsLog, menuKind.rawValue)
        guard menuKind == .contextualMenuForItems else { return nil }
        let selected = (FIFinderSyncController.default().selectedItemURLs() ?? [])
            .filter { ArchiveFormat(url: $0) != nil }
        os_log("menu selection: %{public}d archives", log: fsLog, selected.count)
        guard !selected.isEmpty else { return nil }
        let menu = NSMenu()
        let title = selected.count == 1
            ? "Giải nén nhanh với VieZip"
            : "Giải nén nhanh \(selected.count) file với VieZip"
        let item = NSMenuItem(title: title, action: #selector(quickExtract(_:)), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @IBAction func quickExtract(_ sender: Any?) {
        let archives = (FIFinderSyncController.default().selectedItemURLs() ?? [])
            .filter { ArchiveFormat(url: $0) != nil }
        guard !archives.isEmpty else { return }
        NSLog("[VieZip FinderSync] quickExtract %d archives", archives.count)
        Task {
        var outputs: [URL] = []
        var firstError: Error?
        for archive in archives {
            do {
                outputs.append(try await QuickExtractor.extract(archive: archive))
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if !outputs.isEmpty {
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
