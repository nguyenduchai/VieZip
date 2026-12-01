import AppKit
@main struct Wave3 {
  @discardableResult static func t<T>(_ l: String, _ b: () throws -> T) rethrows -> T { let s=DispatchTime.now().uptimeNanoseconds; let r=try b(); print(l, String(format:"%.0f ms", Double(DispatchTime.now().uptimeNanoseconds-s)/1e6)); return r }
  static func main() async throws {
    let base = URL(fileURLWithPath: CommandLine.arguments[1])
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("zb-wave3-\(UUID().uuidString)"); try fm.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    // (a) TGZ: ảnh thu nhỏ từng ô (đọc lại từ đầu) so với một lượt
    let tgz = try LibArchiveReader(url: base.appendingPathComponent("images.tgz"))
    let images = try tgz.listEntries().filter { !$0.isDirectory }
    t("a1 TGZ \(images.count) anh: extractData tung o (cach cu: moi o doc tu dau)") { for e in images { _ = try! tgz.extractData(entry: e, cancellation: WorkCancellation()) } }
    let staging = work.appendingPathComponent("batch"); try fm.createDirectory(at: staging, withIntermediateDirectories: true)
    t("a2 TGZ \(images.count) anh: mot luot extractBatch (cach moi)") { try! tgz.extractBatch(images, to: staging, cancellation: WorkCancellation(), willExtract: { _ in }, didExtract: { _, _ in }) }
    // (b) ZIP: ghi ra dia tung anh (cach cu) so voi doc vao RAM
    let zip = try ZipArchiveReader(url: base.appendingPathComponent("images.zip"))
    let zipImages = try zip.listEntries().filter { !$0.isDirectory }
    let diskOut = work.appendingPathComponent("disk"); try fm.createDirectory(at: diskOut, withIntermediateDirectories: true)
    t("b1 ZIP \(zipImages.count) anh: giai nen ra dia (cach cu)") { for e in zipImages { _ = try! zip.extract(entry: e, to: diskOut) } }
    let written = ArchiveEntry.totalSize(zipImages)
    t("b2 ZIP \(zipImages.count) anh: doc vao RAM (cach moi)") { for e in zipImages { _ = try! zip.extractData(entry: e, cancellation: WorkCancellation()) } }
    print("   ghi dia cach cu: \(written / 1024) KB; cach moi: 0 KB")
    // (c) cache anh: 1500 anh thu nho, cach cu (TIFF->PNG + liet ke ca thu muc moi anh) vs moi
    let ctx = CGContext(data:nil,width:256,height:192,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    for i in 0..<64 { ctx.setFillColor(CGColor(red: Double(i)/64, green: 0.4, blue: 0.7, alpha: 1)); ctx.fill(CGRect(x: i*4, y: 0, width: 4, height: 192)) }
    let image = NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: 256, height: 192))
    let oldDir = work.appendingPathComponent("old-thumbs"); try fm.createDirectory(at: oldDir, withIntermediateDirectories: true)
    var oldBytes = 0
    t("c1 1500 anh thu nho, cach cu (TIFF->PNG, liet ke thu muc moi lan)") {
      for i in 0..<1500 {
        let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        oldBytes += png.count
        try! png.write(to: oldDir.appendingPathComponent("\(i).png"))
        ThumbDiskCache.evictIfNeeded(dir: oldDir, budget: 512 * 1024 * 1024)
      }
    }
    let newDir = work.appendingPathComponent("new-thumbs"); try fm.createDirectory(at: newDir, withIntermediateDirectories: true)
    ThumbDiskCache.overrideDirectory = newDir
    t("c2 1500 anh thu nho, cach moi (JPEG truc tiep, don theo lo)") { for i in 0..<1500 { ThumbDiskCache.store(image, forKey: "k\(i)") } }
    let newBytes = try fm.contentsOfDirectory(at: newDir, includingPropertiesForKeys: [.fileSizeKey]).reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    print("   dung luong: cu \(oldBytes / 1024) KB, moi \(newBytes / 1024) KB")
    // (d) tim trong noi dung 3000 tep: cach cu (tach dong + gap dau tung dong) vs moi (loai nhanh)
    let texts = try ZipArchiveReader(url: base.appendingPathComponent("texts.zip"))
    let textEntries = try texts.listEntries().filter { !$0.isDirectory }
    let cache = work.appendingPathComponent("content")
    _ = await ArchiveModel.scanContentBatched(reader: texts, candidates: textEntries, query: "khong co", cacheDir: cache)
    let files = textEntries.map { cache.appendingPathComponent("files").appendingPathComponent($0.path) }
    let q = ArchiveModel.foldVietnamese("khong co tu nay")
    t("d1 quet 3000 tep khong khop, cach cu") { for u in files { let s = try! String(contentsOf: u, encoding: .utf8); _ = s.components(separatedBy: .newlines).first { ArchiveModel.foldVietnamese($0).contains(q) } } }
    let s2 = DispatchTime.now().uptimeNanoseconds
    for u in files { _ = await ArchiveModel.scanFile(at: u, id: "", foldedQuery: q) }
    print("d2 quet 3000 tep khong khop, cach moi", String(format:"%.0f ms", Double(DispatchTime.now().uptimeNanoseconds-s2)/1e6))
    // (e) bo nho anh xem truoc 8000x6000
    print("e  anh 8000x6000: giai ma goc \(8000*6000*4/1_048_576) MB; ban 2048 diem anh \(2048*1536*4/1_048_576) MB")
  }
}
