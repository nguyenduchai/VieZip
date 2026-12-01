import Foundation

/// Stable identifiers are persisted; translated labels never become preference keys.
struct PreferenceField: Identifiable {
    let id: String
    let key: String
    let category: Int
    let title: String
    let detail: String
    let initial: String
    let choices: [(String, String)]
    let advanced: Bool
    var isToggle: Bool { choices.isEmpty }
    var isNew: Bool { ["restoreLimit","resume","recordRecent","confirmCloseMany","confirmExecutable","largeExtract","notifyDone"].contains(id) }
    var requiredField: String? { id == "restoreLimit" ? "restore" : id == "recents" || id == "resume" ? "recordRecent" : nil }
    var section: String {
        switch id {
        case "language": return "Ngôn ngữ ứng dụng"
        case "restore","startup","restoreLimit": return "Khi mở ứng dụng"
        case "recordRecent","recents","resume": return "Tệp gần đây"
        case "focusNew","rememberFolder","newTabPosition","confirmCloseMany": return "Hành vi của tab"
        case "confirmExecutable": return "Mở tệp"
        case "theme","view","density","font": return "Bố cục & chữ"
        case "hidden","hideMac","hideOffice": return "Nội dung hiển thị"
        case "accent","searchScope","content": return "Tìm kiếm"
        case "preview","wrap","maxText": return "Xem trước"
        case "previewFont","thumb","imageBG": return "Hiển thị nâng cao"
        case "destination","enclosing","conflict": return "Nơi lưu kết quả"
        case "preserveDates","reveal","largeExtract","notifyDone": return "Xử lý & thông báo"
        case "reportFormat","reportScope","rememberExport": return "Định dạng & phạm vi"
        case "archiveHash","fileHashes","reportDates": return "Đối chiếu & ngày giờ"
        case "tempDays","tempBudget","thumbBudget": return "Tệp tạm & cache"
        default: return "Công cụ hỗ trợ"
        }
    }
    init(_ id: String, _ key: String, _ category: Int, _ title: String, _ detail: String = "", _ initial: String,
         _ choices: [(String, String)] = [], advanced: Bool = false) {
        self.id = id; self.key = key; self.category = category; self.title = title
        self.detail = detail; self.initial = initial; self.choices = choices; self.advanced = advanced
    }
}

