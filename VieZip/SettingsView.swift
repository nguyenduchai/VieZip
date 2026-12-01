import AppKit
import CoreServices
import SwiftUI
import UniformTypeIdentifiers

@Observable final class SettingsNavigation { static let shared=SettingsNavigation();var category=0 }

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    var onLanguageSaved: () -> Void = {}
    @State private var draft = BrowserPreferences.current
    @State private var saved = BrowserPreferences.current
    @State private var navigation=SettingsNavigation.shared
    @State private var query=""
    @State private var expanded=Set<Int>()
    @State private var message=""
    @State private var notificationMessage=""
    @State private var resetting=false
    @State private var cleaning=false
    @State private var associationFormats:Set<String>=["zip"]
    private var category:Int { get { navigation.category } nonmutating set { navigation.category=newValue } }
    private let categories=SettingsCatalog.categories
    private let icons=["slider.horizontal.3","rectangle.on.rectangle","paintpalette","magnifyingglass","archivebox","doc.text","internaldrive"]
    private let descriptions=["Ngôn ngữ, khởi động và lịch sử mở tệp.","Điều hướng nhất quán, mở tệp an toàn hơn.","Dễ đọc, vừa đủ thông tin cho mỗi cửa sổ.","Tìm tiếng Việt và xem tài liệu nhanh.","Đích lưu, trùng tên và xử lý tệp lớn.","Danh mục rõ nguồn, đúng tên và định dạng.","Giới hạn cache và quản lý công cụ hỗ trợ."]
    private var dirty:Bool { draft != saved }
    private var searching:Bool { !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    private var languageChanged:Bool { draft["language"] != saved["language"] }
    private var results:[PreferenceField] { BrowserPreferences.fields.filter { SettingsCatalog.matches($0,query:query) } }

    /// Lấy từ Info.plist để nhãn luôn khớp bản đang chạy.
    static var versionLabel: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) · Build \(build)"
    }

    var body: some View {
        VStack(spacing:0) {
            // Thanh bên hệ thống (kính Liquid Glass), luôn hiện và không có nút thu gọn: chỉ 7 nhóm.
            // Tìm kiếm ở đầu thanh bên; tên nhóm + mô tả ở thanh tiêu đề (không lặp tiêu đề lớn trong nội dung).
            NavigationSplitView(columnVisibility:.constant(.all)) {
                sidebar
            } detail: {
                ScrollViewReader { proxy in
                    ScrollView {
                            VStack(alignment:.leading,spacing:18) {
                                if searching { searchResults(proxy:proxy) }
                                else {
                                    sections(BrowserPreferences.fields.filter { $0.category == category && !$0.advanced })
                                    if category == 0 || BrowserPreferences.fields.contains(where:{ $0.category == category && $0.advanced }) {
                                    DisclosureGroup(isExpanded:Binding(get:{expanded.contains(category)},set:{ if $0 { expanded.insert(category) } else { expanded.remove(category) } })) {
                                        VStack(alignment:.leading,spacing:18) {
                                            sections(BrowserPreferences.fields.filter { $0.category == category && $0.advanced })
                                            if category == 0 { associations }
                                            if category == 6 { toolDirectoryRow }
                                            if category == 4 && draft.bool("notifyDone") { notificationControls }
                                        }.padding(.top,12)
                                    } label:{ Text("Nâng cao").font(UI.SettingsType.note).foregroundStyle(.secondary) }
                                    }
                                    if category == 1 {
                                        Label("Một lần: chọn · Bấm đúp / Return: mở tệp hoặc thư mục.",systemImage:"cursorarrow.click.2").font(UI.SettingsType.detail).foregroundStyle(.secondary)
                                    }
                                    if category == 4 { Label("Tệp nén nguồn luôn được giữ nguyên.",systemImage:"lock.shield").font(UI.SettingsType.detail).foregroundStyle(.secondary) }
                                    if category == 5 { Label("Báo cáo luôn dùng UTF-8, hỗ trợ tên tiếng Việt.",systemImage:"textformat.abc").font(UI.SettingsType.detail).foregroundStyle(.secondary) }
                                    if category == 6 { storageActions }
                                }
                                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).accessibilityIdentifier("settings.message") }
                            }.padding(.horizontal,24).padding(.vertical,20).frame(maxWidth:.infinity,alignment:.topLeading)
                    }
                }
                .navigationTitle(searching ? L10n.text("Tìm trong cài đặt") : L10n.text(categories[category]))
                .navigationSubtitle(L10n.text(searching ? "Tìm theo tên chức năng bằng Việt hoặc Anh." : descriptions[category]))
            }
            .searchable(text:$query,placement:.sidebar,prompt:Text("Tìm trong cài đặt…"))
            Divider()
            HStack(spacing:12) {
                Button("Khôi phục nhóm…") { resetting=true }.buttonStyle(.link).disabled(searching)
                Text(dirty ? L10n.text("Chưa lưu thay đổi") : "").font(UI.SettingsType.detail).foregroundStyle(.secondary).accessibilityIdentifier("settings.draft-status")
                Spacer()
                Button("Hủy") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(languageChanged ? L10n.text("Lưu & mở lại") : L10n.text("Lưu thay đổi")) {
                    let reopen=languageChanged;draft.save();saved=draft;dismiss()
                    if reopen { DispatchQueue.main.async { onLanguageSaved() } }
                }.buttonStyle(.borderedProminent).keyboardShortcut("s").disabled(!dirty).accessibilityIdentifier("settings.save")
            }.padding(.horizontal,20).padding(.vertical,13)
        }.frame(width:820,height:620).environment(\.locale,L10n.locale)
        .confirmationDialog("Khôi phục giá trị mặc định?",isPresented:$resetting,titleVisibility:.visible) {
            Button("Chỉ nhóm hiện tại") { draft.reset(category:category) }
            Button("Toàn bộ Cài đặt") { draft.reset() }
            Button("Hủy",role:.cancel) {}
        } message:{ Text("Các thay đổi vẫn là bản nháp cho đến khi bấm Lưu.") }
        .onAppear { saved = .current;draft=saved }
        .task { notificationMessage=await CompletionNotifier.permissionDescription() }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("VieZip.ShowSettingsCategory"))) { note in
            if let value=note.object as? Int,categories.indices.contains(value) { category=value;query="" }
        }
    }

    /// Danh sách nhóm cài đặt trong thanh bên chuẩn; đang tìm thì không chọn nhóm nào.
    private var sidebar:some View {
        List(selection:Binding<Int?>(get:{ searching ? nil : category },set:{ if let value=$0 { category=value;query="";message="" } })) {
            Section(L10n.text("Sử dụng")) { categoryRows(Array(0...3)) }
            Section(L10n.text("Tác vụ")) { categoryRows(Array(4...5)) }
            Section(L10n.text("Hệ thống")) { categoryRows([6]) }
        }
        .listStyle(.sidebar)
        // Gỡ nút thu gọn của hệ thống: phải gắn vào nội dung cột thanh bên mới có tác dụng.
        .toolbar(removing:.sidebarToggle)
        .navigationSplitViewColumnWidth(210)
        .safeAreaBar(edge:.bottom) {
            Label { Text(verbatim: Self.versionLabel) } icon: { Image(systemName:"archivebox") }
                .font(UI.SettingsType.detail).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity,alignment:.leading).padding(14)
        }
    }
    private func categoryRows(_ indices:[Int])->some View {
        ForEach(indices,id:\.self) { index in
            Label { Text(L10n.text(categories[index])).lineLimit(2) } icon:{ Image(systemName:icons[index]) }
                .tag(index)
                .accessibilityIdentifier("settings.category.\(index)")
        }
    }
    @ViewBuilder private func sections(_ fields:[PreferenceField])->some View {
        let names=fields.reduce(into:[String]()) { if !$0.contains($1.section) { $0.append($1.section) } }
        ForEach(names,id:\.self) { name in
            let group=fields.filter { $0.section == name }.sorted { if name == "Tệp gần đây" { return $0.id == "recordRecent" && $1.id != "recordRecent" };return false }
            VStack(alignment:.leading,spacing:8) {
                Text(L10n.text(name)).font(UI.SettingsType.group)
                settingsGroup {
                    ForEach(group) { field in
                        fieldRow(field).id(field.id)
                        if field.id != group.last?.id { Divider().padding(.horizontal,15) }
                    }
                }
            }
        }
    }
    private func settingsGroup<C:View>(@ViewBuilder content:()->C)->some View {
        VStack(spacing:0) { content() }.background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(Color(nsColor:.separatorColor).opacity(0.4)))
    }
    private func fieldRow(_ field:PreferenceField)->some View {
        HStack(spacing:18) {
            if field.id == "language" { Image(systemName:"globe").font(UI.SettingsType.languageIcon).foregroundStyle(Color.accentColor) }
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:6) {
                    Text(L10n.text(field.title)).font(UI.SettingsType.title).fixedSize(horizontal:false,vertical:true)
                    if field.isNew { Text("Mới").font(UI.SettingsType.badge).foregroundStyle(.secondary).padding(.horizontal,5).padding(.vertical,1).background(.quaternary,in:RoundedRectangle(cornerRadius:4)) }
                }
                if !field.detail.isEmpty { Text(L10n.text(field.detail)).font(UI.SettingsType.detail).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
            }.frame(maxWidth:.infinity,alignment:.leading)
            if field.isToggle {
                Toggle(L10n.text(field.title),isOn:Binding(get:{draft.bool(field.id)},set:{draft[field.id]=$0 ? "true":"false"})).toggleStyle(.switch).labelsHidden().controlSize(.small).accessibilityIdentifier("settings.\(field.id)")
            } else {
                Picker(L10n.text(field.title),selection:Binding(get:{draft[field.id]},set:{draft[field.id]=$0})) {
                    ForEach(field.choices,id:\.0) { Text(L10n.text($0.1)).tag($0.0) }
                }.labelsHidden().frame(width:200).accessibilityIdentifier("settings.\(field.id)")
            }
        }.padding(.horizontal,15).padding(.vertical,field.id == "language" ? 20:13)
            .disabled(field.requiredField.map { !draft.bool($0) } ?? false)
    }
    private func searchResults(proxy:ScrollViewProxy)->some View {
        VStack(alignment:.leading,spacing:0) {
            Text(L10n.format("%lld tùy chọn phù hợp",results.count)).font(UI.SettingsType.note).foregroundStyle(.secondary).padding(.bottom,12)
            if results.isEmpty { Text("Không tìm thấy tùy chọn phù hợp.").foregroundStyle(.secondary).padding(.vertical,20) }
            ForEach(results) { field in
                Button {
                    category=field.category;query="";if field.advanced { expanded.insert(category) }
                    DispatchQueue.main.async { proxy.scrollTo(field.id,anchor:.center) }
                } label:{
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(L10n.text(field.title)).font(UI.SettingsType.title)
                            Text(L10n.text(categories[field.category])).font(UI.SettingsType.detail).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if field.isNew { Text("Mới").font(UI.SettingsType.badge).foregroundStyle(.secondary) }
                        Image(systemName:"arrow.up.right").foregroundStyle(.secondary)
                    }.padding(.vertical,13).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("settings.result.\(field.id)")
                Divider()
            }
        }
    }
    private var notificationControls:some View {
        VStack(alignment:.leading,spacing:9) {
            Text(notificationMessage).font(UI.SettingsType.detail).foregroundStyle(.secondary)
            Button("Cho phép thông báo…") {
                Task { _=await CompletionNotifier.requestPermission();notificationMessage=await CompletionNotifier.permissionDescription() }
            }.accessibilityIdentifier("settings.notifications.permission")
        }
    }

    private var associations:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Ứng dụng mở mặc định").font(.headline)
            Text("Chỉ thay đổi những định dạng bạn chọn khi bấm Đặt mặc định.").font(.caption).foregroundStyle(.secondary)
            HStack(spacing:18) {
                ForEach(["zip","rar","7z","tar"],id:\.self) { ext in Toggle(ext.uppercased(),isOn:Binding(get:{associationFormats.contains(ext)},set:{if $0 { associationFormats.insert(ext) } else { associationFormats.remove(ext) }})).toggleStyle(.checkbox) }
                Spacer()
                Button("Đặt mặc định…",action:setAssociations).disabled(associationFormats.isEmpty)
            }
        }.padding(.top,5)
    }
    private var toolDirectoryRow:some View {
        VStack(alignment:.leading,spacing:8) {
            Text(draft.toolDirectory.isEmpty ? L10n.text("Chưa chọn thư mục công cụ") : draft.toolDirectory).font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            Button("Chọn thư mục công cụ…") {
                let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.prompt=L10n.text("Chọn")
                if panel.runModal() == .OK,let url=panel.url { draft.toolDirectory=url.path;draft["toolSearch"]="custom" }
            }
        }.padding(16)
    }
    private var storageActions:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Công cụ hiện có").font(.headline)
            ForEach(["lsar","unar","7zz","7z"],id:\.self) { name in
                HStack { Text(name).font(.system(.callout,design:.monospaced)).frame(width:50,alignment:.leading);Text(ExternalTool.find(name)?.path ?? L10n.text("Chưa tìm thấy")).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            Divider().padding(.vertical,3)
            HStack {
                Button("Dọn tệp tạm chưa dùng") {
                    cleaning=true
                    Task { await Task.detached(priority:.utility) { TempJanitor.cleanup() }.value;cleaning=false;message=L10n.text("Đã dọn tệp tạm theo giới hạn đã lưu; giữ tài liệu còn đang mở.") }
                }.disabled(cleaning)
                Button("Xóa cache ảnh") {
                    let bytes=ThumbDiskCache.clearAll();message=L10n.text("Đã giải phóng: ")+ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
                }
                if cleaning { ProgressView().controlSize(.small) }
            }
        }.padding(.top,5)
    }
    private func setAssociations() {
        guard let bundle=Bundle.main.bundleIdentifier else { return }
        var failed=[String]()
        for ext in associationFormats {
            let uti=UTType(filenameExtension:ext)?.identifier ?? ["rar":"com.rarlab.rar-archive","7z":"org.7-zip.7-zip-archive"][ext] ?? ""
            if uti.isEmpty || LSSetDefaultRoleHandlerForContentType(uti as CFString,.viewer,bundle as CFString) != noErr { failed.append(ext.uppercased()) }
        }
        message=failed.isEmpty ? L10n.text("Đã đặt VieZip mở các định dạng đã chọn.") : L10n.text("Không thể đặt mặc định: ")+failed.sorted().joined(separator:", ")
    }
}
