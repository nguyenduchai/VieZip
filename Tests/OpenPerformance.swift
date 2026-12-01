import Foundation

@main
struct OpenPerformance {
    static func elapsed(_ start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
    @MainActor
    static func main() async throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = URL(fileURLWithPath: CommandLine.arguments[2])
        let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: base.appendingPathComponent("expected.json"))) as! [[String: Any]]
        var records: [[String: Any]] = []
        for fixture in fixtures {
            let name = fixture["file"] as! String
            let count = fixture["count"] as! Int
            let url = base.appendingPathComponent(name)
            for run in 1...3 {
                var start = DispatchTime.now().uptimeNanoseconds
                let reader = try ZipArchiveReader(url: url)
                let initMS = elapsed(start)
                start = DispatchTime.now().uptimeNanoseconds
                let entries = try reader.listEntries()
                let listingMS = elapsed(start)
                guard entries.count == count else { fatalError("Incomplete listing") }
                start = DispatchTime.now().uptimeNanoseconds
                _ = ArchiveModel.normalize(entries)
                let normalizeMS = elapsed(start)
                ArchiveOpenCache.invalidate(url: url)
                let model = ArchiveModel()
                start = DispatchTime.now().uptimeNanoseconds
                model.open(url: url)
                var maxGap = 0.0
                while model.isLoading {
                    let tick = DispatchTime.now().uptimeNanoseconds
                    try await Task.sleep(nanoseconds: 8_000_000)
                    maxGap = max(maxGap, elapsed(tick))
                    if elapsed(start) > 120_000 { fatalError("Open timed out") }
                }
                let coldMS = elapsed(start)
                guard model.allEntries.count == count, model.errorMessage == nil else { fatalError("Open failed") }
                start = DispatchTime.now().uptimeNanoseconds
                for _ in 0..<10 { _ = model.folderTree }
                let treeMS = elapsed(start) / 10
                start = DispatchTime.now().uptimeNanoseconds
                model.open(url: url)
                while model.isLoading { try await Task.sleep(nanoseconds: 1_000_000) }
                let warmMS = elapsed(start)
                let record: [String: Any] = ["file": name, "entries": count, "run": run,
                    "readerInitMS": initMS, "listingMS": listingMS, "normalizeMS": normalizeMS,
                    "openColdMS": coldMS, "openCachedMS": warmMS, "folderTreeMS": treeMS,
                    "mainActorMaxTickGapMS": maxGap]
                records.append(record)
                print("\(name) run \(run): open \(Int(coldMS))ms cached \(Int(warmMS))ms main gap \(Int(maxGap))ms tree \(Int(treeMS))ms")
            }
        }
        try JSONSerialization.data(withJSONObject: ["status": "PASS", "runs": records, "optimization": "swiftc -O",
              "scope": "Core metadata listing, index readiness and folder tree; excludes process launch and UI rendering. Cold means application memory cache invalidated, not OS disk cache."], options: [.prettyPrinted, .sortedKeys]).write(to: output)
    }
}
