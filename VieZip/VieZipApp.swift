import AppKit
import SwiftUI
import UserNotifications

@main
struct VieZipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        PreferenceMigration.importFromZipBrowser()
        if UserDefaults.standard.integer(forKey: "browserLayoutRevision") < 1 {
            UserDefaults.standard.set("Danh sách", forKey: "defaultViewMode")
            UserDefaults.standard.set(1, forKey: "browserLayoutRevision")
        }
        if UserDefaults.standard.object(forKey:"extractionDestination") == nil,UserDefaults.standard.bool(forKey:"extractBesideArchive") { UserDefaults.standard.set("beside",forKey:"extractionDestination") }
        if UserDefaults.standard.object(forKey:"externalToolSearch") == nil,
           !(UserDefaults.standard.string(forKey:"toolDirOverride") ?? "").isEmpty { UserDefaults.standard.set("custom",forKey:"externalToolSearch") }
        // Preserve existing values, register schema defaults only for missing keys.
        for field in BrowserPreferences.fields where UserDefaults.standard.object(forKey:field.key) == nil {
            if field.isToggle { UserDefaults.standard.register(defaults:[field.key:field.initial == "true"]) }
            else if BrowserPreferences.numericFields.contains(field.id) { UserDefaults.standard.register(defaults:[field.key:Double(field.initial) ?? 0]) }
            else { UserDefaults.standard.register(defaults:[field.key:field.initial]) }
        }
        if UserDefaults.standard.object(forKey:"AppleLanguages") == nil,
           (UserDefaults.standard.string(forKey:"appLanguage") ?? "vi") != "system" {
            UserDefaults.standard.set([UserDefaults.standard.string(forKey:"appLanguage") ?? "vi"],forKey:"AppleLanguages")
        }
    }

    var body: some Scene {
        Window("VieZip", id: "archive-browser") {
            ContentView(workspace: delegate.workspace, onReady: delegate.browserDidAppear)
                .frame(minWidth: 720, minHeight: 480)
                .environment(\.locale,L10n.locale)
        }
        .defaultSize(width: 1240, height: 760)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            VieZipCommands(workspace: delegate.workspace, showBrowser: delegate.revealBrowser)
        }
        Settings {
            SettingsView(onLanguageSaved:delegate.relaunchForLanguage)
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    /// Một workspace sống theo ứng dụng, kể cả trước khi cửa sổ xuất hiện.
    let workspace = Workspace()
    private var showBrowser: (() -> Void)?
    private var isLanguageRelaunch=false
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        let count=workspace.tabs.filter { $0.openingURL != nil || $0.model.isArchiveOpen }.count
        if !isLanguageRelaunch,BrowserActionPolicy.shouldConfirmClosing(count),!BrowserActionPolicy.confirmClosing(count) { return .terminateCancel }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        workspace.saveLayout()
        for tab in workspace.tabs { tab.saveResumePosition() }
    }

    func browserDidAppear(_ show: @escaping () -> Void) {
        showBrowser = show
        // SwiftUI tự nhận sự kiện mở tệp (Finder, Open With) và trình bày lại cửa sổ đang hiện bằng hiệu ứng
        // đóng–mở: cửa sổ co lại, trắng xóa rồi hiện lại, nhìn như giật mỗi lần mở tệp. Cửa sổ trình duyệt
        // chỉ có một và luôn ở chỗ cũ, nên tắt hiệu ứng này; không chặn sự kiện để lúc khởi động bằng
        // cách mở tệp hệ thống vẫn tự mở cửa sổ.
        DispatchQueue.main.async {
            for window in NSApp.windows where window.identifier?.rawValue == Self.browserWindowID {
                window.animationBehavior = .none
            }
        }
    }

    func revealBrowser() {
        presentBrowser()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Mã cửa sổ trình duyệt (id của Window scene; hệ thống đặt làm NSWindow.identifier).
    static let browserWindowID = "archive-browser"

    /// Đưa cửa sổ trình duyệt lên trước. Cửa sổ đang có (kể cả thu nhỏ xuống Dock) thì chỉ đưa lên;
    /// chỉ khi đã đóng mới nhờ SwiftUI mở lại. Gọi `openWindow` khi cửa sổ đang hiện làm hệ thống trình
    /// bày lại cửa sổ: cửa sổ co lại, trắng xóa rồi mới hiện nội dung — nhìn như giật mỗi lần mở tệp.
    func presentBrowser() {
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == Self.browserWindowID }),
           window.isVisible || window.isMiniaturized {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            showBrowser?()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presentBrowser()
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Đăng ký Finder Service (menu chuột phải) ngay, không cần đăng nhập lại.
        NSApp.servicesProvider = QuickExtractServiceProvider()
        NSUpdateDynamicServices()
        NSLog("[VieZip] launched, services registered")
        // AppKit gửi tệp mở lúc khởi động trước didFinishLaunching.
        // Chỉ khôi phục phiên khi người dùng chạy ứng dụng mà không mở tệp.
        applyAppearance()
        NotificationCenter.default.addObserver(forName:.zipSettingsSaved,object:nil,queue:.main) { [weak self] _ in self?.applyAppearance() }
        if ProcessInfo.processInfo.arguments.contains("--settings-relaunch"),let paths=UserDefaults.standard.stringArray(forKey:"settingsRelaunchArchives") {
            UserDefaults.standard.removeObject(forKey:"settingsRelaunchArchives")
            workspace.open(urls:paths.map { URL(fileURLWithPath:$0) },forceFocus:true)
        } else {
            workspace.restoreSessionIfNeeded()
            if workspace.tabs.allSatisfy({$0.openingURL == nil}), BrowserPreferences.current["startup"] == "picker" {
                DispatchQueue.main.async { _=self.workspace.requestMenuCommand(.open) }
            }
        }
        // Dọn bộ nhớ tạm cũ dưới nền (không block khởi động).
        Task.detached(priority: .background) {
            TempJanitor.cleanup()
        }
    }

    private func applyAppearance() {
        let theme=BrowserPreferences.current["theme"]
        NSApp.appearance=theme == "light" ? NSAppearance(named:.aqua) : theme == "dark" ? NSAppearance(named:.darkAqua) : nil
    }
    func relaunchForLanguage() {
        guard workspace.dialogTabID == nil, !workspace.tabs.contains(where:{$0.model.isBusy}) else {
            let alert=NSAlert();alert.messageText=L10n.text("Đã lưu ngôn ngữ");alert.informativeText=L10n.text("Ngôn ngữ mới áp dụng khi mở lại VieZip sau khi hoàn tất thao tác đang chạy.");alert.runModal();return
        }
        UserDefaults.standard.set(workspace.tabs.compactMap { ($0.model.archiveURL ?? $0.openingURL)?.path },forKey:"settingsRelaunchArchives")
        UserDefaults.standard.synchronize()
        let configuration=NSWorkspace.OpenConfiguration();configuration.createsNewApplicationInstance=true;configuration.arguments=["--settings-relaunch"]
        NSWorkspace.shared.openApplication(at:Bundle.main.bundleURL,configuration:configuration) { app,error in
            DispatchQueue.main.async {
                if app != nil, error == nil { self.isLanguageRelaunch=true;NSApp.terminate(nil) }
                else { UserDefaults.standard.removeObject(forKey:"settingsRelaunchArchives");let alert=NSAlert();alert.messageText=L10n.text("Đã lưu ngôn ngữ");alert.informativeText=error?.localizedDescription ?? L10n.text("Hãy mở lại VieZip để áp dụng ngôn ngữ mới.");alert.runModal() }
            }
        }
    }

    /// Một đường nhận URL cho Finder / Open With; không đăng ký thêm onOpenURL
    /// ở SwiftUI để tránh tạo cửa sổ mới hoặc nhận cùng tệp hai lần.
    func application(_ application: NSApplication, open urls: [URL]) {
        openArchives(urls)
    }

    /// Đường tương thích AppKit cũ; phải trả lời kết quả của yêu cầu mở.
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let accepted = openArchives(filenames.map { URL(fileURLWithPath: $0) })
        sender.reply(toOpenOrPrint: accepted ? .success : .failure)
    }

    @discardableResult
    private func openArchives(_ urls: [URL]) -> Bool {
        guard workspace.openExternal(urls: urls) else { return false }
        presentBrowser()
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}