struct BrowserPreferences: Equatable {
    var values: [String: String]
    var toolDirectory: String
    static let fields: [PreferenceField] = [
        .init("language", "appLanguage", 0, "Ngôn ngữ", "Áp dụng cho giao diện, menu và hộp thoại sau khi mở lại.", "vi", [("system","Theo hệ thống"),("vi","Tiếng Việt"),("en","English")]),
        .init("restore", "restoreSession", 0, "Khôi phục các tab", "Mở lại tệp nén của phiên trước.", "true"),
        .init("restoreLimit", "maximumRestoredTabs", 0, "Số tab khôi phục tối đa", "Tránh mở quá nhiều hồ sơ khi khởi động.", "10", [("5","5 tab"),("10","10 tab"),("20","20 tab")], advanced:true),
        .init("startup", "startupScreen", 0, "Khi không có phiên cũ", "", "last", [("last","Màn hình bắt đầu"),("picker","Hộp thoại mở tệp")]),
        .init("recents", "recentArchiveLimit", 0, "Số tệp gần đây", "", "10", [("5","5"),("10","10"),("20","20"),("30","30")]),
        .init("resume", "resumeArchivePosition", 0, "Mở lại đúng chỗ đã xem", "Mở lại tệp nén ở thư mục và tệp đang chọn lần trước.", "true"),
        .init("recordRecent", "recordRecentArchives", 0, "Ghi lịch sử mở tệp", "Tắt để không ghi thêm đường dẫn vào lịch sử.", "true"),
        .init("focusNew", "focusNewTab", 1, "Chuyển sang tab mới", "Tệp mở trực tiếp từ Finder luôn được đưa ra trước.", "true"),
        .init("rememberFolder", "rememberTabLocation", 1, "Nhớ vị trí trong từng tab", "Giữ thư mục và vị trí cuộn khi chuyển tab.", "true"),
        .init("newTabPosition", "newTabPosition", 1, "Vị trí tab mới", "", "end", [("end","Cuối hàng tab"),("after","Sau tab hiện tại")]),
        .init("confirmCloseMany", "confirmClosingMultipleTabs", 1, "Hỏi khi đóng nhiều tab", "Xác nhận khi đóng từ 3 tab cùng lúc hoặc thoát ứng dụng.", "true"),
        .init("confirmExecutable", "confirmExecutableFiles", 1, "Hỏi trước khi mở tệp chạy", "Áp dụng cho ứng dụng và script trong tệp nén.", "true"),
        .init("theme", "appTheme", 2, "Giao diện", "", "system", [("system","Theo hệ thống"),("light","Sáng"),("dark","Tối")]),
        .init("view", "defaultViewMode", 2, "Chế độ xem ban đầu", "Áp dụng cho tab mới.", "Danh sách", [("Danh sách","Danh sách"),("Cột","Cột"),("Lưới","Lưới")]),
        .init("density", "listDensity", 2, "Mật độ hàng", "", "comfortable", [("comfortable","Thoáng"),("compact","Gọn")]),
        .init("font", "browserFontSize", 2, "Cỡ chữ danh sách", "", "13", [("12","12 pt"),("13","13 pt"),("14","14 pt"),("15","15 pt")]),
        .init("hidden", "showHiddenFiles", 2, "Hiện tệp ẩn", "Tên bắt đầu bằng dấu chấm.", "false"),
        .init("hideMac", "hideMacMetadata", 2, "Ẩn metadata macOS", "Ẩn __MACOSX và .DS_Store trong trình duyệt; giải nén toàn bộ vẫn giữ chúng.", "true"),
        .init("hideOffice", "hideOfficeTemporary", 2, "Ẩn tệp tạm Office", "Ẩn tên bắt đầu bằng ~$ khi duyệt.", "true"),
        .init("accent", "accentInsensitiveSearch", 3, "Tìm không phân biệt dấu", "Ví dụ: ho so tìm được hồ sơ.", "true"),
        .init("searchScope", "defaultSearchScope", 3, "Phạm vi tìm mặc định", "", "archive", [("archive","Toàn bộ tệp nén"),("folder","Thư mục hiện tại")]),
        .init("content", "defaultContentSearch", 3, "Tìm trong nội dung", "Quét văn bản được hỗ trợ; tệp lớn có thể mất thêm thời gian.", "false"),
        .init("preview", "showPreviewDefault", 3, "Hiện vùng xem trước", "", "true"),
        .init("wrap", "textWrap", 3, "Tự xuống dòng văn bản", "", "true"),
        .init("maxText", "maxTextPreviewMB", 3, "Giới hạn xem văn bản", "Tệp lớn hơn chuyển sang Quick Look.", "2", [("1","1 MB"),("2","2 MB"),("5","5 MB"),("10","10 MB")]),
        .init("previewFont", "textPreviewFontSize", 3, "Cỡ chữ xem trước", "", "13", [("12","12 pt"),("13","13 pt"),("14","14 pt"),("16","16 pt")], advanced:true),
        .init("thumb", "galleryThumbSize", 3, "Kích thước ảnh thu nhỏ", "", "medium", [("small","Nhỏ"),("medium","Vừa"),("large","Lớn")], advanced:true),
        .init("imageBG", "imageBackground", 3, "Nền xem ảnh", "", "auto", [("auto","Tự động"),("white","Trắng"),("black","Đen")], advanced:true),
        .init("destination", "extractionDestination", 4, "Thư mục đích mặc định", "", "ask", [("ask","Hỏi mỗi lần"),("beside","Bên cạnh tệp nén"),("last","Thư mục dùng gần nhất")]),
        .init("enclosing", "createEnclosingFolder", 4, "Tạo thư mục bao ngoài", "", "true"),
        .init("conflict", "defaultConflictPolicy", 4, "Khi trùng tên", "", "ask", [("ask","Hỏi trước khi thay thế"),("keepBoth","Giữ cả hai"),("skip","Bỏ qua")]),
        .init("reveal", "revealAfterExtract", 4, "Mở thư mục kết quả", "Hiện kết quả trong Finder khi hoàn tất.", "true"),
        .init("preserveDates", "preserveExtractionDates", 4, "Giữ ngày sửa đổi", "Khi định dạng cung cấp thông tin ngày giờ.", "true"),
        .init("largeExtract", "largeExtractionWarningGB", 4, "Cảnh báo giải nén lớn", "Dựa trên dung lượng khai báo trong tệp nén.", "5", [("1","Trên 1 GB"),("5","Trên 5 GB"),("10","Trên 10 GB"),("off","Tắt")], advanced:true),
        .init("notifyDone", "notifyExtractionCompletion", 4, "Báo khi giải nén xong", "Chỉ thông báo khi bạn đang ở ứng dụng khác.", "true", advanced:true),
        .init("reportFormat", "defaultReportFormat", 5, "Định dạng mặc định", "", "csv", [("csv","CSV"),("txt","TXT")]),
        .init("reportScope", "defaultReportScope", 5, "Phạm vi danh mục", "", "all", [("all","Toàn bộ danh mục"),("selected","Các mục đã chọn")]),
        .init("archiveHash", "reportSourceHash", 5, "Kèm SHA-256 tệp nguồn", "", "true"),
        .init("fileHashes", "reportOutputHashes", 5, "Kèm SHA-256 tệp đã giải nén", "Chỉ áp dụng cho báo cáo kết quả giải nén.", "false"),
        .init("reportDates", "reportDateFormat", 5, "Định dạng ngày giờ", "", "iso", [("iso","ISO 8601"),("locale","Theo ngôn ngữ ứng dụng")]),
        .init("rememberExport", "rememberExportChoices", 5, "Nhớ lựa chọn xuất gần nhất", "", "true"),
        .init("tempDays", "temporaryRetentionDays", 6, "Giữ tệp tạm trong", "Bỏ qua tài liệu đang mở bằng ứng dụng khác.", "7", [("1","1 ngày"),("3","3 ngày"),("7","7 ngày")]),
        .init("tempBudget", "temporaryBudgetGB", 6, "Giới hạn tệp tạm", "", "2", [("1","1 GB"),("2","2 GB"),("4","4 GB")]),
        .init("thumbBudget", "thumbnailBudgetMB", 6, "Giới hạn cache ảnh", "", "512", [("128","128 MB"),("256","256 MB"),("512","512 MB")]),
        .init("toolSearch", "externalToolSearch", 6, "Tìm công cụ hỗ trợ", "Không tự tải hoặc cài thêm công cụ.", "auto", [("auto","Tự động"),("custom","Thư mục tùy chọn")], advanced:true),
    ]
    static var factory: Self { .init(values: Dictionary(uniqueKeysWithValues: fields.map { ($0.id,$0.initial) }), toolDirectory: "") }
    init(values: [String: String], toolDirectory: String) { self.values=values; self.toolDirectory=toolDirectory }
    init(defaults: UserDefaults = .standard) {
        self = .factory
        for field in Self.fields {
            guard let value = defaults.object(forKey: field.key) else { continue }
            let raw = field.isToggle ? ((value as? Bool ?? false) ? "true" : "false") : ((value as? NSNumber).map { String($0.intValue) } ?? String(describing:value))
            if field.isToggle || field.choices.contains(where: { $0.0 == raw }) { values[field.id] = raw }
        }
        if defaults.object(forKey: "extractionDestination") == nil, defaults.bool(forKey:"extractBesideArchive") { values["destination"]="beside" }
        toolDirectory=defaults.string(forKey:"toolDirOverride") ?? ""
    }
    subscript(_ id: String) -> String { get { values[id] ?? Self.fields.first { $0.id == id }?.initial ?? "" } set { values[id]=newValue } }
    func bool(_ id: String) -> Bool { self[id] == "true" }
    func number(_ id: String) -> Double { Double(self[id]) ?? 0 }
    mutating func reset(category: Int? = nil) {
        for f in Self.fields where category == nil || f.category == category { values[f.id]=f.initial }
        if category == nil || category == 6 { toolDirectory="" }
    }
    func save(defaults: UserDefaults = .standard) {
        let previous=Self(defaults:defaults)
        for f in Self.fields {
            let raw=self[f.id]
            let valid=f.isToggle ? ["true","false"].contains(raw) : f.choices.contains { $0.0 == raw }
            let value=valid ? raw : f.initial
            if f.isToggle { defaults.set(value == "true",forKey:f.key) }
            else if Self.numericFields.contains(f.id) { defaults.set(Double(value) ?? 0,forKey:f.key) }
            else { defaults.set(value,forKey:f.key) }
        }
        defaults.set(toolDirectory.trimmingCharacters(in:.whitespacesAndNewlines),forKey:"toolDirOverride")
        defaults.set(self["destination"] == "beside",forKey:"extractBesideArchive")
        if self["language"] == "system" { defaults.removeObject(forKey:"AppleLanguages") }
        else { defaults.set([self["language"]],forKey:"AppleLanguages") }
        if !bool("rememberExport") { defaults.removeObject(forKey:"lastReportDirectory") }
        if ["reportFormat","reportScope","archiveHash","fileHashes"].contains(where:{ previous[$0] != self[$0] }) || !bool("rememberExport") { defaults.removeObject(forKey:"lastExportChoices") }
        NotificationCenter.default.post(name:.zipSettingsSaved,object:nil)
    }
    static var current: Self { .init() }
    static let numericFields:Set<String> = ["restoreLimit","recents","font","maxText","previewFont","tempDays","tempBudget","thumbBudget"]
}

