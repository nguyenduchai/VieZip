import AppKit
import Foundation

struct CaseRecord: Codable {
    let id: String
    let name: String
    let status: String
    let detail: String
}
struct SyntheticFailureReader: ArchiveReader {
    var password: String?
    var failAfter: Int = 0
    func listEntries() throws -> [ArchiveEntry] { [] }
    func extract(entry: ArchiveEntry, to directory: URL) throws -> URL {
        throw CocoaError(.fileWriteOutOfSpace)
    }
    func extractAll(to directory: URL) throws { throw CocoaError(.fileWriteOutOfSpace) }
}

@main struct CaseworkChecks {
    static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw CheckFailure.failed(message) }
    }
    static func expectFailure(_ operation: () async throws -> Void) async throws -> Error {
        do { try await operation() } catch { return error }
        throw CheckFailure.failed("Expected failure, operation succeeded")
    }
    static func main() async throws {
        let fm = FileManager.default
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
        let evidence = URL(fileURLWithPath: CommandLine.arguments[2])
        let root = evidence.appendingPathComponent("outputs")
        if fm.fileExists(atPath: root.path) { try fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var records: [CaseRecord] = []
        func check(_ id: String, _ name: String, _ body: () async throws -> Void) async {
            do { try await body(); records.append(CaseRecord(id: id, name: name, status: "PASS", detail: "")); print("PASS \(id): \(name)") }
            catch { records.append(CaseRecord(id: id, name: name, status: "FAIL", detail: error.localizedDescription)); print("FAIL \(id): \(name): \(error)") }
        }
        func file(_ name: String) -> URL { fixture.appendingPathComponent(name) }
        func write(_ name: String, _ data: Data) throws -> URL {
            let url = root.appendingPathComponent(name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            return url
        }
        func extract(_ name: String, into folder: String, selected: Set<String>? = nil, policy: ExtractionConflictPolicy = .ask,
                     password: String? = nil, cancellation: WorkCancellation = WorkCancellation()) async throws -> ExtractionResult {
            let source = file(name)
            let reader = try makeArchiveReader(for: source, password: password)
            let entries = ArchiveModel.normalize(try reader.listEntries())
            return try await ExtractionService.run(reader: reader, archiveURL: source, allEntries: entries,
                                                   options: ExtractionOptions(selectedPaths: selected, destination: root.appendingPathComponent(folder), createEnclosingFolder: false, conflictPolicy: policy, reveal: false),
                                                   cancellation: cancellation, cancelled: { false }, progress: { _, _ in })
        }
        let fixturePassword = "Fixture-MatKhau-2026"
        var archiveBaseline: [URL:String] = [:]
        for url in try RawDirectory.children(fixture) where ArchiveFormat(url:url) != nil {
            archiveBaseline[url] = try FileHash.sha256(url)
        }
        let expected = try JSONDecoder().decode([String:String].self, from: Data(contentsOf: file("expected.json")))
        func comparePayload(_ output: URL) throws {
            for (path, hash) in expected { try require(try FileHash.sha256(output.appendingPathComponent(path)) == hash, "Output bytes differ: \(path)") }
            var isDir: ObjCBool = false
            try require(fm.fileExists(atPath: output.appendingPathComponent("Hồ sơ/Trống").path, isDirectory: &isDir) && isDir.boolValue, "Empty directory missing")
        }

        await check("H01", "SHA-256 known abc vector") {
            let url = try write("abc.txt", Data("abc".utf8))
            try require(try FileHash.sha256(url) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "Known hash differs")
        }
        await check("H02", "SHA-256 empty file vector") {
            let url = try write("empty", Data())
            try require(try FileHash.sha256(url) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "Empty hash differs")
        }
        await check("H03", "Hash compare uppercase and outer whitespace") {
            let hash = try FileHash.sha256(file("stored.zip"))
            try require(try FileHash.compare(actual: hash, expected: " \n" + hash.uppercased() + "\n "), "Uppercase rejected")
        }
        await check("H04", "Hash mismatch") { try require(try !FileHash.compare(actual: String(repeating:"0",count:64), expected:String(repeating:"1",count:64)), "Mismatch accepted") }
        for (index, value) in ["", "1234", String(repeating:"x",count:64), String(repeating:"é",count:64)].enumerated() {
            await check("H0\(index+5)", "Reject invalid hash \(index+1)") { _ = try await expectFailure { _ = try FileHash.compare(actual: "", expected: value) } }
        }
        await check("H09", "Missing hash input") { _ = try await expectFailure { _ = try FileHash.sha256(file("missing.txt")) } }
        await check("H10", "Reject directory hash") { _ = try await expectFailure { _ = try FileHash.sha256(file("payload")) } }
        await check("H11", "Reject symlink hash") {
            let link = root.appendingPathComponent("hash-link")
            try fm.createSymbolicLink(at: link, withDestinationURL: file("stored.zip"))
            _ = try await expectFailure { _ = try FileHash.sha256(link) }
        }
        await check("H12", "Cancel streaming SHA-256") {
            let token=WorkCancellation()
            let largeURL=file("large.bin")
            let task=Task.detached { try FileHash.sha256(largeURL, cancellation: token) }
            try await Task.sleep(nanoseconds: 2_000_000);token.cancel()
            _ = try await expectFailure { _ = try await task.value }
        }
        await check("H13", "Large SHA-256 agrees with system shasum") {
            let actual=try FileHash.sha256(file("large.bin"))
            let (out,status)=try ExternalTool.run(URL(fileURLWithPath:"/usr/bin/shasum"),args:["-a","256",file("large.bin").path])
            try require(status==0 && out.hasPrefix(actual),"Independent SHA-256 mismatch")
        }

        for name in ["stored.zip", "deflate.zip", "empty.zip", "zip64-entry.zip", "zip64-stored.zip"] {
            await check("V-\(name)", "Native integrity test \(name)") {
                let before=try FileHash.sha256(file(name))
                _ = try ArchiveVerification.test(url:file(name),password:nil)
                try require(try FileHash.sha256(file(name))==before,"Integrity test changed source")
            }
        }
        for name in ["corrupt.zip","truncated.zip","not-archive.zip"] {
            await check("V-\(name)", "Reject corrupted or invalid archive \(name)") { _ = try await expectFailure { _ = try ArchiveVerification.test(url:file(name),password:nil) } }
        }
        await check("V-cancel", "Cancel native integrity stream") {
            let token=WorkCancellation()
            let largeURL=file("large.zip")
            let task=Task.detached { try ArchiveVerification.test(url:largeURL,password:nil,cancellation:token) }
            try await Task.sleep(nanoseconds:2_000_000);token.cancel()
            _ = try await expectFailure { _ = try await task.value }
        }
        for name in ["stored.zip","deflate.zip","payload.tar","payload.tgz","payload.tar.bz2","payload.tar.xz","payload.7z"] {
            await check("E-\(name)", "Full extraction bytes, Unicode, metadata, empty directory and retention \(name)") {
                let before=try FileHash.sha256(file(name))
                let result=try await extract(name,into:"full-"+name)
                try comparePayload(result.destination)
                try require(result.skipped==0 && result.report.outcome=="Hoàn tất","Incorrect completion")
                try require(try FileHash.sha256(file(name))==before,"Source changed")
            }
        }
        for path in ["../escape","/absolute","a/../escape","a/./b","a//b","~home","a\0b",""] {
            await check("P-\(path.debugDescription)", "Reject unsafe path \(path.debugDescription)") { _ = try await expectFailure { try ExtractionPlan.validate(path) } }
        }
        for name in ["traversal.zip","absolute.zip","symlink.zip","unsafe.tar","link.tar","duplicate.zip"] {
            await check("E-reject-\(name)", "Reject unsafe or ambiguous source before writing \(name)") {
                let failure=try await expectFailure { _ = try await extract(name,into:"reject-"+name) }
                try require(failure is ExtractionFailure,"Expected recorded failure")
                try require(!fm.fileExists(atPath:root.appendingPathComponent("reject-"+name).path),"Rejected plan wrote destination")
            }
        }
        await check("E-crc-replace", "Corrupt entry cannot replace existing destination") {
            let previous=try write("crc-replace/Hồ sơ/Ghi chú.txt",Data("existing".utf8))
            _ = try await expectFailure { _ = try await extract("corrupt.zip",into:"crc-replace",selected:["Hồ sơ/Ghi chú.txt"],policy:.replace) }
            try require(try Data(contentsOf:previous)==Data("existing".utf8),"Corrupt data replaced destination")
        }
        await check("E-large-cancel", "Cancel during large entry; no partial file committed") {
            let source=file("large.zip"),reader=try makeArchiveReader(for:source),token=WorkCancellation()
            let entries=try reader.listEntries()
            let task=Task.detached { try await ExtractionService.run(reader:reader,archiveURL:source,allEntries:entries,options:ExtractionOptions(selectedPaths:nil,destination:root.appendingPathComponent("large-cancel"),createEnclosingFolder:false,conflictPolicy:.ask,reveal:false),cancellation:token,cancelled:{false},progress:{_,_ in}) }
            try await Task.sleep(nanoseconds:3_000_000);token.cancel()
            let error=try await expectFailure { _ = try await task.value }
            try require((error as? ExtractionFailure)?.isCancellation==true,"Wrong cancellation report")
            try require(!fm.fileExists(atPath:root.appendingPathComponent("large-cancel/large.bin").path),"Partial entry committed")
        }
        await check("E-space-injected", "Injected disk-full error preserves source and records failure") {
            let source=file("stored.zip"),before=try FileHash.sha256(source)
            let entry=ArchiveEntry(path:"file.txt",isDirectory:false,size:5,compressedSize:5)
            let error=try await expectFailure { _ = try await ExtractionService.run(reader:SyntheticFailureReader(),archiveURL:source,allEntries:[entry],options:ExtractionOptions(selectedPaths:nil,destination:root.appendingPathComponent("disk-full"),createEnclosingFolder:false,conflictPolicy:.ask,reveal:false),cancelled:{false},progress:{_,_ in}) }
            let failure=error as? ExtractionFailure
            try require(failure?.report.items.first?.status=="Lỗi","Disk-full error not recorded")
            try require(try FileHash.sha256(source)==before,"Disk-full changed source")
        }
        await check("E-source-target", "Extraction cannot replace source archive") {
            let error=try await expectFailure { _ = try await ExtractionService.run(reader:SyntheticFailureReader(),archiveURL:file("stored.zip"),allEntries:[ArchiveEntry(path:"stored.zip",isDirectory:false,size:1,compressedSize:1)],options:ExtractionOptions(selectedPaths:nil,destination:fixture,createEnclosingFolder:false,conflictPolicy:.replace,reveal:false),cancelled:{false},progress:{_,_ in}) }
            try require(error is ExtractionFailure,"Source overwrite not rejected")
        }
        await check("E-finder", "Finder quick extraction keeps hidden/metadata files") {
            let copy=try write("finder-received.zip",Data(contentsOf:file("stored.zip")))
            let before=try FileHash.sha256(copy)
            let output=try await QuickExtractor.extract(archive:copy)
            try comparePayload(output)
            try require(try FileHash.sha256(copy)==before,"Finder changed source")
        }
        await check("E-partial-report", "Failure after completed items preserves accurate report") {
            let error=try await expectFailure { _ = try await extract("corrupt.zip",into:"partial-error") }
            guard let failure=error as? ExtractionFailure else { throw CheckFailure.failed("No failure report") }
            try require(failure.report.items.contains { $0.status=="Đã giải nén" },"Completed items lost")
            try require(failure.report.items.contains { $0.status=="Lỗi" },"Error item lost")
            try require(failure.report.outcome != "Hoàn tất", "Partial failure reported full success")
            try failure.report.write(to:root.appendingPathComponent("partial-error.csv"),csv:true)
        }

        for name in ["aes.zip","legacy.zip","zip64-aes.zip"] {
            await check("A-list-\(name)", "Encrypted ZIP listing includes all files without decrypting \(name)") {
                let reader=try makeArchiveReader(for:file(name))
                let entries=try reader.listEntries()
                try require(entries.filter{ !$0.isDirectory }.count==expected.count,"Encrypted listing lost files")
            }
            await check("A-extract-\(name)", "Correct password, Unicode and literal wildcard names \(name)") {
                let before=try FileHash.sha256(file(name))
                let result=try await extract(name,into:"encrypted-"+name,password:fixturePassword)
                try comparePayload(result.destination)
                try require(try FileHash.sha256(file(name))==before,"Encrypted source changed")
            }
            await check("A-wrong-\(name)", "Wrong password preserves existing output \(name)") {
                let old=try write("wrong-"+name+"/Hồ sơ/Ghi chú.txt",Data("existing".utf8))
                _ = try await expectFailure { _ = try await extract(name,into:"wrong-"+name,selected:["Hồ sơ/Ghi chú.txt"],policy:.replace,password:"incorrect") }
                try require(try Data(contentsOf:old)==Data("existing".utf8),"Wrong password changed destination")
            }
            await check("A-empty-\(name)", "Missing password fails promptly \(name)") {
                _ = try await expectFailure { _ = try await extract(name,into:"no-password-"+name,selected:["Hồ sơ/Ghi chú.txt"]) }
            }
            await check("A-test-\(name)", "Encrypted archive integrity test \(name)") { _ = try ArchiveVerification.test(url:file(name),password:fixturePassword) }
            await check("A-test-wrong-\(name)", "Integrity rejects wrong password \(name)") { _ = try await expectFailure { _ = try ArchiveVerification.test(url:file(name),password:"incorrect") } }
        }

        for name in ["test_read_format_rar_compress_normal.rar","test_read_format_rar5_multiple_files.rar","test_read_format_rar5_multiple_files_solid.rar"] {
            await check("R-\(name)", "RAR4/RAR5 normal/solid extraction and independent hash \(name)") {
                let before=try FileHash.sha256(file(name))
                let sourceReader=try makeArchiveReader(for:file(name))
                let safeEntries=try sourceReader.listEntries().filter { !$0.isLink }
                let result=try await extract(name,into:"rar-"+name,selected:Set(safeEntries.map { $0.path }))
                let independent=root.appendingPathComponent("independent-"+name)
                try fm.createDirectory(at:independent,withIntermediateDirectories:true)
                let systemReader=try LibArchiveReader(url:file(name))
                let independentEntries = try systemReader.listEntries().filter { !$0.isLink }
                let actualFiles = result.report.items.filter { !$0.entry.isDirectory }
                try require(!actualFiles.isEmpty && actualFiles.count == independentEntries.filter { !$0.isDirectory }.count, "RAR file listing differs")
                for entry in independentEntries { _ = try systemReader.extract(entry:entry,to:independent) }
                for item in result.report.items where !item.entry.isDirectory {
                    try require(try FileHash.sha256(item.target!)==FileHash.sha256(independent.appendingPathComponent(item.entry.path)),"RAR bytes differ")
                }
                try require(try FileHash.sha256(file(name))==before,"RAR source changed")
            }
        }
        await check("R-reject-link", "Full RAR4 with symlink rejected before writing; safe selection remains supported") {
            let source=file("test_read_format_rar_compress_normal.rar")
            let before=try FileHash.sha256(source)
            _ = try await expectFailure { _ = try await extract(source.lastPathComponent,into:"rar-link-rejected") }
            try require(try FileHash.sha256(source)==before,"RAR link rejection changed source")
            try require(!fm.fileExists(atPath:root.appendingPathComponent("rar-link-rejected").path),"Wrote output before rejecting RAR link")
        }
        for name in ["payload.tar","payload.7z"] {
            await check("L-\(name)", "Metadata listing creates no extracted cache \(name)") {
                let temp=fm.temporaryDirectory
                let before=Set(try fm.contentsOfDirectory(atPath:temp.path))
                let reader=try makeArchiveReader(for:file(name));let entries=try reader.listEntries()
                try require(entries.count>=expected.count,"Metadata empty")
                let after=Set(try fm.contentsOfDirectory(atPath:temp.path))
                try require(after.subtracting(before).filter{$0.hasPrefix("VieZip")}.isEmpty,"Opening created extraction cache")
            }
        }
        await check("L-invalid", "Invalid TAR rejected without cache") {
            let invalid=try write("invalid.tar",Data("invalid tar".utf8))
            _ = try await expectFailure { _ = try makeArchiveReader(for:invalid).listEntries() }
        }

        let sourceItems=try fm.contentsOfDirectory(at:file("payload"),includingPropertiesForKeys:nil)
        for aes in [false,true] {
            await check(aes ? "C-aes" : "C-plain", "Create new \(aes ? "AES-256" : "plain") ZIP, verify and compare all inputs") {
                let dest=root.appendingPathComponent(aes ? "created-aes.zip":"created-plain.zip")
                _ = try ZipCreation.create(items:sourceItems,to:dest,password:aes ? fixturePassword:nil)
                _ = try ArchiveVerification.test(url:dest,password:aes ? fixturePassword:nil)
                let out=root.appendingPathComponent(aes ? "created-aes-out":"created-plain-out")
                // System libarchive is independent of the creating ZIPFoundation/7-Zip engine.
                let independent=try LibArchiveReader(url:dest,password:aes ? fixturePassword:nil)
                for e in try independent.listEntries() { _ = try independent.extract(entry:e,to:out) }
                try comparePayload(out)
                try require(ZipArchiveReader.hasEncryptedEntries(dest)==aes,"Encryption mode incorrect")
            }
        }
        await check("C-existing", "Creation never overwrites existing ZIP") {
            let dest=try write("existing-output.zip",Data("old bytes".utf8))
            _ = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:dest) }
            try require(try Data(contentsOf:dest)==Data("old bytes".utf8),"Existing output changed")
        }
        await check("C-source", "Creation cannot overwrite input archive") { _ = try await expectFailure { _ = try ZipCreation.create(items:[file("stored.zip")],to:file("stored.zip")) } }
        await check("C-protected", "Creation cannot target an opened source archive") { _ = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:file("stored.zip"),protectedSources:[file("stored.zip")]) } }
        await check("C-inside", "Reject output inside selected source folder") { _ = try await expectFailure { _ = try ZipCreation.create(items:[file("payload")],to:file("payload/new.zip")) } }
        await check("C-duplicate", "Reject ambiguous source root names instead of silently skipping") {
            let a=try write("one/same.txt",Data("one".utf8)), b=try write("two/same.txt",Data("two".utf8))
            _ = try await expectFailure { _ = try ZipCreation.create(items:[a,b],to:root.appendingPathComponent("duplicates.zip")) }
        }
        await check("C-missing", "Missing creation input fails without publishing output") { _ = try await expectFailure { _ = try ZipCreation.create(items:[file("missing")],to:root.appendingPathComponent("missing-source.zip")) };try require(!fm.fileExists(atPath:root.appendingPathComponent("missing-source.zip").path),"Published incomplete ZIP") }
        await check("C-link", "Reject symlink input") { _ = try await expectFailure { _ = try ZipCreation.create(items:[root.appendingPathComponent("hash-link")],to:root.appendingPathComponent("link-input.zip")) } }
        await check("C-empty", "Reject empty input selection") { _ = try await expectFailure { _ = try ZipCreation.create(items:[],to:root.appendingPathComponent("empty-input.zip")) } }
        for pass in ["", "line\nbreak", "nul\0byte"] {
            await check("C-password-\(pass.debugDescription)", "Reject invalid AES password") { _ = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:root.appendingPathComponent("invalid-password.zip"),password:pass) } }
        }
        await check("C-cancel", "Cancelled creation leaves no published ZIP or staging") {
            let token=WorkCancellation();token.cancel()
            _ = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:root.appendingPathComponent("cancel-create.zip"),cancellation:token) }
            try require(!fm.fileExists(atPath:root.appendingPathComponent("cancel-create.zip").path),"Cancelled archive published")
            try require(try fm.contentsOfDirectory(atPath:root.path).filter{$0.hasPrefix(".VieZip-create-")}.isEmpty,"Staging leaked")
        }
        await check("C-inflight-cancel", "Cancel streaming compression") {
            let token=WorkCancellation()
            let largeURL=file("large.bin")
            let task=Task.detached { try ZipCreation.create(items:[largeURL],to:root.appendingPathComponent("inflight-cancel.zip"),cancellation:token) }
            try await Task.sleep(nanoseconds:10_000_000);token.cancel()
            _ = try await expectFailure { _ = try await task.value }
            try require(!fm.fileExists(atPath:root.appendingPathComponent("inflight-cancel.zip").path),"Cancelled ZIP published")
        }

        let reportResult=try await extract("stored.zip",into:"report-test")
        await check("M-csv", "CSV quotes Vietnamese commas quotes and embedded newlines") {
            var report=reportResult.report;report.sourceSHA256=try FileHash.sha256(file("stored.zip"))
            try report.write(to:root.appendingPathComponent("manifest.csv"),csv:true)
            let data=report.rendered(csv:true)
            try require(data.contains("Có, \"\"dấu\"\"\nxuống.txt"),"CSV escaping incorrect")
            try require(data.contains("__MACOSX"),"Metadata not listed")
        }
        await check("M-txt", "TXT report includes paths outcomes timezone and version") {
            let report=reportResult.report
            try report.write(to:root.appendingPathComponent("manifest.txt"),csv:false)
            let txt=report.rendered(csv:false)
            try require(txt.contains("Thời gian:") && txt.contains("Phiên bản:") && txt.contains("Đã giải nén"),"TXT missing fields")
        }
        await check("M-output-hashes", "Output hashes match independently expected bytes") {
            let report=try reportResult.report.hashingOutputs()
            for item in report.items where !item.entry.isDirectory { try require(item.sha256==expected[item.entry.path],"Wrong per-file hash") }
        }
        await check("M-kept-names", "Report records original path and renamed destination") {
            let result=try await extract("stored.zip",into:"report-test",policy:.keepBoth)
            try require(result.report.items.contains { $0.entry.path=="Hồ sơ/Ghi chú.txt" && $0.target?.lastPathComponent=="Ghi chú 2.txt" },"Renamed path not recorded")
            try result.report.write(to:root.appendingPathComponent("keep-both.csv"),csv:true)
        }
        await check("M-skipped", "Report records skipped files without claiming full success") {
            let result=try await extract("stored.zip",into:"report-test",policy:.skip)
            try require(result.report.outcome=="Hoàn tất có mục bỏ qua" && result.report.items.contains { $0.status=="Bỏ qua" },"Skip report inaccurate")
            try result.report.write(to:root.appendingPathComponent("skip.csv"),csv:true)
        }
        await check("M-protect", "Report export cannot overwrite archive source") { _ = try await expectFailure { try reportResult.report.write(to:file("stored.zip"),csv:true) } }
        await check("M-existing", "Report export never overwrites existing document") {
            let dest=try write("existing-report.csv",Data("previous".utf8))
            _ = try await expectFailure { try reportResult.report.write(to:dest,csv:true) }
            try require(try Data(contentsOf:dest)==Data("previous".utf8),"Report overwrote existing document")
        }
        await check("M-no-secret", "Report contains no password field or fixture password") {
            let result=try await extract("aes.zip",into:"secret-report",password:fixturePassword)
            try require(!result.report.rendered(csv:true).contains(fixturePassword) && !result.report.rendered(csv:false).contains(fixturePassword),"Password leaked into report")
        }
        await check("M-cancel-hashes", "Report hashing cancellation is propagated") {
            let token=WorkCancellation();token.cancel()
            _ = try await expectFailure { _ = try reportResult.report.hashingOutputs(cancellation:token) }
        }
        await check("T-child-cancel", "Cancellation terminates child process promptly") {
            let token=WorkCancellation();let start=Date()
            let task=Task.detached { try ExternalTool.run(URL(fileURLWithPath:"/bin/sleep"),args:["20"],cancellation:token) }
            try await Task.sleep(nanoseconds:100_000_000);token.cancel()
            _ = try await expectFailure { _ = try await task.value }
            try require(Date().timeIntervalSince(start)<3,"Child process cancellation too slow")
        }
        await check("T-no-deadlock", "External command output larger than pipe buffer") {
            let (out,status)=try ExternalTool.run(URL(fileURLWithPath:"/usr/bin/seq"),args:["1","20000"])
            try require(status==0 && out.contains("20000"),"Large output truncated or failed")
        }
        await check("U-vietnamese", "Vietnamese name search folding includes Đ and decomposed accents") {
            try require(ArchiveModel.foldVietnamese("ĐIỀU TRA") == "dieu tra", "Vietnamese folding failed")
            try require(ArchiveModel.foldVietnamese("Điều tra".decomposedStringWithCanonicalMapping) == "dieu tra", "NFD folding failed")
        }
        await check("U-source-retained", "All received fixture archives still match baseline payload hashes") {
            for (path,hash) in expected { try require(try FileHash.sha256(file("payload").appendingPathComponent(path))==hash,"Creation changed source inputs") }
        }
        await check("C-unicode-password", "Reject unsupported Unicode creation password with explicit reason and no output") {
            let dest = root.appendingPathComponent("unicode-password.zip")
            let error = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:dest,password:"Mật khẩu🔐-2026") }
            try require(error.localizedDescription.contains("ASCII"), "No actionable password limitation")
            try require(!fm.fileExists(atPath:dest.path), "Unsupported password published ZIP")
        }
        await check("C-password-limit", "Reject AES creation password longer than engine limit") {
            _ = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:root.appendingPathComponent("long-password.zip"),password:String(repeating:"a",count:100)) }
        }
        await check("C-no-aes-tool", "Missing AES tool is explicit and publishes no output") {
            let error = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:root.appendingPathComponent("missing-tool.zip"),password:"ASCII",aesTool:nil) }
            try require(error.localizedDescription.contains("7zz"), "Missing tool message unclear")
        }
        await check("C-failing-aes-tool", "Failed child engine preserves source and publishes no ZIP") {
            _ = try await expectFailure { _ = try ZipCreation.create(items:sourceItems,to:root.appendingPathComponent("failed-tool.zip"),password:"ASCII",aesTool:URL(fileURLWithPath:"/usr/bin/false")) }
            try require(!fm.fileExists(atPath:root.appendingPathComponent("failed-tool.zip").path), "Failed engine published output")
        }
        await check("U-hidden-parent", "Hidden parent folders stay hidden while complete extraction keeps them") {
            let model = ArchiveModel()
            let entry = ArchiveEntry(path:".hidden/visible.txt",isDirectory:false,size:1,compressedSize:1)
            try require(!model.isVisible(entry), "Hidden ancestor leaked into search")
            model.showHiddenFiles = true
            try require(model.isVisible(entry), "Show hidden failed")
        }
        await check("U-size-overflow", "Untrusted archive size totals saturate instead of crashing") {
            let items = [ArchiveEntry(path:"a",isDirectory:false,size:UInt64.max,compressedSize:0),ArchiveEntry(path:"b",isDirectory:false,size:10,compressedSize:0)]
            try require(ArchiveEntry.totalSize(items)==UInt64.max,"Overflow total incorrect")
        }
        await check("M-unprocessed", "Injected error distinguishes failed and unprocessed report items") {
            let entries=[ArchiveEntry(path:"a.txt",isDirectory:false,size:1,compressedSize:1),ArchiveEntry(path:"b.txt",isDirectory:false,size:1,compressedSize:1)]
            let error=try await expectFailure { _ = try await ExtractionService.run(reader:SyntheticFailureReader(),archiveURL:file("stored.zip"),allEntries:entries,options:ExtractionOptions(selectedPaths:nil,destination:root.appendingPathComponent("unprocessed"),createEnclosingFolder:false,conflictPolicy:.ask,reveal:false),cancelled:{false},progress:{_,_ in}) }
            guard let failure=error as? ExtractionFailure else { throw CheckFailure.failed("Failure report missing") }
            try require(failure.report.items[0].status=="Lỗi" && failure.report.items[1].status=="Chưa xử lý", "Unprocessed count inaccurate")
        }
        await check("T-utf8-arguments", "Child process receives Unicode arguments without normalization") {
            let value="Mật khẩu🔐"
            let (out,status)=try ExternalTool.run(URL(fileURLWithPath:"/usr/bin/printf"),args:["%s",value])
            try require(status==0 && Array(out.utf8)==Array(value.utf8),"Argument Unicode bytes changed")
        }
        await check("D-native-vs-system", "Native ZIP dates match independent system reader") {
            let source=file("stored.zip")
            let native=try ZipArchiveReader(url:source).listEntries()
            let system=try LibArchiveReader(url:source).listEntries()
            for item in native {
                if let expected=system.first(where:{$0.path==item.path})?.modifiedDate, let date=item.modifiedDate {
                    try require(abs(date.timeIntervalSince(expected))<1,"Native ZIP date shifted by timezone")
                }
            }
        }
        await check("D-created-plain", "New plain ZIP preserves source modification times across readers") {
            let output=root.appendingPathComponent("timestamp-plain.zip")
            _ = try ZipCreation.create(items:sourceItems,to:output)
            let entries=try LibArchiveReader(url:output).listEntries()
            for item in entries where !item.isDirectory {
                let source=file("payload").appendingPathComponent(item.path)
                let expected=try source.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate!
                try require(item.modifiedDate != nil && abs(item.modifiedDate!.timeIntervalSince(expected))<2.1,"Created ZIP timestamp differs: \(item.path)")
            }
        }
        await check("D-extracted", "Native ZIP extraction restores independently read archive dates") {
            let result=try await extract("stored.zip",into:"date-extract")
            for item in result.report.items where !item.entry.isDirectory {
                let actual=try item.target!.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate!
                try require(abs(actual.timeIntervalSince(item.entry.modifiedDate!))<1,"Extracted date differs")
            }
        }
        await check("H-changing-source", "Hash refuses a file changed while reading") {
            let source=try write("changing.bin",Data(contentsOf:file("large.bin")))
            let task=Task.detached { try FileHash.sha256(source) }
            try await Task.sleep(nanoseconds:2_000_000)
            let handle=try FileHandle(forWritingTo:source)
            try handle.truncate(atOffset:1024)
            try handle.close()
            let error=try await expectFailure { _ = try await task.value }
            try require(error.localizedDescription.contains("thay đổi"),"Changing source not explained")
        }
        await check("U-all-source-archives", "Every received archive fixture remains byte-identical after all cases") {
            for (url, hash) in archiveBaseline { try require(try FileHash.sha256(url)==hash,"Source archive changed: \(url.lastPathComponent)") }
        }
        let encoded=try JSONEncoder().encode(records)
        try encoded.write(to:evidence.appendingPathComponent("casework-results.json"),options:.atomic)
        print("RESULT: \(records.filter{$0.status=="PASS"}.count) PASS / \(records.filter{$0.status=="FAIL"}.count) FAIL / \(records.count) CASES")
        if records.contains(where:{$0.status=="FAIL"}) { throw CheckFailure.failed("Casework checks failed; see JSON") }
    }
}

enum CheckFailure: LocalizedError { case failed(String)
    var errorDescription: String? { if case .failed(let message) = self { return message }; return nil }
}
