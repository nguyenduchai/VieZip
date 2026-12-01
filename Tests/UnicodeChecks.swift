import AppKit
import Foundation

@main
struct UnicodeChecks {
    struct Expected: Decodable { let path: String; let directory: Bool; let dataHex: String }
    struct ActualArchive: Decodable { let path: String; let names: [String]; let sha256: String }
    enum Failure: Error { case failed(String) }
    static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure.failed(message) }
    }
    static func main() async throws {
        let fm = FileManager.default
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
        let evidence = URL(fileURLWithPath: CommandLine.arguments[2])
        let expected = try JSONDecoder().decode([String: [Expected]].self,
                                               from: Data(contentsOf: fixtures.appendingPathComponent("expected.json")))
        let output = fm.temporaryDirectory.appendingPathComponent("VieZip-unicode-\(UUID())")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: output) }
        var records: [[String: String]] = []
        func pass(_ name: String) { print("PASS: \(name)"); records.append(["case": name, "status": "PASS"]) }
        for name in expected.keys.sorted() where !["unsafe-unicode-extra.zip", "invalid-flagged.zip", "encrypted-filename-metadata.zip"].contains(name) {
            let url = fixtures.appendingPathComponent(name)
            let before = try FileHash.sha256(url)
            let reader = try ZipArchiveReader(url: url)
            let entries = try reader.listEntries()
            let wanted = expected[name]!
            try require(entries.map { Array($0.path.utf8) } == wanted.map { Array($0.path.utf8) }, "Decoded paths differ: \(name)")
            try require(entries.map(\.isDirectory) == wanted.map(\.directory), "Entry types differ: \(name)")
            let archive = try Archive(url: url, accessMode: .read)
            for item in wanted { try require(archive[item.path] != nil || archive[item.path + "/"] != nil, "Path lookup fails: \(name)") }
            for (index, entry) in entries.enumerated() where !entry.isDirectory {
                let dest = output.appendingPathComponent("\(name)-selected-\(index)")
                let produced = try reader.extract(entry: entry, to: dest)
                let hex = try Data(contentsOf: produced).map { String(format: "%02x", $0) }.joined()
                try require(hex == wanted[index].dataHex, "Selected extraction bytes differ: \(name)")
                try require(produced.lastPathComponent == URL(fileURLWithPath: entry.path).lastPathComponent,
                            "Extracted filename differs: \(name)")
            }
            let result = try await ExtractionService.run(reader: reader, archiveURL: url, allEntries: entries,
                options: ExtractionOptions(selectedPaths: nil, destination: output.appendingPathComponent(name),
                                           createEnclosingFolder: false, conflictPolicy: .ask, reveal: false),
                cancelled: { false }, progress: { _, _ in })
            try require(result.report.outcome == "Hoàn tất" && result.skipped == 0, "Full extraction incomplete: \(name)")
            for item in wanted {
                let path = result.destination.appendingPathComponent(item.path)
                try require(fm.fileExists(atPath: path.path), "Full extraction filename differs: \(name)")
                if !item.directory {
                    let hex = try Data(contentsOf: path).map { String(format: "%02x", $0) }.joined()
                    try require(hex == item.dataHex, "Full extraction bytes differ: \(name)")
                }
            }
            try require(try FileHash.sha256(url) == before, "Source modified: \(name)")
            pass("\(name): exact names, lookup, selected/full extraction, bytes and unchanged source")
        }
        let scanned = ZipArchiveReader.encryptedPaths(fixtures.appendingPathComponent("encrypted-filename-metadata.zip"))
        try require(scanned == Set(expected["encrypted-filename-metadata.zip"]!.map(\.path)), "Encrypted filename scan differs")
        pass("Encryption metadata scan uses the same UTF-8, CP437 and Unicode-extra decoder")
        let unsafe = fixtures.appendingPathComponent("unsafe-unicode-extra.zip")
        let reader = try ZipArchiveReader(url: unsafe)
        let entries = try reader.listEntries()
        do {
            _ = try await ExtractionService.run(reader: reader, archiveURL: unsafe, allEntries: entries,
                options: ExtractionOptions(selectedPaths: nil, destination: output.appendingPathComponent("unsafe"),
                                           createEnclosingFolder: false, conflictPolicy: .ask, reveal: false),
                cancelled: { false }, progress: { _, _ in })
            throw Failure.failed("Unicode extra path traversal accepted")
        } catch is ExtractionFailure {}
        try require(!fm.fileExists(atPath: output.appendingPathComponent("unsafe").path), "Unsafe plan wrote destination")
        pass("Unicode Path extra field cannot bypass path traversal protection")
        do {
            _ = try ZipArchiveReader(url: fixtures.appendingPathComponent("invalid-flagged.zip")).listEntries()
            throw Failure.failed("Invalid explicitly flagged UTF-8 accepted")
        } catch is ArchiveReaderError {}
        pass("Explicit invalid UTF-8 is rejected without silently omitting a name")
        let searchModel = await MainActor.run { () -> ArchiveModel in
            let model = ArchiveModel()
            model.open(url: fixtures.appendingPathComponent("macos-vietnamese.zip"))
            return model
        }
        for _ in 0..<500 {
            if await MainActor.run(body: { !searchModel.isLoading }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let modelChecks = await MainActor.run {
            searchModel.searchText = "quyet dinh kiem tra"
            return searchModel.errorMessage == nil && searchModel.visibleEntries.contains { $0.name == "Quyết định kiểm tra.txt" }
        }
        try require(modelChecks, "Vietnamese search failed for decomposed path")
        pass("Vietnamese search without accents matches decomposed names")
        let reportReader = try ZipArchiveReader(url: fixtures.appendingPathComponent("macos-vietnamese.zip"))
        let reportNames = try reportReader.listEntries()
        let report = OperationReport(archiveURL: reportReader.url, scope: "Toàn bộ archive", outcome: "Danh mục",
                                     items: reportNames.map { OperationItem(entry: $0, status: "Đã liệt kê") })
        for csv in [true, false] {
            let path = output.appendingPathComponent(csv ? "unicode.csv" : "unicode.txt")
            try report.write(to: path, csv: csv)
            let text = try String(contentsOf: path, encoding: .utf8)
            for name in reportNames { try require(text.contains(csv ? name.path : name.path.debugDescription), "Export lost Unicode name") }
        }
        pass("CSV and TXT exports retain the corrected Vietnamese names")
        if CommandLine.arguments.count > 3 {
            let actual = try JSONDecoder().decode([ActualArchive].self,
                                                 from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
            for (index, item) in actual.enumerated() {
                let url = URL(fileURLWithPath: item.path)
                let loaded = try ZipArchiveReader(url: url).listEntries()
                try require(loaded.map { Array($0.path.utf8) } == item.names.map { Array($0.utf8) }, "Reported archive metadata still differs")
                try require(try FileHash.sha256(url) == item.sha256, "Reported archive changed")
                pass("Reported archive \(index + 1): all \(item.names.count) names match original UTF-8 bytes; source SHA-256 unchanged")
            }
        }
        try fm.createDirectory(at: evidence, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: ["status": "PASS", "count": records.count, "cases": records],
                                               options: [.prettyPrinted, .sortedKeys])
        try data.write(to: evidence.appendingPathComponent("unicode-results.json"))
        print("ALL \(records.count) UNICODE CHECKS PASSED")
    }
}