enum SettingsCatalog {
    static let categories = ["Chung","Duyệt tệp & tab","Giao diện","Tìm kiếm & xem trước","Giải nén","Báo cáo","Lưu trữ & công cụ"]
    static func matches(_ field:PreferenceField,query:String,english:(String)->String = { L10n.text($0,language:"en") })->Bool {
        func folded(_ value:String)->String { value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"vi_VN")).replacingOccurrences(of:"đ",with:"d") }
        let keys=[field.title,field.detail,field.section,categories[field.category]] + field.choices.map(\.1)
        let text=folded((keys+keys.map(english)).joined(separator:" "))
        return folded(query).split(whereSeparator:\.isWhitespace).allSatisfy { text.contains($0) }
    }
}
extension Notification.Name { static let zipSettingsSaved = Notification.Name("VieZip.SettingsSaved") }

enum L10n {
    /// Captured once: all application text changes together at the next launch.
    static let language: String = {
        let selected=UserDefaults.standard.string(forKey:"appLanguage") ?? "vi"
        if selected != "system" { return selected }
        return Locale.preferredLanguages.first?.hasPrefix("vi") == true ? "vi" : "en"
    }()
    /// Ngôn ngữ chốt một lần mỗi phiên nên bundle/locale cũng chỉ tạo một lần.
    static let locale: Locale = Locale(identifier:language == "vi" ? "vi_VN" : "en_US")
    static let bundle: Bundle = Bundle.main.path(forResource:language,ofType:"lproj").flatMap(Bundle.init(path:)) ?? .main
    static func text(_ key: String) -> String { bundle.localizedString(forKey:key,value:key,table:nil) }
    static func text(_ key:String,language:String)->String { (Bundle.main.path(forResource:language,ofType:"lproj").flatMap(Bundle.init(path:)) ?? .main).localizedString(forKey:key,value:key,table:nil) }
    static func format(_ key: String, _ args: CVarArg...) -> String { String(format:text(key),locale:locale,arguments:args) }
}

