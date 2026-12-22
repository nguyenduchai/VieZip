import Foundation

@main
struct OpenOptimizationChecks {
    enum Failure: Error { case failed(String) }
    static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure.failed(message) }
    }
    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("VieZip-open-checks-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let large = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("many-files.zip")
        var results: [[String: String]] = []
        func pass(_ name: String) { results.append(["case": name, "status": "PASS"]); print("PASS: \(name)") }
        func fixture(_ name: String, paths: [String]) throws -> URL {
            let url = root.appendingPathComponent(name)
            let archive = try Archive(url: url, accessMode: .create)
            for path in paths {
                let directory = path.hasSuffix("/")
                let bytes = directory ? Data() : Data("Fixture \(path)".utf8)
                try archive.addEntry(with: path, type: directory ? .directory : .file,
                                     uncompressedSize: Int64(bytes.count), provider: { offset, count in
                    bytes.subdata(in: Int(offset)..<min(Int(offset) + count, bytes.count))
                })
            }
            return url
        }
        func settle(_ model: ArchiveModel) async throws {
            for _ in 0..<2000 {
                if !model.isLoading { return }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw Failure.failed("Open timed out")
        }
        let unicode = "Hồ sơ/Báo cáo.txt".decomposedStringWithCanonicalMapping
        let source = try fixture("index.zip", paths: [unicode, "Empty/Nested/", ".hidden/visible.txt", "Visible/.private/secret.txt"])
        let before = try FileHash.sha256(source)
        let model = ArchiveModel()
        model.open(url: source)
        try await settle(model)
        try require(model.errorMessage == nil && model.allEntries.count == 4, "Missing entries")
        try require(model.children(of: "").map(\.name).contains("Hồ sơ") && model.directoryEntry(for: "Empty") != nil,
                    "Inferred parent missing")
        try require(model.children(of: "Empty").map(\.path) == ["Empty/Nested"], "Nested empty directory missing")
        pass("Prepared index retains Unicode and infers parents of nested empty directories")
        func paths(_ nodes: [FolderNode]) -> Set<String> {
            Set(nodes.flatMap { [$0.id] + Array(paths($0.children)) })
        }
        let hiddenTree = paths(model.folderTree)
        try require(!hiddenTree.contains(".hidden") && !hiddenTree.contains("Visible/.private") && hiddenTree.contains("Empty/Nested"),
                    "Hidden tree leaked or lost visible directories")
        model.showHiddenFiles = true
        let fullTree = paths(model.folderTree)
        try require(fullTree.contains(".hidden") && fullTree.contains("Visible/.private"), "Hidden toggle lost directories")
        model.showHiddenFiles = false
        try require(paths(model.folderTree) == hiddenTree && model.fileCount == 1, "Hidden toggle did not restore view/counts")
        pass("Prepared visible/full trees respect hidden ancestors and toggling")
        model.searchText = "bao cao"
        try require(model.visibleEntries.map(\.path) == [unicode], "Folded search lost Unicode")
        pass("Prepared search index finds decomposed Vietnamese names")
        let cached = ArchiveOpenCache.lookup(url: source)
        try require(cached != nil && cached!.index.entries[unicode] != nil && paths(cached!.index.visibleFolderTree) == hiddenTree,
                    "Cache missing")
        let reopened = ArchiveModel()
        reopened.open(url: source)
        try await settle(reopened)
        try require(reopened.allEntries == model.allEntries && paths(reopened.folderTree) == hiddenTree,
                    "Cached open changed entries or tree")
        pass("Reopen reuses complete prepared entries/tree without changing behavior")
        let alias = root.appendingPathComponent("alias.zip")
        try fm.createSymbolicLink(at: alias, withDestinationURL: source)
        try require(ArchiveOpenCache.key(url: alias) == ArchiveOpenCache.key(url: source) &&
                    ArchiveOpenCache.lookup(url: alias) != nil, "Alias missed cache")
        pass("Symlink aliases use the same source fingerprint")

        let replacementA = try fixture("replacement.zip", paths: ["AAAA.txt"])
        let replacementB = try fixture("new.zip", paths: ["BBBB.txt"])
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: replacementA.path)
        let change = ArchiveModel()
        change.open(url: replacementA)
        try await settle(change)
        let oldDate = try replacementA.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate!
        let oldKey = ArchiveOpenCache.key(url: replacementA)!
        let replacementBytes = try Data(contentsOf: replacementB)
        try require(try Data(contentsOf: replacementA).count == replacementBytes.count, "Replacement must retain size")
        try replacementBytes.write(to: replacementA)
        try fm.setAttributes([.modificationDate: oldDate], ofItemAtPath: replacementA.path)
        try require(try replacementA.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == oldDate,
                    "Fixture did not restore exact mtime")
        try require(ArchiveOpenCache.key(url: replacementA) != oldKey && ArchiveOpenCache.lookup(url: replacementA) == nil,
                    "Changed source with restored mtime hit stale cache")
        change.open(url: replacementA)
        try await settle(change)
        try require(change.allEntries.map(\.path) == ["BBBB.txt"], "Changed source shows stale entries")
        pass("Same-size content change with restored mtime invalidates the cached listing")

        let stableHit = ArchiveOpenCache.lookup(url: source)!
        let stableKey = ArchiveOpenCache.key(url: source)!
        ArchiveOpenCache.invalidate(url: source)
        ArchiveOpenCache.store(url: source, hit: stableHit, expectedKey: stableKey + "wrong")
        try require(ArchiveOpenCache.lookup(url: source) == nil, "Unstable snapshot was cached")
        pass("Fingerprint mismatch prevents publishing a stale cache snapshot")
        model.refresh()
        try await settle(model)
        try require(ArchiveOpenCache.lookup(url: source) != nil && model.allEntries.count == 4, "Refresh failed")
        pass("Refresh explicitly rebuilds the source snapshot")

        let stopped = WorkCancellation(); stopped.cancel()
        do {
            _ = try ArchiveModel.prepareIndex(from: model.allEntries, cancellation: stopped)
            throw Failure.failed("Cancelled preparation completed")
        } catch is CancellationError {}
        pass("Cancelled index preparation stops without publishing a snapshot")
        let latest = ArchiveModel()
        ArchiveOpenCache.invalidate(url: large)
        latest.open(url: large)
        latest.open(url: source)
        try await settle(latest)
        try await Task.sleep(nanoseconds: 150_000_000)
        try require(latest.archiveURL == source && latest.allEntries.count == 4 && latest.errorMessage == nil,
                    "Superseded open overwrote the requested file")
        pass("Rapid open replacement keeps the latest requested archive")

        ArchiveOpenCache.invalidate(url: large)
        let responsive = ArchiveModel()
        responsive.open(url: large)
        var maxGap = 0.0
        while responsive.isLoading {
            let start = DispatchTime.now().uptimeNanoseconds
            try await Task.sleep(nanoseconds: 8_000_000)
            maxGap = max(maxGap, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        try require(responsive.allEntries.count == 20_000 && maxGap < 250,
                    "MainActor stalled while opening: \(maxGap)ms")
        pass("20,000-entry preparation keeps MainActor tick gap below 250 ms")

        let largeHit = ArchiveOpenCache.lookup(url: large)!
        var budgetFiles: [URL] = []
        for n in 0..<5 {
            let url = root.appendingPathComponent("budget-\(n).zip")
            try fm.copyItem(at: large, to: url)
            budgetFiles.append(url)
            ArchiveOpenCache.store(url: url, hit: largeHit, expectedKey: ArchiveOpenCache.key(url: url)!)
        }
        try require(budgetFiles.filter { ArchiveOpenCache.lookup(url: $0) != nil }.count == 4,
                    "Cache exceeded its 100,000-item budget or evicted too aggressively")
        pass("Prepared cache stays within the entry/directory budget")

        var lruFiles: [URL] = []
        for n in 0..<5 {
            let url = try fixture("lru-\(n).zip", paths: ["\(n).txt"])
            let m = ArchiveModel(); m.open(url: url); try await settle(m)
            lruFiles.append(url)
        }
        _ = ArchiveOpenCache.lookup(url: lruFiles[0])
        let sixth = try fixture("lru-5.zip", paths: ["5.txt"])
        let sixthModel = ArchiveModel(); sixthModel.open(url: sixth); try await settle(sixthModel)
        try require(ArchiveOpenCache.lookup(url: lruFiles[0]) != nil && ArchiveOpenCache.lookup(url: lruFiles[1]) == nil,
                    "Recent cache access did not affect eviction")
        pass("Five-archive cache evicts the least recently used snapshot")

        let footerBase = try fixture("footer.zip", paths: ["Footer.txt"])
        let original = try Data(contentsOf: footerBase)
        func withComment(_ comment: Data, name: String) throws -> URL {
            var bytes = original
            bytes[bytes.count - 2] = UInt8(comment.count & 255)
            bytes[bytes.count - 1] = UInt8(comment.count >> 8)
            bytes.append(comment)
            let dest = root.appendingPathComponent(name)
            try bytes.write(to: dest)
            return dest
        }
        var comment = Data(repeating: 0x43, count: 65_535)
        comment.replaceSubrange(100..<104, with: [0x50, 0x4B, 0x05, 0x06])
        let commentZIP = try withComment(comment, name: "max-comment.zip")
        try require(try ZipArchiveReader(url: commentZIP).listEntries().map(\.path) == ["Footer.txt"],
                    "Long comment/decoy signature confused footer scan")
        pass("Maximum ZIP comment and embedded false footer signature retain all entries")
        let truncated = root.appendingPathComponent("truncated.zip")
        try Data(contentsOf: commentZIP).dropLast().write(to: truncated)
        do {
            _ = try ZipArchiveReader(url: truncated).listEntries()
            throw Failure.failed("Truncated comment accepted")
        } catch is ArchiveReaderError {}
        pass("Truncated ZIP footer/comment is rejected rather than silently opened")
        // Danh mục đọc central directory một lượt phải cho đúng kết quả của cách đọc cũ (iterator ZIPFoundation).
        func legacyList(_ url: URL) throws -> [ArchiveEntry] {
            let encrypted = ZipArchiveReader.encryptedPaths(url)
            if !encrypted.isEmpty { return try ZipArchiveReader(url: url).listEntries() }
            let archive = try Archive(url: url, accessMode: .read)
            let entries = archive.map { entry -> ArchiveEntry in
                var path = entry.path
                if entry.type == .directory, path.hasSuffix("/") { path = String(path.dropLast()) }
                let modified = ZipArchiveReader.extendedModificationDate(central: entry.centralExtraFieldData,
                                                                         local: entry.localExtraFieldData)
                    ?? (entry.fileAttributes[.modificationDate] as? Date).map(ZipTimestamp.readingDOS)
                return ArchiveEntry(path: path, isDirectory: entry.type == .directory, size: entry.uncompressedSize,
                                    compressedSize: entry.compressedSize, modifiedDate: modified, checksum: entry.checksum,
                                    compressionName: entry.type == .directory ? nil : (entry.isCompressed ? "Deflate" : "Stored"),
                                    isEncrypted: encrypted.contains(path), isLink: entry.type == .symlink)
            }
            guard UInt64(entries.count) == archive.totalNumberOfEntriesInCentralDirectory,
                  entries.allSatisfy({ !$0.path.isEmpty }) else { throw Failure.failed("legacy incomplete") }
            return entries
        }
        func same(_ a: ArchiveEntry, _ b: ArchiveEntry) -> Bool {
            a.path.unicodeScalars.elementsEqual(b.path.unicodeScalars) && a.isDirectory == b.isDirectory
                && a.size == b.size && a.compressedSize == b.compressedSize && a.modifiedDate == b.modifiedDate
                && a.checksum == b.checksum && a.compressionName == b.compressionName
                && a.isEncrypted == b.isEncrypted && a.isLink == b.isLink
        }
        // Thêm một ZIP do macOS ditto tạo (mọi mục dùng data descriptor) với tên tiếng Việt.
        let dittoSource = root.appendingPathComponent("ditto-src/Hồ sơ gốc", isDirectory: true)
        try fm.createDirectory(at: dittoSource.appendingPathComponent("Quyết định"), withIntermediateDirectories: true)
        try Data("Nội dung".utf8).write(to: dittoSource.appendingPathComponent("Quyết định/Biên bản.txt"))
        try Data(repeating: 65, count: 300_000).write(to: dittoSource.appendingPathComponent("Phụ lục.txt"))
        let dittoZIP = root.appendingPathComponent("ditto.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", dittoSource.path, dittoZIP.path]
        try ditto.run(); ditto.waitUntilExit()
        let build = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent()
        var zips = [dittoZIP, source, commentZIP]
        for folder in ["open-fixtures", "unicode-fixtures", "casework-fixtures", "settings-fixtures", "menu-fixtures",
                       "compact-tabs-fixtures"] {
            guard let walker = fm.enumerator(at: build.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walker where url.pathExtension.lowercased() == "zip" { zips.append(url) }
        }
        var comparedArchives = 0, comparedEntries = 0
        for url in zips {
            let legacy = Result { try legacyList(url) }
            let current = Result { try ZipArchiveReader(url: url).listEntries() }
            switch (legacy, current) {
            case (.success(let old), .success(let new)):
                try require(old.count == new.count && zip(old, new).allSatisfy(same),
                            "Catalog differs from iterator listing: \(url.lastPathComponent)")
                comparedArchives += 1; comparedEntries += new.count
            case (.failure, .failure): comparedArchives += 1
            default: throw Failure.failed("Catalog and iterator disagree on readability: \(url.lastPathComponent)")
            }
        }
        try require(comparedArchives >= 10, "Too few fixtures compared: \(comparedArchives)")
        pass("Central-directory catalog equals iterator listing on \(comparedArchives) ZIPs / \(comparedEntries) entries (incl. ditto data descriptors)")

        // Tra mục theo vị trí: giải nén đúng byte; tệp bị ghi lại tại chỗ thì không trả nhầm mục cũ.
        let lookupURL = try fixture("lookup.zip", paths: ["a/one.txt", "a/two.txt", "b/ba.txt"])
        let lookupReader = try ZipArchiveReader(url: lookupURL)
        let lookupEntries = try lookupReader.listEntries()
        let outA = root.appendingPathComponent("lookup-a")
        let twoEntry = lookupEntries.first { $0.path == "a/two.txt" }!
        try require(try Data(contentsOf: lookupReader.extract(entry: twoEntry, to: outA)) == Data("Fixture a/two.txt".utf8),
                    "Offset lookup extracted wrong bytes")
        let replacement = try fixture("lookup-new.zip", paths: ["zzz/padding-name-that-shifts-offsets.txt", "a/two.txt"])
        let handle = try FileHandle(forWritingTo: lookupURL)
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: Data(contentsOf: replacement))
        try handle.close()
        let rewritten = try ZipArchiveReader(url: lookupURL).listEntries().first { $0.path == "a/two.txt" }!
        let outB = root.appendingPathComponent("lookup-b")
        try require(try Data(contentsOf: lookupReader.extract(entry: rewritten, to: outB)) == Data("Fixture a/two.txt".utf8),
                    "Stale offsets returned the wrong entry after in-place rewrite")
        pass("Offset lookup extracts exact bytes and rebuilds after the source is rewritten in place")

        // Thống kê tính sẵn phải khớp ExtractionPlan.expandedEntries cho mọi kiểu lựa chọn.
        let statsModel = ArchiveModel()
        statsModel.open(url: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("many-folders.zip"))
        try await settle(statsModel)
        let statsSource = ArchiveModel()
        statsSource.open(url: source); try await settle(statsSource)
        var rng = SystemRandomNumberGenerator()
        var selectionsChecked = 0
        for model in [statsModel, statsSource] {
            let paths = model.allEntries.map(\.path) + Array(model.directoryPaths)
            var selections: [Set<String>?] = [nil, Set(model.children(of: "").map(\.path)), ["does/not/exist"], []]
            for _ in 0..<60 {
                var pick = Set<String>()
                for _ in 0..<Int.random(in: 1...6, using: &rng) { pick.insert(paths.randomElement(using: &rng)!) }
                if let any = pick.first, let parent = model.entry(for: any)?.parentPath, !parent.isEmpty { pick.insert(parent) }
                selections.append(pick)
            }
            for selection in selections {
                let expanded = ExtractionPlan.expandedEntries(all: model.allEntries, selectedPaths: selection)
                let files = expanded.filter { !$0.isDirectory }
                let stats = model.selectionStats(selection)
                try require(stats.files == files.count && stats.directories == expanded.count - files.count
                            && stats.bytes == ArchiveEntry.totalSize(files),
                            "Selection stats differ from expanded plan: \(String(describing: selection))")
                selectionsChecked += 1
            }
        }
        pass("Precomputed selection stats equal expanded extraction plans (\(selectionsChecked) selections)")

        // Tìm ở nền cho cùng tập kết quả với tìm đồng bộ, sắp theo cột như bảng.
        let searchModel = ArchiveModel()
        searchModel.open(url: large); try await settle(searchModel)
        for (query, order) in [("1", KeyPathComparator(\ArchiveEntry.name)),
                               ("file 12", KeyPathComparator(\ArchiveEntry.name, order: .reverse)),
                               ("7", KeyPathComparator(\ArchiveEntry.size))] {
            searchModel.searchText = query
            let expected = searchModel.visibleEntries
            await searchModel.refreshSearchResults(searchModel.searchRequest(order: [order]))
            let shown = searchModel.presentedEntries(sortedBy: [order])
            try require(Set(shown.map(\.id)) == Set(expected.map(\.id)) && !searchModel.isFilteringNames,
                        "Background search differs for \(query)")
            try require(shown.map(\.name) == expected.sorted(using: [order]).map(\.name)
                        || order.keyPath != \ArchiveEntry.name,
                        "Background search order differs for \(query)")
            try require(zip(shown, shown.dropFirst()).allSatisfy { order.compare($0, $1) != .orderedDescending },
                        "Background search not sorted for \(query)")
        }
        searchModel.searchText = ""
        await searchModel.refreshSearchResults(nil)
        try require(searchModel.searchResults == nil, "Clearing search kept stale results")
        pass("Background name search matches synchronous filtering and column order")

        // Tách đường dẫn nhanh phải cho đúng kết quả của NSString, kể cả đường dẫn bất thường.
        let parts = ["a", "Hồ sơ", "Hồ sơ".decomposedStringWithCanonicalMapping, ".", "..", ".DS_Store", "..txt", "x.", "x.TXT", "x.t t",
                     "tar.gz", "~$a.docx", "~", "", "ảnh.Đuôi", ".a.b", "a.b.C7", "👍.png", "e\u{301}/", "/"]
        var pathsChecked = 0
        for a in parts { for b in parts { for c in parts {
            for path in [a, a + "/" + b, a + "/" + b + "/" + c] {
                let ns = path as NSString, parent = ns.deletingLastPathComponent
                let entry = ArchiveEntry(path: path, isDirectory: false, size: 0, compressedSize: 0)
                try require(entry.name == ns.lastPathComponent && entry.parentPath == (parent == "." ? "" : parent)
                            && entry.fileExtension == (ns.lastPathComponent as NSString).pathExtension.lowercased(),
                            "Path split differs for \(path.debugDescription)")
                pathsChecked += 1
            }
        } } }
        pass("Fast path splitting equals NSString rules (\(pathsChecked) paths)")

        for value in (1..<0x3000).compactMap({ Unicode.Scalar(UInt32($0)) }) {
            for text in [String(scalar: value), "a" + String(scalar: value) + "Ệ", "e" + String(scalar: value)] {
                try require(Array(ArchiveModel.foldVietnamese(text).utf8) == Array(ArchiveModel.foldThroughNormalization(text).utf8),
                            "Folding differs for U+\(String(value.value, radix: 16))")
            }
        }
        let phrase = "QUYẾT ĐỊNH khởi tố số 12 — Nguyễn Thị Ý"
        for text in [phrase, phrase.decomposedStringWithCanonicalMapping, phrase + " 👍"] {
            let folded = ArchiveModel.foldVietnamese(text)
            try require(ArchiveModel.foldedContains(folded, "quyet dinh khoi to") && ArchiveModel.foldedContains(folded, "nguyen thi y")
                        && ArchiveModel.foldedContains(folded, "") && !ArchiveModel.foldedContains(folded, "quyet dinhx"), "Folded search wrong")
        }
        pass("Fast Vietnamese folding equals full normalization, NFC and NFD")

        // Sắp xếp với khóa UTF-16 phải trùng localizedStandardCompare trực tiếp.
        let names = (0..<4000).map { _ in "\(["Hồ sơ", "ho so", "Ảnh", "ảnh", "Đơn", "don", "file", "File"].randomElement()!) \(Int.random(in: 0...300))/\(Int.random(in: 0...20)).txt" }
        let sortable = Array(Set(names)).map { ArchiveEntry(path: $0, isDirectory: false, size: 0, compressedSize: 0) }
        for ascending in [true, false] {
            let wanted: ComparisonResult = ascending ? .orderedAscending : .orderedDescending
            try require(ArchiveEntry.finderSorted(sortable, by: \.path, ascending: ascending).map(\.path)
                        == sortable.map(\.path).sorted { $0.localizedStandardCompare($1) == wanted }, "Finder order differs")
        }
        pass("UTF-16 keyed sorting equals Finder order in both directions")

        let treeModel = ArchiveModel()
        treeModel.open(url: try fixture("tree.zip", paths: ["Hồ sơ 10/a.txt", "Hồ sơ 2/a.txt", "Hồ sơ 1/B 11/x.txt", "Hồ sơ 1/B 3/x.txt"]))
        try await settle(treeModel)
        try require(treeModel.folderTree.map(\.name) == ["Hồ sơ 1", "Hồ sơ 2", "Hồ sơ 10"]
                    && treeModel.folderTree[0].children.map(\.name) == ["B 3", "B 11"]
                    && treeModel.children(of: "").map(\.name) == treeModel.folderTree.map(\.name), "Sidebar order differs from the list")
        pass("Sidebar folder tree uses the same natural order as the file list")

        // Giải nén song song: đúng byte, giao đúng thứ tự, tên chỉ khác hoa/thường không mất tệp.
        let manyPaths = (0..<700).map { "Thư mục \($0 % 9)/Tệp \($0).txt" }
        let manyURL = try fixture("parallel.zip", paths: manyPaths)
        let manyReader = try ZipArchiveReader(url: manyURL)
        let manyEntries = try manyReader.listEntries()
        func extractAll(_ name: String, _ url: URL, policy: ExtractionConflictPolicy = .keepBoth) async throws -> ExtractionResult {
            let reader = try ZipArchiveReader(url: url)
            return try await ExtractionService.run(
                reader: reader, archiveURL: url, allEntries: try reader.listEntries(),
                options: ExtractionOptions(selectedPaths: nil, destination: root.appendingPathComponent(name),
                                           createEnclosingFolder: false, conflictPolicy: policy, reveal: false),
                cancelled: { false }, progress: { _, _ in })
        }
        let orderDir = root.appendingPathComponent("parallel-order")
        try fm.createDirectory(at: orderDir, withIntermediateDirectories: true)
        var asked: [String] = [], given: [String] = []
        let ordered = Array(manyEntries.reversed())
        try manyReader.extractBatch(ordered, to: orderDir, cancellation: WorkCancellation(),
                                    willExtract: { asked.append($0.path) }, didExtract: { entry, _ in given.append(entry.path) })
        try require(asked == ordered.map(\.path) && given == asked, "Parallel extraction delivered out of order")
        let casePaths = manyPaths.prefix(40) + ["Trùng/A.txt", "Trùng/a.txt", "Trùng/B.txt", "Trùng/b.txt"]
        let caseURL = try fixture("case-only.zip", paths: Array(casePaths))
        for (name, url, count) in [("parallel-out", manyURL, manyPaths.count), ("case-out", caseURL, casePaths.count)] {
            let items = try await extractAll(name, url).report.items.filter { !$0.entry.isDirectory }
            for item in items {
                try require(item.status == "Đã giải nén" && (try Data(contentsOf: item.target!)) == Data("Fixture \(item.entry.path)".utf8),
                            "Parallel extraction wrote wrong bytes: \(item.entry.path)")
            }
            try require(items.count == count, "Parallel extraction lost files")
        }
        pass("Parallel extraction keeps order, exact bytes and case-only duplicate names")

        // Một mục hỏng ở giữa: báo đúng mục, mục trước đã xong, mục sau chưa xử lý; kiểm tra toàn vẹn cũng báo mục đó.
        let brokenURL = root.appendingPathComponent("broken.zip")
        var brokenBytes = try Data(contentsOf: manyURL)
        let needle = Data("Fixture Thư mục 3/Tệp 300.txt".utf8)
        let hit = brokenBytes.range(of: needle)!
        brokenBytes[hit.lowerBound] ^= 0xFF
        try brokenBytes.write(to: brokenURL)
        do { _ = try await extractAll("broken-out", brokenURL); throw Failure.failed("Corrupt entry extracted") } catch let failure as ExtractionFailure {
            let items = failure.report.items
            let bad = items.firstIndex { $0.status == "Lỗi" }
            try require(bad.map { items[$0].entry.path } == "Thư mục 3/Tệp 300.txt", "Wrong failed entry")
            try require(items[..<bad!].allSatisfy { $0.status == "Đã giải nén" } && items[(bad! + 1)...].allSatisfy { $0.status == "Chưa xử lý" },
                        "Items around the failure misreported")
            try require(!fm.fileExists(atPath: root.appendingPathComponent("broken-out/Thư mục 3/Tệp 300.txt").path), "Corrupt file committed")
        }
        do { _ = try ArchiveVerification.test(url: brokenURL, password: nil); throw Failure.failed("Corrupt archive verified") }
        catch let error as CaseworkError { try require(error.localizedDescription.contains("Tệp 300.txt"), "Verification named the wrong entry") }
        let ticks = Ticks()
        let verified = try ArchiveVerification.test(url: manyURL, password: nil) { done, total in ticks.add(done, total) }
        try require(verified.checkedFiles == manyPaths.count && ticks.values.count == manyPaths.count
                    && Set(ticks.values) == Set(1...manyPaths.count) && ticks.total == manyPaths.count, "Verification progress wrong")
        pass("Corrupt entry is reported exactly by parallel extraction and verification, with real progress")

        // Đọc vào RAM (ảnh thu nhỏ) cho đúng các byte như giải nén ra đĩa, ở mọi engine.
        let casework = build.appendingPathComponent("casework-fixtures")
        var dataArchives = [dittoZIP] + ["stored.zip", "deflate.zip", "zip64-entry.zip", "payload.7z", "payload.tar",
                                         "payload.tgz", "payload.tar.bz2", "payload.tar.xz"].map { casework.appendingPathComponent($0) }
        let hasUnar = ExternalTool.find("lsar") != nil && ExternalTool.find("unar") != nil
        if hasUnar { dataArchives.append(casework.appendingPathComponent("test_read_format_rar5_multiple_files.rar")) }
        var dataFiles = 0
        for url in dataArchives where fm.fileExists(atPath: url.path) {
            let reader = try makeArchiveReader(for: url)
            for entry in try reader.listEntries().filter({ !$0.isDirectory && !$0.isLink }).prefix(3) {
                let out = root.appendingPathComponent("data-\(UUID().uuidString)")
                try fm.createDirectory(at: out, withIntermediateDirectories: true)
                let onDisk = try Data(contentsOf: reader.extract(entry: entry, to: out))
                try require(try reader.extractData(entry: entry, cancellation: WorkCancellation()) == onDisk,
                            "In-memory extraction differs: \(url.lastPathComponent)/\(entry.path)")
                dataFiles += 1
            }
        }
        try require(dataFiles >= 20, "Too few in-memory extraction comparisons: \(dataFiles)")
        pass("In-memory extraction equals on-disk bytes for ZIP, ZIP64, 7Z, TAR variants\(hasUnar ? " and RAR" : "") (\(dataFiles) files)")

        if hasUnar {
            let rarURL = casework.appendingPathComponent("test_read_format_rar5_multiple_files_solid.rar")
            let rar = try RarArchiveReader(url: rarURL)
            let reused = try rar.listEntries(), fresh = try rar.listEntries()
            try require(!reused.isEmpty && reused.map(\.path) == fresh.map(\.path) && reused.map(\.size) == fresh.map(\.size),
                        "Reused RAR listing differs from a fresh lsar run")
            pass("RAR open reuses the validation listing and matches a fresh lsar listing")
        }

        // Định vị tệp đã giải nén: tìm theo từng cấp, không quét cả cache; thư mục không bị nhận là tệp.
        let locatorRoot = root.appendingPathComponent("locator")
        let nfdFolder = "Hồ sơ".decomposedStringWithCanonicalMapping, nfdFile = "Báo cáo.txt".decomposedStringWithCanonicalMapping
        try fm.createDirectory(at: locatorRoot.appendingPathComponent(nfdFolder), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: locatorRoot.appendingPathComponent(nfdFolder).appendingPathComponent(nfdFile))
        for n in 0..<3000 {
            let folder = locatorRoot.appendingPathComponent("bulk-\(n % 30)")
            if n < 30 { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
            fm.createFile(atPath: folder.appendingPathComponent("\(n).txt").path, contents: Data())
        }
        let found = ArchiveFileLocator.existing(relativePath: "Hồ sơ/Báo cáo.txt".precomposedStringWithCanonicalMapping, in: locatorRoot)
        let missStart = DispatchTime.now().uptimeNanoseconds
        let missing = ArchiveFileLocator.existing(relativePath: "Hồ sơ/khong-co.txt", in: locatorRoot)
        let missMS = Double(DispatchTime.now().uptimeNanoseconds - missStart) / 1_000_000
        try require(found != nil && missing == nil && missMS < 10, "Locator failed or scanned the whole cache (\(missMS) ms)")
        pass("File locator matches NFC/NFD names per directory level; a miss in a 3,000-file cache takes \(String(format: "%.1f", missMS)) ms")

        // Văn bản mã cũ: Windows-1258 đọc được; dữ liệu không phải UTF-8 có byte 0 bị coi là nhị phân; UTF-16 có BOM.
        // "Quyết định" theo Windows-1258: ê (0xEA) + dấu sắc tổ hợp (0xEC), đ (0xF0), i + dấu nặng tổ hợp (0xF2).
        let vietnamese = "Quyết định"
        let cp1258 = Data([0x51, 0x75, 0x79, 0xEA, 0xEC, 0x74, 0x20, 0xF0, 0x69, 0xF2, 0x6E, 0x68])
        try require(TextDecoding.decode(cp1258) == vietnamese && TextDecoding.decode(Data([0xFF, 0, 0x41])) == nil
                    && TextDecoding.decode(vietnamese.data(using: .utf16)!) == vietnamese,
                    "Text decoding failed for Windows-1258/UTF-16/binary")
        pass("Text preview/search decode UTF-8, UTF-16 BOM and Windows-1258; binary data is rejected")

        // Tìm trong nội dung: khớp cả tệp Windows-1258, loại nhanh tệp không khớp, ngân sách 3000 tệp.
        let contentZIP = root.appendingPathComponent("content.zip")
        let contentArchive = try Archive(url: contentZIP, accessMode: .create)
        for (path, bytes) in [("a.txt", Data("Dòng 1\nBiên bản họp ngày 2\n".utf8)), ("b.txt", cp1258 + Data("\nhết".utf8)),
                              ("c.txt", Data("không liên quan\n".utf8))] {
            try contentArchive.addEntry(with: path, type: .file, uncompressedSize: Int64(bytes.count), provider: { offset, count in
                bytes.subdata(in: Int(offset)..<min(Int(offset) + count, bytes.count))
            })
        }
        let contentReader = try ZipArchiveReader(url: contentZIP)
        let contentEntries = try contentReader.listEntries()
        let legacyHit = await ArchiveModel.scanContentBatched(reader: contentReader, candidates: contentEntries, query: "quyet dinh")
        let utf8Hit = await ArchiveModel.scanContentBatched(reader: contentReader, candidates: contentEntries, query: "bien ban")
        try require(legacyHit.matches == ["b.txt"] && utf8Hit.matches == ["a.txt"] && utf8Hit.snippets["a.txt"] == "Biên bản họp ngày 2",
                    "Content search missed legacy or UTF-8 text")
        let many = (0..<3001).map { ArchiveEntry(path: "t\($0).txt", isDirectory: false, size: 10, compressedSize: 10) }
        let budgeted = ArchiveModel.contentCandidates(many, scopePrefix: nil, maxBytes: 100)
        let scoped = ArchiveModel.contentCandidates(many + [ArchiveEntry(path: "d/x.txt", isDirectory: false, size: 1, compressedSize: 1)],
                                                    scopePrefix: "d/", maxBytes: 100)
        try require(budgeted.candidates.count == 3000 && budgeted.truncated && scoped.candidates.map(\.path) == ["d/x.txt"] && !scoped.truncated,
                    "Content search budget/scope changed")
        pass("Content search matches UTF-8 and Windows-1258 text and keeps the 3,000-file budget and folder scope")

        // Tìm thư mục theo tên bằng loại "Thư mục"; các loại khác chỉ trả tệp.
        let folderZIP = try fixture("folders.zip", paths: ["Hồ sơ 2024/Báo cáo.txt", "Hồ sơ 2024/Ảnh/", "Khác/hồ sơ phụ.txt", ".ẩn/Hồ sơ cũ/x.txt"])
        let folderModel = ArchiveModel()
        folderModel.open(url: folderZIP); try await settle(folderModel)
        folderModel.searchText = "ho so"
        let filesOnly = folderModel.visibleEntries.map(\.path).sorted()
        folderModel.searchKind = .folder
        let foldersOnly = folderModel.visibleEntries.map(\.path).sorted()
        await folderModel.refreshSearchResults(folderModel.searchRequest(order: [KeyPathComparator(\ArchiveEntry.name)]))
        try require(filesOnly == ["Hồ sơ 2024/Báo cáo.txt", "Khác/hồ sơ phụ.txt"] && foldersOnly == ["Hồ sơ 2024"]
                    && folderModel.presentedEntries(sortedBy: [KeyPathComparator(\ArchiveEntry.name)]).map(\.path) == ["Hồ sơ 2024"],
                    "Folder search wrong: \(filesOnly) / \(foldersOnly)")
        pass("Kind filter 'Folder' finds folders by name; other kinds keep returning files only; hidden folders stay hidden")

        // Thư mục luôn đứng trước ở mọi cột và mọi chiều sắp xếp.
        let mixed = [ArchiveEntry(path: "b.txt", isDirectory: false, size: 5, compressedSize: 5),
                     ArchiveEntry(path: "Z", isDirectory: true, size: 0, compressedSize: 0),
                     ArchiveEntry(path: "a.txt", isDirectory: false, size: 9, compressedSize: 9),
                     ArchiveEntry(path: "A", isDirectory: true, size: 0, compressedSize: 0)]
        for order in [KeyPathComparator(\ArchiveEntry.name, order: .reverse), KeyPathComparator(\ArchiveEntry.size),
                      KeyPathComparator(\ArchiveEntry.size, order: .reverse), KeyPathComparator(\ArchiveEntry.kindDescription)] {
            let sorted = ArchiveModel.sorted(mixed, by: [order])
            try require(sorted.prefix(2).allSatisfy(\.isDirectory) && sorted.suffix(2).allSatisfy { !$0.isDirectory },
                        "Folders not first for \(order)")
        }
        try require(ArchiveModel.sorted(mixed, by: [KeyPathComparator(\ArchiveEntry.name, order: .reverse)]).map(\.path) == ["Z", "A", "b.txt", "a.txt"],
                    "Reverse name order inside groups wrong")
        pass("Folders stay before files for every sort column and direction")

        // Hủy khi đang mở: tab không còn đang tải, không mở tệp, kết quả cũ không bị ghi muộn.
        ArchiveOpenCache.invalidate(url: large)
        let cancelModel = ArchiveModel()
        cancelModel.open(url: large)
        try require(cancelModel.isOpeningArchive && cancelModel.isLoading, "Open did not mark opening")
        cancelModel.cancelOpen()
        try require(!cancelModel.isLoading && !cancelModel.isOpeningArchive, "Cancel left the tab loading")
        try await Task.sleep(nanoseconds: 1_500_000_000)
        try require(!cancelModel.isArchiveOpen && cancelModel.allEntries.isEmpty && cancelModel.errorMessage == nil,
                    "Cancelled open still published entries or an error")
        let workspace = Workspace(defaults: UserDefaults(suiteName: "zb-open-cancel-\(UUID())")!)
        workspace.open(urls: [large])
        let openingTab = workspace.selectedTab!
        workspace.cancelOpening(openingTab)
        try require(openingTab.openingURL == nil && !openingTab.model.isLoading && !workspace.isTabBarVisible,
                    "Cancelled first tab did not return to the start screen")
        pass("Cancelling an open stops loading, publishes nothing late and returns an empty tab to the start screen")

        // Số tệp/thư mục trong Thông tin theo đúng ba bộ lọc hiển thị (trước đây chỉ trừ tệp bắt đầu bằng dấu chấm).
        let countZIP = try fixture("counts.zip", paths: ["a.txt", "Docs/b.txt", "__MACOSX/Docs/c.txt", "~$Báo cáo.docx",
                                                          ".DS_Store", ".hidden/d.txt"])
        let countModel = ArchiveModel()
        countModel.open(url: countZIP); try await settle(countModel)
        countModel.showHiddenFiles = false; countModel.hideMacMetadata = true; countModel.hideOfficeTemporary = true
        let defaultsCount = (countModel.fileCount, countModel.folderCount)
        countModel.hideMacMetadata = false
        let macShown = (countModel.fileCount, countModel.folderCount)
        countModel.hideOfficeTemporary = false
        let officeShown = countModel.fileCount
        countModel.showHiddenFiles = true
        let allShown = (countModel.fileCount, countModel.folderCount)
        try require(defaultsCount == (2, 1) && macShown == (3, 3) && officeShown == 4 && allShown == (6, 4)
                    && countModel.children(of: "").filter { !$0.isDirectory }.count == 3,
                    "Counts ignore display filters: \(defaultsCount) \(macShown) \(officeShown) \(allShown)")
        pass("File and folder counts follow hidden-file, macOS-metadata and Office-temporary filters")

        try require(try FileHash.sha256(source) == before, "Open/cache changed source bytes")
        pass("Opening, searching, refresh and caching preserve source archive bytes")
        let data = try JSONSerialization.data(withJSONObject: ["status": "PASS", "count": results.count, "cases": results],
                                             options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        print("ALL \(results.count) OPEN OPTIMIZATION CHECKS PASSED")
    }
}

private extension String { init(scalar: Unicode.Scalar) { self = String(Character(scalar)) } }

private final class Ticks: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var values: [Int] = []
    private(set) var total = 0
    func add(_ done: Int, _ total: Int) { lock.lock(); values.append(done); self.total = total; lock.unlock() }
}
