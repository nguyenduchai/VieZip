import AppKit
import Foundation

@main struct SettingsChecks {
    struct Failure:Error { let message:String }
    @MainActor static func main() async throws {
        var rows=[[String:String]]()
        func check(_ name:String,_ condition:@autoclosure ()->Bool) throws {
            let pass=condition();rows.append(["case":name,"status":pass ? "PASS":"FAIL"])
            print("\(pass ? "PASS":"FAIL"): \(name)")
            if !pass { throw Failure(message:name) }
        }
        let suite="VieZip.SettingsChecks.\(UUID())"
        let d=UserDefaults(suiteName:suite)!
        // A private domain keeps round-trip and migration checks away from user preferences.
        defer { d.removePersistentDomain(forName:suite) }
        let standard=UserDefaults.standard
        let touched=BrowserPreferences.fields.map(\.key)+["toolDirOverride","extractBesideArchive","doubleClickOpensFile","AppleLanguages","lastExportChoices"]
        let original=Dictionary(uniqueKeysWithValues:touched.map { ($0,standard.object(forKey:$0)) })
        defer { for key in touched { if let value=original[key] ?? nil { standard.set(value,forKey:key) } else { standard.removeObject(forKey:key) } } }
        var factory=BrowserPreferences.factory
        try check("All 45 approved controls have unique stable identifiers",BrowserPreferences.fields.count == 45 && Set(BrowserPreferences.fields.map(\.id)).count == 45)
        try check("Exactly seven new options are distinguished in the settings schema",BrowserPreferences.fields.filter(\.isNew).count == 7)
        try check("All seven categories contain real persisted controls",Set(BrowserPreferences.fields.map(\.category)) == Set(0...6))
        var draft=factory;draft["language"]="en";draft["theme"]="dark";draft.toolDirectory="/tmp/draft-only"
        try check("Editing and cancelling a draft writes no preferences",d.persistentDomain(forName:suite) == nil && BrowserPreferences(defaults:d) == factory)
        draft.reset(category:2)
        try check("Reset current category preserves language and unrelated draft values",draft["theme"] == "system" && draft["language"] == "en" && draft.toolDirectory == "/tmp/draft-only")
        draft.reset();try check("Reset all returns a clean complete draft",draft == factory)
        for field in BrowserPreferences.fields {
            let candidates=field.isToggle ? ["true","false"] : field.choices.map(\.0)
            for value in candidates {
                var next=factory;next[field.id]=value;next.save(defaults:d)
                try check("Persist and reopen \(field.id)=\(value)",BrowserPreferences(defaults:d)[field.id] == value)
            }
        }
        let historyKey="recentArchives"
        d.set(["/existing-case.zip"],forKey:historyKey)
        var privateHistory=BrowserPreferences.factory;privateHistory["recordRecent"]="false";privateHistory.save(defaults:d)
        Workspace.recordRecent(URL(fileURLWithPath:"/new-case.zip"),defaults:d)
        try check("Disabling history keeps old entries and records no new path",d.stringArray(forKey:historyKey) == ["/existing-case.zip"])
        privateHistory["recordRecent"]="true";privateHistory["recents"]="5";privateHistory.save(defaults:d)
        for i in 0..<7 { Workspace.recordRecent(URL(fileURLWithPath:"/case-\(i).zip"),defaults:d) }
        Workspace.recordRecent(URL(fileURLWithPath:"/case-5.zip"),defaults:d)
        try check("Enabled history deduplicates and respects the saved count",d.stringArray(forKey:historyKey) == ["/case-5.zip","/case-6.zip","/case-4.zip","/case-3.zip","/case-2.zip"])
        let opened=Date(timeIntervalSince1970:1_800_000_000)
        Workspace.recordRecent(URL(fileURLWithPath:"/case-4.zip"),defaults:d,now:opened)
        let dates=d.dictionary(forKey:Workspace.recentDatesKey) as? [String:Double] ?? [:]
        try check("Recent history remembers when each archive was opened",Workspace.recentOpenDate(URL(fileURLWithPath:"/case-4.zip"),defaults:d) == opened)
        try check("Open dates are kept only for archives still in the history",Set(dates.keys).isSubset(of:Set(d.stringArray(forKey:historyKey) ?? [])) && dates["/case-0.zip"] == nil)
        Workspace.removeRecent(URL(fileURLWithPath:"/case-4.zip"),defaults:d)
        try check("Removing a recent archive also forgets its open date",Workspace.recentOpenDate(URL(fileURLWithPath:"/case-4.zip"),defaults:d) == nil && d.stringArray(forKey:historyKey)?.contains("/case-4.zip") == false)
        Workspace.clearRecents(defaults:d)
        try check("Clearing recent archives clears every open date",d.stringArray(forKey:historyKey) == nil && d.object(forKey:Workspace.recentDatesKey) == nil)
        draft=factory;draft["recents"]="-999";draft["theme"]="unexpected";draft.save(defaults:d)
        try check("Malformed values cannot escape approved bounds",BrowserPreferences(defaults:d)["recents"] == "10" && BrowserPreferences(defaults:d)["theme"] == "system")
        d.removeObject(forKey:"extractionDestination");d.set(true,forKey:"extractBesideArchive");d.set("Cột",forKey:"defaultViewMode");d.set(14.0,forKey:"textPreviewFontSize")
        let migrated=BrowserPreferences(defaults:d)
        try check("Legacy destination, view and preview font migrate without losing meaning",migrated["destination"] == "beside" && migrated["view"] == "Cột" && migrated["previewFont"] == "14")
        d.set(["csv":false],forKey:"lastExportChoices");factory["reportFormat"]="txt";factory.save(defaults:d)
        try check("Explicit report defaults replace stale remembered choices",d.dictionary(forKey:"lastExportChoices") == nil)
        let fixture=URL(fileURLWithPath:CommandLine.arguments[1])
        let source=try Data(contentsOf:fixture)
        BrowserPreferences.factory.save()
        let workspace=Workspace(defaults:d)
        workspace.open(urls:[fixture],forceFocus:true)
        for _ in 0..<500 { if workspace.tabs.allSatisfy({!$0.model.isLoading}) { break };try await Task.sleep(for:.milliseconds(10)) }
        let tab=workspace.selectedTab!,model=tab.model
        try check("Fixture opens with all raw entries retained",model.isArchiveOpen && model.allEntries.contains(where:{$0.path.hasPrefix("__MACOSX/")}))
        try check("Default filters hide macOS and Office entries from browsing",!model.children(of:"").contains(where:{$0.name == "__MACOSX" || $0.name.hasPrefix("~$")}))
        model.showHiddenFiles=true
        try check("Show hidden alone does not override metadata hiding",!model.children(of:"").contains(where:{$0.name == ".DS_Store"}))
        model.hideMacMetadata=false;model.hideOfficeTemporary=false
        try check("Independent display filters reveal retained originals",model.children(of:"").contains(where:{$0.name == ".DS_Store"}) && model.children(of:"").contains(where:{$0.name.hasPrefix("~$")}))
        model.searchText="tai lieu";model.accentInsensitiveSearch=true
        try check("Accent-insensitive filename search finds Vietnamese",model.visibleEntries.contains(where:{$0.name == "Tài liệu.txt"}))
        model.accentInsensitiveSearch=false
        try check("Accent-sensitive filename search rejects unaccented query",!model.visibleEntries.contains(where:{$0.name == "Tài liệu.txt"}))
        model.searchText="Tài liệu"
        try check("Accent-sensitive search still accepts the correct Unicode",model.visibleEntries.contains(where:{$0.name == "Tài liệu.txt"}))
        model.searchText="";tab.showFolder("Hồ sơ");model.selection=["Hồ sơ/Tài liệu.txt"]
        try check("Single selection keeps current folder and enables Open",model.currentPath == "Hồ sơ" && workspace.canPerform(.openSelected))
        tab.showFolder("Hồ sơ/Thư mục con");tab.goBack()
        try check("Folder opening and Back retain navigation history",model.currentPath == "Hồ sơ")
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("VieZip-settings-test-\(UUID())")
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:tmp) }
        var files=[URL]()
        for i in 0..<8 { let url=tmp.appendingPathComponent("restore-\(i).zip");try source.write(to:url);files.append(url) }
        var restorePreferences=BrowserPreferences.factory;restorePreferences["restoreLimit"]="5";restorePreferences["focusNew"]="false";restorePreferences.save(defaults:d)
        d.set(["/missing/archive.zip",tmp.path,files[0].path,files[0].path]+files.map(\.path),forKey:"sessionArchives")
        let restored=Workspace(defaults:d);restored.restoreSessionIfNeeded()
        try check("Restore applies the cap after rejecting missing directories and duplicate archives",restored.tabs.compactMap(\.openingURL) == Array(files.prefix(5)))
        restored.restoreSessionIfNeeded()
        try check("Restore cap remains idempotent",restored.tabs.count == 5)
        let direct=Workspace(defaults:d);_ = direct.openExternal(urls:files)
        try check("Finder explicit opening bypasses the restoration cap",direct.tabs.count == 8 && direct.selectedTab?.openingURL == files.last)
        restorePreferences["restore"]="false";restorePreferences.save(defaults:d)
        let noRestore=Workspace(defaults:d);noRestore.restoreSessionIfNeeded()
        try check("Disabled session restore still opens no saved archives",noRestore.tabs.count == 1 && noRestore.selectedTab?.openingURL == nil)
        for current in [restored,direct] {
            for _ in 0..<500 { if current.tabs.allSatisfy({!$0.model.isLoading}) { break };try await Task.sleep(for:.milliseconds(10)) }
            try check("Restored or explicit archive batch finishes reading all tabs",current.tabs.allSatisfy({$0.model.isArchiveOpen && !$0.model.isLoading}))
        }
        var closing=BrowserPreferences.factory;closing.save(defaults:d)
        let many=Workspace(defaults:d);many.tabs=(0..<6).map { _ in ArchiveTab() };many.selectedID=many.tabs[2].id
        let ids=many.tabs.map(\.id),selected=many.selectedID!,sessionBefore=d.stringArray(forKey:"sessionArchives")
        var prompted=0
        let cancelled=many.closeOthers(except:selected,confirmation:{ count in prompted=count;return false })
        try check("Cancel closing multiple tabs leaves every tab and saved session unchanged",!cancelled && prompted == 5 && many.tabs.map(\.id) == ids && many.selectedID == selected && d.stringArray(forKey:"sessionArchives") == sessionBefore)
        let accepted=many.closeOthers(except:selected,confirmation:{ _ in true })
        try check("Confirm closing other tabs preserves the requested active tab",accepted && many.tabs.map(\.id) == [selected] && many.selectedID == selected)
        many.tabs=(0..<3).map { _ in ArchiveTab() };many.selectedID=many.tabs[0].id;prompted=0
        _=many.closeOthers(except:many.tabs[0].id,confirmation:{ _ in prompted += 1;return false })
        try check("Closing fewer than three tabs does not prompt",prompted == 0 && many.tabs.count == 1)
        closing["confirmCloseMany"]="false";closing.save(defaults:d);many.tabs=(0..<5).map { _ in ArchiveTab() };many.selectedID=many.tabs[0].id
        _=many.closeOthers(except:many.tabs[0].id,confirmation:{ _ in prompted += 1;return false })
        try check("Disabling multiple-tab confirmation bypasses only that prompt",prompted == 0 && many.tabs.count == 1)
        try check("Quit confirmation threshold includes three tabs but excludes two",BrowserActionPolicy.shouldConfirmClosing(3,preferences:.factory) && !BrowserActionPolicy.shouldConfirmClosing(2,preferences:.factory) && !BrowserActionPolicy.shouldConfirmClosing(20,preferences:closing))
        let script=tmp.appendingPathComponent("test.COMMAND");try Data("# synthetic fixture; never executed".utf8).write(to:script)
        var openPrompt=0
        try check("Cancelling executable opening refuses launch",!BrowserActionPolicy.approveOpening(script,preferences:.factory,confirmation:{ _ in openPrompt += 1;return false }) && openPrompt == 1)
        try check("Explicit approval permits the guarded opening",BrowserActionPolicy.approveOpening(script,preferences:.factory,confirmation:{ _ in true }))
        let plain=tmp.appendingPathComponent("Tài liệu.txt");try Data("Văn bản bình thường".utf8).write(to:plain)
        try check("Normal Unicode documents open without executable prompts",BrowserActionPolicy.approveOpening(plain,preferences:.factory,confirmation:{ _ in openPrompt += 1;return false }) && openPrompt == 1)
        for (name,magic) in [("script-without-extension",[UInt8]("#!/".utf8)),("native-binary",[0xcf,0xfa,0xed,0xfe]),("windows.bin",[0x4d,0x5a,0,0]),("linux.bin",[0x7f,0x45,0x4c,0x46])] {
            let file=tmp.appendingPathComponent(name);try Data(magic).write(to:file)
            try check("Executable detection includes \(name) without a known suffix",BrowserActionPolicy.isExecutableOrScript(file))
        }
        var opening=BrowserPreferences.factory;opening["confirmExecutable"]="false"
        try check("Executable prompt preference can be disabled without affecting document opens",BrowserActionPolicy.approveOpening(script,preferences:opening,confirmation:{ _ in false }))
        var warning=BrowserPreferences.factory;warning["largeExtract"]="1"
        let boundary=ArchiveEntry(path:"large.bin",isDirectory:false,size:1_000_000_000,compressedSize:1)
        var over=boundary;over.size += 1
        try check("Large extraction warning uses a strict decimal GB threshold",BrowserActionPolicy.largeExtractionSize([boundary],preferences:warning) == nil && BrowserActionPolicy.largeExtractionSize([over],preferences:warning) == 1_000_000_001)
        let directory=ArchiveEntry(path:"folder",isDirectory:true,size:.max,compressedSize:0)
        try check("Directory metadata does not inflate extraction estimates",BrowserActionPolicy.largeExtractionSize([directory,boundary],preferences:warning) == nil)
        var huge=over;huge.size = .max
        try check("Overflow in declared archive sizes saturates safely",BrowserActionPolicy.largeExtractionSize([huge,over],preferences:warning) == UInt64.max)
        warning["largeExtract"]="off"
        try check("Disabled large extraction warning ignores even large declared sizes",BrowserActionPolicy.largeExtractionSize([huge],preferences:warning) == nil)
        warning["largeExtract"]="5"
        try check("Saved 5 GB threshold differs from 1 GB",BrowserActionPolicy.largeExtractionSize([over],preferences:warning) == nil)
        let small=ArchiveEntry(path:"small.txt",isDirectory:false,size:5,compressedSize:5)
        warning["largeExtract"]="1"
        try check("Selected extraction estimates only the expanded selection",BrowserActionPolicy.largeExtractionSize(ExtractionPlan.expandedEntries(all:[small,over],selectedPaths:[small.path]),preferences:warning) == nil)
        var notifications=BrowserPreferences.factory
        try check("Completion notifications are gated while the app is active",!BrowserActionPolicy.shouldNotifyCompletion(preferences:notifications,isAppActive:true))
        try check("Completion notifications are enabled for background completion",BrowserActionPolicy.shouldNotifyCompletion(preferences:notifications,isAppActive:false))
        notifications["notifyDone"]="false"
        try check("Disabling notifications suppresses foreground and background delivery",!BrowserActionPolicy.shouldNotifyCompletion(preferences:notifications,isAppActive:false) && !BrowserActionPolicy.shouldNotifyCompletion(preferences:notifications,isAppActive:true))
        let closeField=BrowserPreferences.fields.first { $0.id == "confirmCloseMany" }!
        try check("Settings search matches Vietnamese without accents",SettingsCatalog.matches(closeField,query:"dong nhieu"))
        try check("Settings search accepts English labels in Vietnamese UI",SettingsCatalog.matches(closeField,query:"closing multiple",english:{ $0 == closeField.title ? "Confirm closing multiple tabs":$0 }))
        try check("Settings search rejects missing terms and supports combined keywords",!SettingsCatalog.matches(closeField,query:"nonexistent") && SettingsCatalog.matches(closeField,query:"TAB dong"))
        guard let reader=model.readerSnapshot() else { throw Failure(message:"No reader") }
        let target=tmp.appendingPathComponent("preserved")
        let result=try await ExtractionService.run(reader:reader,archiveURL:fixture,allEntries:model.allEntries,
            options:ExtractionOptions(selectedPaths:["Hello.txt"],destination:target,createEnclosingFolder:false,conflictPolicy:.ask,reveal:false,preserveDates:true),cancelled:{false},progress:{_,_ in})
        let date=try FileManager.default.attributesOfItem(atPath:target.appendingPathComponent("Hello.txt").path)[.modificationDate] as! Date
        try check("Preserve date uses archive metadata",abs(date.timeIntervalSince(model.entry(for:"Hello.txt")!.modifiedDate!)) < 3)
        let noDate=tmp.appendingPathComponent("fresh-date")
        _=try await ExtractionService.run(reader:reader,archiveURL:fixture,allEntries:model.allEntries,
            options:ExtractionOptions(selectedPaths:["Hello.txt"],destination:noDate,createEnclosingFolder:false,conflictPolicy:.ask,reveal:false,preserveDates:false),cancelled:{false},progress:{_,_ in})
        let nowDate=try FileManager.default.attributesOfItem(atPath:noDate.appendingPathComponent("Hello.txt").path)[.modificationDate] as! Date
        try check("Disabling preserve dates assigns extraction time",abs(nowDate.timeIntervalSinceNow)<30)
        var report=result.report;report.dateStyle="iso"
        try check("ISO report dates are explicit and UTF-8 safe",report.rendered(csv:true).contains("T") && report.rendered(csv:true).contains("Hello.txt"))
        report.dateStyle="locale"
        try check("Locale date option changes rendered timestamps",report.timestamp(Date(timeIntervalSince1970:0)) != OperationReport.timestamp(Date(timeIntervalSince1970:0)))
        let leased=tmp.appendingPathComponent("leased");try FileManager.default.createDirectory(at:leased,withIntermediateDirectories:true)
        guard let liveApp=NSWorkspace.shared.runningApplications.first(where:{$0.bundleIdentifier == "com.apple.finder"}) else { throw Failure(message:"Finder must be running for lease integration check") }
        TemporaryDocumentLease.update(leased,running:liveApp)
        try check("A live document lease protects its cache tree",TemporaryDocumentLease.isProtected(leased))
        let old=tmp.appendingPathComponent("old");try FileManager.default.createDirectory(at:old,withIntermediateDirectories:true)
        let lease=old.appendingPathComponent(".viezip-open-lease-dead")
        try Data("{\"pid\":2147483647,\"launched\":0,\"pending\":-100}".utf8).write(to:lease)
        try check("A dead process cannot retain an expired cache lease",!TemporaryDocumentLease.isProtected(old))
        let cleanRoot=tmp.appendingPathComponent("janitor-root")
        let active=cleanRoot.appendingPathComponent("VieZip-active"),expired=cleanRoot.appendingPathComponent("VieZip-expired"),unrelated=cleanRoot.appendingPathComponent("unrelated-data")
        for directory in [active,expired,unrelated] { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true);try Data("test".utf8).write(to:directory.appendingPathComponent("file"));try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:0)],ofItemAtPath:directory.path) }
        TemporaryDocumentLease.update(active,running:liveApp)
        TempJanitor.cleanup(in:cleanRoot,maxAge:0,budget:0)
        try check("Cleanup keeps live documents and unrelated files",FileManager.default.fileExists(atPath:active.path) && FileManager.default.fileExists(atPath:unrelated.path))
        try check("Cleanup removes only expired app-owned files",!FileManager.default.fileExists(atPath:expired.path))
        let legacyRoot=tmp.appendingPathComponent("janitor-legacy")
        let legacyExpired=legacyRoot.appendingPathComponent("ZipBrowser-extract-old"),legacyChild=legacyRoot.appendingPathComponent("ZipBrowser/case-1234"),legacyLeased=legacyRoot.appendingPathComponent("ZipBrowser/case-live")
        for directory in [legacyExpired,legacyChild,legacyLeased] { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true);try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:0)],ofItemAtPath:directory.path) }
        TemporaryDocumentLease.update(legacyLeased,running:liveApp)
        try FileManager.default.moveItem(at:legacyLeased.appendingPathComponent(".viezip-open-lease-\(liveApp.processIdentifier)"),to:legacyLeased.appendingPathComponent(".zipbrowser-open-lease-\(liveApp.processIdentifier)"))
        try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:0)],ofItemAtPath:legacyLeased.path)
        TempJanitor.cleanup(in:legacyRoot,maxAge:0,budget:0)
        try check("Cleanup also removes expired files left by the ZipBrowser name",!FileManager.default.fileExists(atPath:legacyExpired.path) && !FileManager.default.fileExists(atPath:legacyChild.path))
        try check("A live ZipBrowser-era lease still protects its cache",FileManager.default.fileExists(atPath:legacyLeased.path))
        let migrationSuite="VieZip.SettingsChecks.migration.\(UUID().uuidString)";let legacyDefaults=UserDefaults(suiteName:migrationSuite)!
        defer { legacyDefaults.removePersistentDomain(forName:migrationSuite) }
        legacyDefaults.set("en",forKey:"appLanguage")
        PreferenceMigration.importFromZipBrowser(into:legacyDefaults,ownDomain:migrationSuite,legacy:["appLanguage":"vi","sessionArchives":["/case (1).zip"],"browserSidebarWidth":240])
        try check("ZipBrowser settings migrate without overwriting VieZip values",legacyDefaults.string(forKey:"appLanguage") == "en" && legacyDefaults.stringArray(forKey:"sessionArchives") == ["/case (1).zip"] && legacyDefaults.double(forKey:"browserSidebarWidth") == 240)
        legacyDefaults.removeObject(forKey:"sessionArchives")
        PreferenceMigration.importFromZipBrowser(into:legacyDefaults,ownDomain:migrationSuite,legacy:["sessionArchives":["/again.zip"]])
        try check("ZipBrowser settings migrate only once",legacyDefaults.object(forKey:"sessionArchives") == nil)
        let thumbs=tmp.appendingPathComponent("thumbs");try FileManager.default.createDirectory(at:thumbs,withIntermediateDirectories:true)
        for i in 0..<3 { let file=thumbs.appendingPathComponent("\(i).png");try Data(repeating:0,count:4).write(to:file);try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:Double(i))],ofItemAtPath:file.path) }
        ThumbDiskCache.evictIfNeeded(dir:thumbs,budget:8)
        try check("Thumbnail budget evicts least-recently-used files first",!FileManager.default.fileExists(atPath:thumbs.appendingPathComponent("0.png").path) && FileManager.default.fileExists(atPath:thumbs.appendingPathComponent("2.png").path))
        let thumbStore=tmp.appendingPathComponent("thumb-store");try FileManager.default.createDirectory(at:thumbStore,withIntermediateDirectories:true)
        ThumbDiskCache.overrideDirectory=thumbStore;defer { ThumbDiskCache.overrideDirectory=nil }
        func bitmap(alpha:Bool)->NSImage {
            let context=CGContext(data:nil,width:64,height:48,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(red:0.2,green:0.5,blue:0.8,alpha:alpha ? 0.5 : 1));context.fill(CGRect(x:0,y:0,width:64,height:48))
            return NSImage(cgImage:context.makeImage()!,size:NSSize(width:64,height:48))
        }
        ThumbDiskCache.store(bitmap(alpha:false),forKey:"opaque");ThumbDiskCache.store(bitmap(alpha:true),forKey:"alpha")
        try check("Opaque thumbnails are stored as JPEG and transparent ones as PNG",FileManager.default.fileExists(atPath:thumbStore.appendingPathComponent("opaque.jpg").path) && FileManager.default.fileExists(atPath:thumbStore.appendingPathComponent("alpha.png").path))
        let pngData=NSBitmapImageRep(data:bitmap(alpha:false).tiffRepresentation!)!.representation(using:.png,properties:[:])!
        func legacy(_ name:String,age:TimeInterval)throws->(URL,Date) {
            let url=thumbStore.appendingPathComponent(name+".png");try pngData.write(to:url)
            let stamp=Date(timeIntervalSinceNow:-age);try FileManager.default.setAttributes([.modificationDate:stamp],ofItemAtPath:url.path);return (url,stamp)
        }
        func modified(_ url:URL)->Date? { (try? url.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate }
        let (recentURL,recentStamp)=try legacy("legacy-recent",age:3600)
        let recent=ThumbDiskCache.image(forKey:"legacy-recent")
        try check("Thumbnails cached as PNG by earlier builds are read from disk at their stored size",recent?.size == NSSize(width:64,height:48))
        try check("Recent thumbnail reads do not rewrite the access date",modified(recentURL).map { abs($0.timeIntervalSince(recentStamp)) < 1 } == true)
        let (oldURL,oldStamp)=try legacy("legacy-old",age:3*86_400)
        _=ThumbDiskCache.image(forKey:"legacy-old")
        try check("Thumbnails unused for over a day are touched for LRU eviction",modified(oldURL).map { $0.timeIntervalSince(oldStamp) > 86_400 } == true)
        var background=BrowserPreferences.factory;background["focusNew"]="false";background["newTabPosition"]="after";background.save(defaults:d)
        let copy=tmp.appendingPathComponent("second.zip");try source.write(to:copy)
        let beforeID=workspace.selectedID;workspace.open(urls:[copy])
        try check("New tabs honor background focus and insertion position",workspace.selectedID == beforeID && workspace.tabs.count == 2 && workspace.tabs[1].openingURL == copy)
        workspace.open(urls:[copy])
        try check("Opening an existing tab still focuses it",workspace.selectedTab?.openingURL == copy && workspace.tabs.count == 2)
        workspace.selectedID=beforeID;_ = workspace.openExternal(urls:[copy])
        try check("Finder opening takes focus even when new tabs normally stay in background",workspace.selectedTab?.openingURL == copy)
        for _ in 0..<500 { if workspace.tabs.allSatisfy({!$0.model.isLoading}) { break };try await Task.sleep(for:.milliseconds(10)) }
        try ExtractionPlan.validate("~$Office.docx")
        try check("Office lock filenames are valid literal archive paths",true)
        var rejectedHome=false
        do { try ExtractionPlan.validate("~/escape.txt") } catch { rejectedHome=true }
        try check("Home-style paths remain rejected",rejectedHome)
        let complete=tmp.appendingPathComponent("all-including-office")
        let completeResult=try await ExtractionService.run(reader:reader,archiveURL:fixture,allEntries:model.allEntries,
            options:ExtractionOptions(selectedPaths:nil,destination:complete,createEnclosingFolder:false,conflictPolicy:.ask,reveal:false,preserveDates:true),cancelled:{false},progress:{_,_ in})
        let officeBytes=try Data(contentsOf:complete.appendingPathComponent("~$Office.docx"))
        try check("Extract All keeps hidden macOS and Office bytes despite browser filters",officeBytes == Data("temporary".utf8) && FileManager.default.fileExists(atPath:complete.appendingPathComponent("__MACOSX/._Hello.txt").path) && completeResult.completed > 80)
        let finalSource=try Data(contentsOf:fixture)
        try check("Read, search and extraction preserve exact source bytes",finalSource == source)
        let url=URL(fileURLWithPath:CommandLine.arguments[2]);try JSONSerialization.data(withJSONObject:rows,options:[.prettyPrinted,.sortedKeys]).write(to:url)
        print("SETTINGS: \(rows.count) PASS")
    }
}
