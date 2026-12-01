import AppKit
import Foundation

enum CheckFailure: Error { case failed(String) }

@main
struct RegressionChecks {
    static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw CheckFailure.failed(message) }
    }

    static func main() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("VieZip-checks-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let archiveURL = base.appendingPathComponent("fixture.zip")
        let archive = try Archive(url: archiveURL, accessMode: .create)
        func add(_ path: String, text: String? = nil) throws {
            let data = Data((text ?? "").utf8)
            try archive.addEntry(with: path, type: text == nil ? .directory : .file,
                                 uncompressedSize: Int64(data.count), compressionMethod: .none,
                                 provider: { position, size in
                                     let start = Int(position)
                                     return data.subdata(in: start..<min(start + size, data.count))
                                 })
        }
        try add("Tài liệu/")
        try add("Tài liệu/Trống/")
        try add("Tài liệu/Ghi chú.txt", text: "Nội dung mới")
        try add("Ngoài.txt", text: "Ngoài thư mục đã chọn")
        let reader = try ZipArchiveReader(url: archiveURL)
        let entries = ArchiveModel.normalize(try reader.listEntries())
        let before = try Data(contentsOf: archiveURL)
        func options(_ name: String, selected: Set<String>? = nil,
                     policy: ExtractionConflictPolicy = .ask) -> ExtractionOptions {
            ExtractionOptions(selectedPaths: selected, destination: base.appendingPathComponent(name),
                              createEnclosingFolder: false, conflictPolicy: policy,
                              reveal: false)
        }
        func run(_ options: ExtractionOptions, stop: Bool = false) async throws -> ExtractionResult {
            try await ExtractionService.run(reader: reader, archiveURL: archiveURL, allEntries: entries,
                                            options: options, threads: 4, cancelled: { stop },
                                            progress: { _, _ in })
        }

        let selected = try await run(options("selected", selected: ["Tài liệu"]))
        try require(fm.fileExists(atPath: selected.destination.appendingPathComponent("Tài liệu/Ghi chú.txt").path), "Folder selection lost descendants")
        try require(fm.fileExists(atPath: selected.destination.appendingPathComponent("Tài liệu/Trống").path), "Empty folder lost")
        try require(!fm.fileExists(atPath: selected.destination.appendingPathComponent("Ngoài.txt").path), "Partial extraction included other files")
        try require(selected.report.outcome == "Hoàn tất", "Partial extraction report incorrect")
        try require(try Data(contentsOf: archiveURL) == before, "Source archive changed")
        print("PASS: folder selection, empty folder, source preserved")

        let full = try await run(options("all"))
        try require(full.completed == entries.count && full.skipped == 0 && fm.fileExists(atPath: archiveURL.path), "Full extraction report inaccurate")
        print("PASS: full extraction and completion eligibility")

        let oldFile = selected.destination.appendingPathComponent("Tài liệu/Ghi chú.txt")
        try Data("Nội dung cũ".utf8).write(to: oldFile)
        do { _ = try await run(options("selected", selected: ["Tài liệu"]))
            throw CheckFailure.failed("Ask policy wrote conflicting files")
        } catch is ExtractionConflict {}
        try require(try String(contentsOf: oldFile, encoding: .utf8) == "Nội dung cũ", "Ask policy overwrote destination")
        print("PASS: conflict prompt before writing")

        let kept = try await run(options("selected", selected: ["Tài liệu"], policy: .keepBoth))
        let renamed = selected.destination.appendingPathComponent("Tài liệu/Ghi chú 2.txt")
        try require(try String(contentsOf: renamed, encoding: .utf8) == "Nội dung mới", "Keep both failed")
        try require(try String(contentsOf: oldFile, encoding: .utf8) == "Nội dung cũ", "Keep both changed existing file")
        try require(kept.skipped == 0, "Keep both incorrectly skipped")
        print("PASS: keep both and Unicode filenames")

        let skipped = try await run(options("selected", policy: .skip))
        try require(skipped.skipped > 0 && fm.fileExists(atPath: archiveURL.path), "Skipped extraction may trash source")
        try require(try String(contentsOf: oldFile, encoding: .utf8) == "Nội dung cũ", "Skip overwrote file")
        print("PASS: skip conflicts keeps originals")

        _ = try await run(options("selected", selected: ["Tài liệu"], policy: .replace))
        try require(try String(contentsOf: oldFile, encoding: .utf8) == "Nội dung mới", "Replace failed")
        print("PASS: replace existing file after extraction")

        let conflictDir = base.appendingPathComponent("directory-conflict/Tài liệu")
        try fm.createDirectory(at: conflictDir.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Existing file".utf8).write(to: conflictDir)
        _ = try await run(options("directory-conflict", selected: ["Tài liệu"], policy: .keepBoth))
        try require(fm.fileExists(atPath: base.appendingPathComponent("directory-conflict/Tài liệu 2/Trống").path), "Renamed folder did not preserve subtree")
        try require(try String(contentsOf: conflictDir, encoding: .utf8) == "Existing file", "Folder conflict deleted existing file")
        print("PASS: folder collision preserves subtree")

        do { _ = try await run(options("cancelled"), stop: true)
            throw CheckFailure.failed("Cancellation ignored")
        } catch let failure as ExtractionFailure { try require(failure.isCancellation, "Expected cancelled failure") }
        try require(!fm.fileExists(atPath: base.appendingPathComponent("cancelled").path), "Cancelled job wrote destination")
        print("PASS: cancellation before writing")

        let malicious = [ArchiveEntry(path: "../escaped.txt", isDirectory: false, size: 1, compressedSize: 1)]
        do {
            _ = try await ExtractionService.run(reader: reader, archiveURL: archiveURL, allEntries: malicious,
                                                options: options("unsafe"), cancelled: { false }, progress: { _,_ in })
            throw CheckFailure.failed("Unsafe path accepted")
        } catch let failure as ExtractionFailure { try require(failure.underlying is ArchiveReaderError, "Expected reader failure") }
        try require(!fm.fileExists(atPath: base.appendingPathComponent("unsafe").path), "Unsafe plan wrote output")
        print("PASS: unsafe paths rejected before writing")

        let symlinkDest = base.appendingPathComponent("symlink")
        let outside = base.appendingPathComponent("outside")
        try fm.createDirectory(at: symlinkDest, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: symlinkDest.appendingPathComponent("Tài liệu"), withDestinationURL: outside)
        do { _ = try await run(options("symlink"))
            throw CheckFailure.failed("Destination symlink accepted")
        } catch let failure as ExtractionFailure { try require(failure.underlying is ArchiveReaderError, "Expected reader failure") }
        try require(try fm.contentsOfDirectory(atPath: outside.path).isEmpty, "Wrote through symlink")
        print("PASS: destination symlinks rejected")

        let decomposed = "Tài liệu/Ghi chú.txt".decomposedStringWithCanonicalMapping
        let unicode = ExtractionPlan.expandedEntries(all: entries, selectedPaths: [decomposed])
        try require(unicode.contains { $0.path == decomposed }, "Unicode equivalent selection failed")
        let directoryName = QuickExtractor.outputDirectory(for: base.appendingPathComponent("sample.tar.gz"), in: base)
        try require(directoryName.lastPathComponent == "sample", "Compound extension not removed")
        print("PASS: Unicode selection and compound archive suffix")

        try await MainActor.run {
            let tab = ArchiveTab()
            tab.showFolder("Tài liệu")
            tab.showFolder("Tài liệu/Trống")
            tab.goBack()
            try require(tab.model.currentPath == "Tài liệu" && tab.canGoForward, "Back navigation failed")
            tab.goForward()
            try require(tab.model.currentPath == "Tài liệu/Trống", "Forward navigation failed")
            // Chế độ Cột kiểu Finder: chọn thư mục mở cột con, chọn tệp thu cột về thư mục chứa nó.
            let columns = ArchiveTab()
            columns.selectInColumns(ArchiveEntry(path: "Tài liệu", isDirectory: true, size: 0, compressedSize: 0))
            try require(columns.model.currentPath == "Tài liệu" && columns.columnPath == ["", "Tài liệu"]
                        && columns.model.selection == ["Tài liệu"], "Column folder selection did not open its column")
            columns.selectInColumns(ArchiveEntry(path: "Ngoài.txt", isDirectory: false, size: 1, compressedSize: 1))
            try require(columns.model.currentPath == "" && columns.columnPath == [""]
                        && columns.model.selection == ["Ngoài.txt"], "Column file selection did not collapse columns")
            // Cây thư mục: trạng thái mở/đóng thuộc về tab và tự mở các nhánh cha của thư mục đang xem.
            columns.revealInTree("Tài liệu/Trống/Sâu")
            try require(columns.expandedFolders == ["Tài liệu", "Tài liệu/Trống"], "Tree did not reveal the current folder")
            let second = ArchiveTab()
            tab.model.searchText = "ghi chu"
            second.model.searchText = "ngoai"
            tab.viewMode = .gallery
            second.viewMode = .list
            try require(tab.model.searchText == "ghi chu" && second.viewMode == .list, "Tab states leaked")
            tab.model.searchScope = .folder
            tab.model.currentPath = "Tài liệu"
            try require(tab.model.isWithinSearchScope(entries.first { $0.path == "Tài liệu/Ghi chú.txt" }!), "Scope rejected local file")
            try require(!tab.model.isWithinSearchScope(entries.first { $0.path == "Ngoài.txt" }!), "Scope accepted outside file")
        }
        print("PASS: navigation, per-tab state, search scope")
        print("ALL 12 REGRESSION CHECKS PASSED")
    }
}