import AppKit

/// Decisions are separated from native prompts so cancellation and boundaries can be tested.
enum BrowserActionPolicy {
    static func shouldConfirmClosing(_ count:Int,preferences:BrowserPreferences = .current)->Bool {
        count >= 3 && preferences.bool("confirmCloseMany")
    }
    @MainActor static func confirmClosing(_ count:Int)->Bool {
        let alert=NSAlert();alert.messageText=L10n.format("Đóng %lld tab?",count)
        alert.informativeText=L10n.text("Các tệp nén nguồn vẫn được giữ nguyên. Phiên mở tệp sẽ được lưu theo cài đặt.")
        alert.addButton(withTitle:L10n.text("Hủy"));alert.addButton(withTitle:L10n.text("Đóng các tab"))
        return alert.runModal() == .alertSecondButtonReturn
    }
    static func isExecutableOrScript(_ url:URL)->Bool {
        let extensions:Set<String>=["app","pkg","mpkg","command","sh","bash","zsh","fish","py","pyw","rb","pl","php","js","jse","vbs","vbe","wsf","bat","cmd","ps1","psm1","exe","com","scr","scpt","applescript","workflow","action","jar"]
        if extensions.contains(url.pathExtension.lowercased()) { return true }
        guard let file=try? FileHandle(forReadingFrom:url) else { return false }
        defer { try? file.close() }
        let bytes=Array((try? file.read(upToCount:4)) ?? Data())
        if bytes.starts(with:[0x23,0x21]) || bytes.starts(with:[0x4d,0x5a]) || bytes == [0x7f,0x45,0x4c,0x46] { return true }
        return [[0xfe,0xed,0xfa,0xce],[0xce,0xfa,0xed,0xfe],[0xfe,0xed,0xfa,0xcf],[0xcf,0xfa,0xed,0xfe],[0xca,0xfe,0xba,0xbe],[0xbe,0xba,0xfe,0xca]].contains(bytes)
    }
    @MainActor static func approveOpening(_ url:URL,preferences:BrowserPreferences = .current,confirmation:((URL)->Bool)? = nil)->Bool {
        guard preferences.bool("confirmExecutable"),isExecutableOrScript(url) else { return true }
        if let confirmation { return confirmation(url) }
        let alert=NSAlert();alert.alertStyle = .warning;alert.messageText=L10n.text("Mở tệp có thể chạy mã?")
        alert.informativeText=L10n.format("“%@” là ứng dụng, script hoặc tệp thực thi. Chỉ tiếp tục khi bạn tin cậy nguồn.",url.lastPathComponent)
        alert.addButton(withTitle:L10n.text("Hủy"));alert.addButton(withTitle:L10n.text("Tiếp tục mở"))
        return alert.runModal() == .alertSecondButtonReturn
    }
    static func largeExtractionSize(_ entries:[ArchiveEntry],preferences:BrowserPreferences = .current)->UInt64? {
        largeExtractionSize(bytes:ArchiveEntry.totalSize(entries.filter { !$0.isDirectory }),preferences:preferences)
    }
    /// Cùng quy tắc, nhận tổng dung lượng đã tính sẵn (không cần dựng danh sách mục).
    static func largeExtractionSize(bytes:UInt64,preferences:BrowserPreferences = .current)->UInt64? {
        guard preferences["largeExtract"] != "off" else { return nil }
        return bytes > UInt64(preferences.number("largeExtract"))*1_000_000_000 ? bytes : nil
    }
    static func shouldNotifyCompletion(preferences:BrowserPreferences = .current,isAppActive:Bool)->Bool {
        preferences.bool("notifyDone") && !isAppActive
    }
}

