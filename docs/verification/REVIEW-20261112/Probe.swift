import Foundation
@main struct Probe {
  static func t(_ label: String, _ body: () throws -> Void) rethrows { let s=DispatchTime.now().uptimeNanoseconds; try body(); print(label, String(format:"%.0f ms", Double(DispatchTime.now().uptimeNanoseconds-s)/1e6)) }
  static func main() throws {
    let url=URL(fileURLWithPath: CommandLine.arguments[1])
    var raw:[ArchiveEntry]=[]; var norm:[ArchiveEntry]=[]
    let reader=try ZipArchiveReader(url:url)
    try t("1 encryptedPaths (CD scan thu cong)") { _ = ZipArchiveReader.encryptedPaths(url) }
    try t("2 listEntries (ZIPFoundation, doc local header)") { raw = try reader.listEntries() }
    t("3 normalize (map+filter+sort localized)") { norm = ArchiveModel.normalize(raw) }
    t("3b chi map+filter, khong sort") { _ = raw.map{$0}.filter{ !$0.path.isEmpty } }
    var idx: ArchiveBrowserIndex?
    try t("4 prepareIndex") { idx = try ArchiveModel.prepareIndex(from: norm) }
    let fm = idx!.foldedPaths
    var hits:[ArchiveEntry]=[]
    t("5 tim 'quyet' (filter, nhu visibleEntries, chua sort)") { hits = norm.filter{ !$0.isDirectory && $0.path.split(separator:"/").allSatisfy{ !$0.hasPrefix(".") } && (fm[$0.id] ?? "").contains("quyet") } }
    print("   so ket qua:", hits.count)
    t("5b sort lai ket qua theo path (du thua)") { _ = hits.sorted{ $0.path.localizedStandardCompare($1.path) == .orderedAscending } }
    t("5c sort theo ten (displayedEntries khi tim)") { _ = hits.sorted(using: [KeyPathComparator(\ArchiveEntry.name)]) }
    t("6 expandedEntries toan bo (inspector chon nhieu/thu muc goc)") { _ = ExtractionPlan.expandedEntries(all: norm, selectedPaths: Set(idx!.children[""]!.map(\.path))) }
    let last = norm.last{ !$0.isDirectory }!
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("zb-probe-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try t("7 extract 1 tep (xem truoc 1 muc)") { _ = try reader.extract(entry: last, to: tmp) }
    try t("7b   trong do: Archive(url:) + subscript tuyen tinh") { let a = try Archive(url:url, accessMode:.read); _ = a[last.path] }
    // Locator miss on a populated cache dir
    let cache = tmp.appendingPathComponent("cache"); 
    for e in norm.prefix(3000) where !e.isDirectory { let u=cache.appendingPathComponent(e.path); try FileManager.default.createDirectory(at:u.deletingLastPathComponent(), withIntermediateDirectories:true); FileManager.default.createFile(atPath:u.path, contents:Data()) }
    t("8 ArchiveFileLocator.existing (miss, cache 3000 tep)") { _ = ArchiveFileLocator.existing(relativePath: "khong/co.txt", in: cache) }
  }
}
