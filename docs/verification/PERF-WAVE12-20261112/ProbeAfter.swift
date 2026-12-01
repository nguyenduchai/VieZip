import Foundation
@main struct ProbeAfter {
  @discardableResult static func t<T>(_ label: String, _ body: () throws -> T) rethrows -> T { let s=DispatchTime.now().uptimeNanoseconds; let r = try body(); print(label, String(format:"%.0f ms", Double(DispatchTime.now().uptimeNanoseconds-s)/1e6)); return r }
  static func main() throws {
    let url=URL(fileURLWithPath: CommandLine.arguments[1])
    let reader=try ZipArchiveReader(url:url)
    let raw = try t("2 listEntries (central directory 1 luot)") { try reader.listEntries() }
    let norm = t("3 normalize (khong sap xep)") { ArchiveModel.normalize(raw) }
    let idx = try t("4 prepareIndex (song song)") { try ArchiveModel.prepareIndex(from: norm) }
    let snap = ArchiveModel.SearchSnapshot(entries: norm, folded: idx.foldedPaths, contentMatches: [])
    let req = ArchiveModel.SearchRequest(generation: 1, query: "quyet", scopePath: nil, kind: .all, size: .all, date: .all, hidden: false, mac: true, office: true, accent: true, content: 0, order: [KeyPathComparator(\ArchiveEntry.name)])
    let hits = t("5 loc 'quyet' (nen, co mask)") { ArchiveModel.filter(snapshot: snap, request: req) }
    print("   so ket qua:", hits.count)
    t("5c sap xep theo ten (nen, mot lan)") { _ = ArchiveModel.sorted(hits, by: req.order) }
    let roots = Set(idx.children[""]!.map(\.path))
    let s = t("6 selectionStats thu muc goc (tinh san)") { ArchiveModel.selectionStats(roots, stats: idx.directoryStats, entries: idx.entries, directories: idx.directories) }
    let e = t("6b doi chieu: expandedEntries") { ExtractionPlan.expandedEntries(all: norm, selectedPaths: roots) }
    let ef = e.filter{ !$0.isDirectory }
    print("   khop:", s.files == ef.count, s.directories == e.count - ef.count, s.bytes == ArchiveEntry.totalSize(ef))
    let last = norm.last{ !$0.isDirectory }!
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("zb-probe-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try t("7 extract 1 tep (sau khi liet ke)") { _ = try reader.extract(entry: last, to: tmp.appendingPathComponent("a")) }
    let fresh = try ZipArchiveReader(url: url)
    try t("7b extract 1 tep, reader moi (mo tu cache: dung bang lan dau)") { _ = try fresh.extract(entry: last, to: tmp.appendingPathComponent("b")) }
    try t("7c extract tep tiep theo, reader moi") { _ = try fresh.extract(entry: norm[norm.count/2].isDirectory ? last : norm[norm.count/2], to: tmp.appendingPathComponent("c")) }
  }
}