@MainActor enum CompletionNotifier {
    static func requestPermission() async->Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) ?? false
    }
    static func permissionDescription() async->String {
        let status=await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .authorized,.provisional: return L10n.text("macOS đã cho phép thông báo.")
        case .denied: return L10n.text("Cho phép VieZip trong Cài đặt hệ thống → Thông báo để nhận thông báo.")
        default: return L10n.text("Cho phép thông báo trong macOS để sử dụng lựa chọn này.")
        }
    }
    static func post(completed:Int,skipped:Int,wasActive:Bool) {
        guard BrowserActionPolicy.shouldNotifyCompletion(isAppActive:wasActive) else { return }
        Task {
            let center=UNUserNotificationCenter.current()
            let status=await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content=UNMutableNotificationContent();content.title=L10n.text("Giải nén hoàn tất")
            content.body=L10n.format("%lld mục hoàn tất; %lld mục bỏ qua.",completed,skipped)
            try? await center.add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
        }
    }
}

/// Menus follow the task: files, selection, view, navigation, extraction and reports.
struct VieZipCommands: Commands {
    @Bindable var workspace: Workspace
    var showBrowser: () -> Void
    @FocusedValue(\.isArchiveBrowserWindow) private var browserFocused
    private var inBrowser:Bool { browserFocused == true }
    private var inText:Bool { NSApp.keyWindow?.firstResponder is NSTextView }
    private var selectionEnabled:Bool { inBrowser && !inText && workspace.canPerform(.openSelected) }
    private func request(_ command:BrowserMenuCommand) {
        if workspace.requestMenuCommand(command), !inBrowser { showBrowser() }
    }
    private func copySelection(paths:Bool) {
        if let editor=NSApp.keyWindow?.firstResponder as? NSTextView { editor.copy(nil);return }
        guard let model=workspace.selectedTab?.model else { return }
        let value=model.selection.sorted().compactMap { model.entry(for:$0) }.map { paths ? $0.path : $0.name }.joined(separator:"\n")
        NSPasteboard.general.clearContents();NSPasteboard.general.setString(value,forType:.string)
    }
    /// Mỗi lệnh có đúng một chỗ trong thanh menu; nút trên cửa sổ chỉ là lối tắt tới các lệnh này.
    var body:some Commands {
        // VieZip: mục "Cài đặt…" (⌘,) do cảnh Settings của hệ thống tự thêm — không thêm mục thứ hai.
        // Tệp: mở/tạo, thao tác với mục đang chọn, đóng
        CommandGroup(replacing:.newItem) {
            Button("Mở tệp nén…") { request(.open) }.keyboardShortcut("o").disabled(!workspace.canPerform(.open))
            Menu("Mở gần đây") {
                ForEach(workspace.recentArchiveURLs,id:\.path) { url in
                    Button(url.lastPathComponent) { workspace.open(urls:[url]);showBrowser() }
                }
                if workspace.recentArchiveURLs.isEmpty { Text("Chưa có tệp gần đây") }
                else { Divider();Button("Xóa danh sách gần đây") { Workspace.clearRecents();workspace.refreshRecentArchives() } }
            }.disabled(!workspace.canPerform(.open))
            Button("Tạo ZIP mới…") { request(.createZIP) }.keyboardShortcut("n",modifiers:[.command,.shift]).disabled(!workspace.canPerform(.createZIP))
            Divider()
            Button("Mở mục đang chọn") { request(.openSelected) }.keyboardShortcut(.return,modifiers:[]).disabled(!selectionEnabled)
            Button("Mở bằng…") { request(.openWith) }.disabled(!selectionEnabled || workspace.selectedTab?.model.selection.first.flatMap { workspace.selectedTab?.model.entry(for:$0) }?.isDirectory == true)
            Button("Xem nhanh") { request(.quickLook) }.keyboardShortcut(.space,modifiers:[]).disabled(!selectionEnabled)
        }
        CommandGroup(replacing:.saveItem) {
            Button("Đóng tab") {
                if inBrowser,let tab=workspace.selectedTab,tab.openingURL != nil || tab.model.isArchiveOpen || workspace.isTabBarVisible { workspace.close(id:tab.id) }
                else { NSApp.keyWindow?.performClose(nil) }
            }.keyboardShortcut("w").disabled(inBrowser && !workspace.canCloseTab)
            Button("Đóng các tab khác") {
                if let id=workspace.selectedID { workspace.closeOthers(except:id) }
            }.keyboardShortcut("w",modifiers:[.command,.option])
                .disabled(!inBrowser || workspace.tabs.count < 2 || workspace.dialogTabID != nil || workspace.tabs.contains {$0.model.isBusy})
            Button("Đóng cửa sổ") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w",modifiers:[.command,.shift]).disabled(inBrowser && (workspace.dialogTabID != nil || workspace.tabs.contains {$0.model.isBusy}))
        }
        // Sửa: sao chép, chọn, tìm
        CommandGroup(replacing:.pasteboard) {
            Button("Cắt") { NSApp.sendAction(#selector(NSText.cut(_:)),to:nil,from:nil) }.keyboardShortcut("x").disabled(!inText)
            Button("Sao chép tên") { copySelection(paths:false) }.keyboardShortcut("c").disabled(!inText && (!inBrowser || !workspace.hasValidSelection))
            Button("Sao chép đường dẫn") { copySelection(paths:true) }.keyboardShortcut("c",modifiers:[.command,.option]).disabled(!inBrowser || !workspace.hasValidSelection || inText)
            Button("Dán") { NSApp.sendAction(#selector(NSText.paste(_:)),to:nil,from:nil) }.keyboardShortcut("v").disabled(!inText)
            Divider()
            Button("Chọn tất cả") {
                if let editor=NSApp.keyWindow?.firstResponder as? NSTextView { editor.selectAll(nil) }
                else if let model=workspace.selectedTab?.model { model.selection=model.presentedIDs }
            }.keyboardShortcut("a").disabled(!inText && (!inBrowser || !workspace.canBrowse))
            Button("Bỏ chọn tất cả") { workspace.selectedTab?.model.selection=[] }.disabled(!inBrowser || !workspace.hasValidSelection)
        }
        CommandGroup(replacing:.textEditing) {
            Button("Tìm trong tệp nén…") { workspace.requestSearchFocus() }.keyboardShortcut("f").disabled(!inBrowser || !workspace.canBrowse)
        }
        // Xem: kiểu xem và các vùng (công cụ hệ thống như Toàn màn hình do macOS thêm)
        CommandGroup(replacing:.toolbar) {
            viewModeToggle("Danh sách",.list,key:"1")
            viewModeToggle("Cột",.columns,key:"2")
            viewModeToggle("Lưới",.gallery,key:"3")
            Divider()
            Toggle("Cây thư mục",isOn:$workspace.showSidebar).keyboardShortcut("s",modifiers:[.command,.control]).disabled(!inBrowser || !workspace.canToggleSidebar)
            Toggle("Xem trước",isOn:$workspace.showPreview).keyboardShortcut("p",modifiers:[.command,.option]).disabled(!inBrowser || !workspace.canBrowse)
        }
        // Điều hướng: chỉ di chuyển giữa các thư mục
        CommandMenu("Điều hướng") {
            Button("Quay lại") { workspace.selectedTab?.goBack() }.keyboardShortcut("[",modifiers:.command).disabled(!inBrowser || !workspace.canBrowse || workspace.selectedTab?.canGoBack != true)
            Button("Tiến tới") { workspace.selectedTab?.goForward() }.keyboardShortcut("]",modifiers:.command).disabled(!inBrowser || !workspace.canBrowse || workspace.selectedTab?.canGoForward != true)
            Button("Thư mục cha") {
                if let tab=workspace.selectedTab { tab.showFolder((tab.model.currentPath as NSString).deletingLastPathComponent) }
            }.keyboardShortcut(.upArrow,modifiers:.command).disabled(!inBrowser || !workspace.canBrowse || workspace.selectedTab?.model.currentPath.isEmpty != false)
            Button("Về thư mục gốc") { workspace.selectedTab?.showFolder("") }.keyboardShortcut(.upArrow,modifiers:[.command,.option]).disabled(!inBrowser || !workspace.canBrowse || workspace.selectedTab?.model.currentPath.isEmpty != false)
        }
        // Tệp nén: mọi thao tác trên tệp nén đang mở
        CommandMenu("Tệp nén") {
            Section("Giải nén") {
                Button("Giải nén toàn bộ…") { request(.extractAll) }.keyboardShortcut("e",modifiers:[.command,.shift]).disabled(!inBrowser || !workspace.canPerform(.extractAll))
                Button("Giải nén các mục đã chọn…") { request(.extractSelection) }.keyboardShortcut("e").disabled(!inBrowser || !workspace.canPerform(.extractSelection))
            }
            Section("Kiểm tra") {
                Button("Kiểm tra toàn vẹn…") { request(.verify) }.disabled(!inBrowser || !workspace.canPerform(.verify))
                Button("SHA-256 / Đối chiếu hash…") { request(.hash) }.disabled(!inBrowser || !workspace.canPerform(.hash))
                Button("Thông tin tệp nén…") { request(.archiveInfo) }.keyboardShortcut("i",modifiers:[.command,.option]).disabled(!inBrowser || !workspace.canPerform(.archiveInfo))
            }
            Section("Báo cáo") {
                Button("Xuất danh mục…") { request(.exportCatalog) }.disabled(!inBrowser || !workspace.canPerform(.exportCatalog))
                Button("Xuất kết quả giải nén…") { request(.exportResult) }.disabled(!inBrowser || !workspace.canPerform(.exportResult))
            }
        }
        // Cửa sổ: chuyển tab và đưa trình duyệt ra trước (Cài đặt chỉ ở menu VieZip)
        CommandGroup(after:.windowArrangement) {
            Divider()
            Button("Tab trước") { workspace.moveTab(-1) }.keyboardShortcut("[",modifiers:[.command,.shift]).disabled(!inBrowser || workspace.tabs.count < 2 || workspace.dialogTabID != nil)
            Button("Tab tiếp theo") { workspace.moveTab(1) }.keyboardShortcut("]",modifiers:[.command,.shift]).disabled(!inBrowser || workspace.tabs.count < 2 || workspace.dialogTabID != nil)
            Divider()
            Button("Trình duyệt tệp nén") { showBrowser() }
        }
        CommandGroup(replacing:.help) {
            Button("Hướng dẫn sử dụng") { showHelp("Mở tệp nén từ Finder hoặc menu Tệp. Bấm một lần để chọn và xem trước. Bấm đúp tệp để mở bằng ứng dụng mặc định, bấm đúp thư mục để vào. Mọi thao tác giữ nguyên tệp nén nguồn.") }
            Button("Phím tắt") { showHelp("⌘O  Mở tệp nén (tab mới)\n⌘F  Tìm trong tệp nén\n⌘1 ⌘2 ⌘3  Danh sách, Cột, Lưới\n⌃⌘S  Cây thư mục\n⌥⌘P  Xem trước\nReturn  Mở mục đang chọn\nSpace  Xem nhanh\n⌘[ ⌘]  Quay lại, tiến tới\n⌘E  Giải nén mục chọn\n⇧⌘E  Giải nén toàn bộ\n⌘W  Đóng tab\n⌥⌘W  Đóng các tab khác\n⌘,  Cài đặt") }
            Button("Định dạng hỗ trợ") { showHelp("ZIP và TAR dùng bộ đọc tích hợp. RAR, 7Z và một số biến thể cần công cụ hỗ trợ. Xem trạng thái công cụ trong Cài đặt → Lưu trữ & công cụ. ZIP có mật khẩu AES-256 cần 7zz hoặc 7z khi tạo mới.") }
        }
    }

    /// Kiểu xem trong menu Xem: dấu chọn theo kiểu đang dùng, phím ⌘1/⌘2/⌘3 như Finder.
    private func viewModeToggle(_ title:String,_ mode:ViewMode,key:Character)->some View {
        Toggle(L10n.text(title),isOn:Binding(get:{ workspace.viewMode == mode },set:{ if $0 { workspace.viewMode=mode } }))
            .keyboardShortcut(KeyEquivalent(key))
            .disabled(!inBrowser || !workspace.canBrowse)
    }

    private func showHelp(_ text:String) {
        DispatchQueue.main.async { let alert=NSAlert();alert.messageText="VieZip";alert.informativeText=L10n.text(text);alert.addButton(withTitle:L10n.text("Đóng"));alert.runModal() }
    }
}

/// Xử lý Finder Service "Giải nén nhanh với VieZip" (menu chuột phải > Services).
final class QuickExtractServiceProvider: NSObject {
    @objc func quickExtractFiles(_ pboard: NSPasteboard, userData: String, error: NSErrorPointer) {
        NSLog("[VieZip] quickExtract service invoked")
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] else {
            setError(error, L10n.text("Không đọc được danh sách file."))
            return
        }
        let archives = urls.filter { ArchiveFormat(url: $0) != nil }
        guard !archives.isEmpty else {
            setError(error, L10n.text("Hãy chọn ít nhất một file .zip hoặc .rar."))
            return
        }
        // Chạy nền để không treo menu Services.
        Task.detached(priority: .userInitiated) {
            var outputs: [URL] = []
            var firstError: Error?
            for archive in archives {
                do {
                    outputs.append(try await QuickExtractor.extract(archive: archive))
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
                    alert.messageText = String(localized: "Giải nén nhanh thất bại", bundle:L10n.bundle, locale:L10n.locale)
                    alert.informativeText = firstError.localizedDescription
                    alert.alertStyle = .warning
                    alert.runModal()
                }
            }
        }
    }

    private func setError(_ error: NSErrorPointer, _ message: String) {
        error?.pointee = NSError(
            domain: "VieZip.QuickExtract",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