/// Ứng dụng tên ZipBrowser (com.example.ZipBrowser) đến build 28. Lần mở đầu tiên với tên VieZip
/// chép các cài đặt cũ (tab phiên trước, archive gần đây, độ rộng cột…) mà miền mới chưa có.
/// Miền cũ được giữ nguyên để có thể quay lại.
enum PreferenceMigration {
    static let legacyDomain = "com.example.ZipBrowser"
    static let marker = "migratedFromZipBrowser"
    static func importFromZipBrowser(into defaults: UserDefaults = .standard, ownDomain: String? = Bundle.main.bundleIdentifier,
                                     legacy: [String: Any]? = UserDefaults.standard.persistentDomain(forName: legacyDomain)) {
        guard !defaults.bool(forKey: marker) else { return }
        // Chỉ xét miền riêng của ứng dụng: khóa toàn hệ thống (vd. AppleLanguages) không chặn khóa cũ.
        let own = ownDomain.flatMap(defaults.persistentDomain(forName:)) ?? [:]
        for (key, value) in legacy ?? [:] where own[key] == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: marker)
    }
}

/// Leases are kept beside the cached document. A running process and its launch time
/// must both match, so a reused PID or a reopened VieZip cannot retain old data.
enum TemporaryDocumentLease {
    private struct Lease: Codable { var pid:Int32?; var launched:TimeInterval?; var pending:Date }
    static func protect(_ url:URL, application:URL) {
        let running=NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == application.standardizedFileURL }
        update(url, running:running)
    }
    static func update(_ url:URL, running:NSRunningApplication?) {
        let parent=(try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true ? url : url.deletingLastPathComponent()
        let lease=Lease(pid:running?.processIdentifier,launched:running?.launchDate?.timeIntervalSince1970,pending:Date().addingTimeInterval(300))
        if let data=try? JSONEncoder().encode(lease) { try? data.write(to:parent.appendingPathComponent(".viezip-open-lease-" + (running.map { String($0.processIdentifier) } ?? "pending")),options:.atomic) }
    }
    /// `ignoringCurrentProcess`: bỏ qua lease của chính phiên VieZip này (dùng khi đóng tab).
    static func isProtected(_ directory:URL, ignoringCurrentProcess:Bool = false) -> Bool {
        guard let files=FileManager.default.enumerator(at:directory,includingPropertiesForKeys:nil) else { return false }
        let current=ProcessInfo.processInfo.processIdentifier
        for case let url as URL in files where [".viezip-open-lease-",".zipbrowser-open-lease-"].contains(where:url.lastPathComponent.hasPrefix) {
            guard let data=try? Data(contentsOf:url),let lease=try? JSONDecoder().decode(Lease.self,from:data) else { continue }
            if ignoringCurrentProcess, lease.pid == current { continue }
            if let pid=lease.pid,let app=NSRunningApplication(processIdentifier:pid),!app.isTerminated,
               app.launchDate?.timeIntervalSince1970 == lease.launched { return true }
            if lease.pid == nil && lease.pending > Date() { return true }
        }
        return false
    }
}
