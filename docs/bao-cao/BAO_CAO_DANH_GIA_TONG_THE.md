# Đánh giá tổng thể ZipBrowser — giao diện và thuật toán

Ngày 12/11/2026. Phạm vi: toàn bộ mã nguồn hiện hành trên nhánh `codex/content-browser`, khoảng 7.000 dòng mã ứng dụng ngoài ZIPFoundation. Bản đánh giá ban đầu chưa sửa mã. **Đợt 1 và 2 đã triển khai ở build 25** (mục 6), **đợt 3 ở build 26** (mục 7), **đợt 4 ở build 27** (mục 8), **đợt 5 ở build 28** (mục 9). Giao diện được đánh giá từ mã nguồn, chưa xem trên ứng dụng đang chạy.

## 1. Kết luận nhanh

Kiến trúc đã đúng hướng: mở tệp và dựng chỉ mục chạy nền, có cache snapshot, giải nén qua staging, khung cửa sổ không dựng lại khi đổi tab. Còn các điểm nghẽn sau:

1. **Mở ZIP lớn chậm vì ba bước thừa.** Bản đo trên ZIP 100.000 mục mất khoảng 4,3 giây. Trong đó 1,7 giây là sắp xếp toàn bộ không cần thiết và 1,35 giây là đọc local header của từng mục. Riêng phần quét central directory chỉ cần 3–7 ms.
2. **Xem trước một tệp trong ZIP lớn mất khoảng 0,45 giây**, vì mỗi lần giải nén một mục phải dò tuyến tính toàn bộ archive. Ở chế độ Lưới, việc này lặp lại cho từng ảnh.
3. **Luồng giao diện bị treo khoảng 3 giây** khi chọn nhiều mục hoặc chọn một thư mục lớn. Vùng Thông tin tính lại toàn bộ cây con và sắp xếp ngay trong `body`.
4. **Gõ tìm kiếm bị khựng** trên archive lớn. Mỗi phím gây ra một lượt lọc khoảng 230 ms và một lượt sắp xếp khoảng 790 ms trên MainActor, không có debounce.
5. **Giao diện chưa có hệ quy chuẩn chung.** Mã dùng 12 cỡ chữ cố định và 16 giá trị lề khác nhau. Ba chế độ xem có menu chuột phải, cách sắp xếp và cách bấm đúp khác nhau. Thanh đáy chứa quá nhiều thông tin.

## 2. Số đo

Đo trên Apple M1 Pro, bản `swiftc -O`, ZIP tổng hợp 100.000 tệp có tên tiếng Việt, 3 cấp thư mục. Mã đo và kết quả lưu tại `docs/verification/REVIEW-20261112/`.

| Bước | Thời gian | Ghi chú |
|---|---:|---|
| Quét central directory thủ công (`encryptedPaths`) | 3–7 ms | Đã có sẵn trong mã |
| `listEntries` qua ZIPFoundation | 1.348 ms | Đọc thêm local header của từng mục, tức 100.000 lần seek |
| `normalize`: map, lọc và **sắp xếp localized** | 1.702 ms | Nếu bỏ sắp xếp chỉ còn 11 ms |
| `prepareIndex` | 1.261 ms | Gồm gập dấu và sắp xếp từng thư mục |
| Lọc tìm kiếm "quyet", mỗi phím | 228 ms | Chạy trên MainActor |
| Sắp xếp kết quả theo tên khi tìm | 788 ms | Chạy trên MainActor ở mỗi phím |
| `expandedEntries` cho cả thư mục gốc | 2.888 ms | Chạy trong `body` của Inspector |
| Giải nén 1 tệp để xem trước | 445 ms | 427 ms nằm ở `archive[path]` dò tuyến tính |

## 3. Thuật toán và hiệu suất

Mức ưu tiên: **P0** ảnh hưởng rõ đến người dùng với archive lớn, **P1** nên sửa, **P2** dọn dẹp.

### P0-1. Liệt kê ZIP chỉ từ central directory

`ArchiveReader.swift:308`. `listEntries` lặp qua `Archive` của ZIPFoundation. Iterator này đọc local file header, và cả data descriptor nếu có, của **từng** mục (`ZipFoundation/Archive.swift:227-254`). Hệ quả là N lần seek ngẫu nhiên trên tệp. Trên ổ mạng hoặc tệp iCloud chưa tải về, chi phí còn lớn hơn nhiều. Mã chỉ cần local header để lấy extra field thời gian, và trường UT trong central directory đã có mtime.

**Đề xuất:** mở rộng bộ quét central directory đang có trong `encryptedPaths` thành bộ liệt kê đầy đủ. Đọc CD một lần vào RAM để lấy tên (theo `Entry.decodedPath`), kích thước, CRC, phương pháp nén, cờ mã hóa và thời gian DOS/UT. Đồng thời lưu `offset local header` cho từng mục. Gộp luôn bước quét mã hóa vào lượt đọc này để bỏ hai lần đọc CD. Dự kiến thời gian liệt kê giảm từ khoảng 1,35 s xuống dưới 100 ms. Cần đối chiếu lại bộ kiểm tra ngày giờ `zipDateParity` (24.481 mục).

### P0-2. Bỏ sắp xếp toàn cục khi mở

`ArchiveModel.swift:419`. `normalize` sắp xếp toàn bộ danh mục bằng `localizedStandardCompare`, tốn 1,7 s. Kết quả này chỉ dùng để giữ thứ tự cho kết quả tìm kiếm, mà thứ tự đó lại bị sắp xếp lần nữa theo tên (P0-4). Cây và danh sách từng thư mục đã được sắp xếp riêng trong `prepareIndex`.

**Đề xuất:** bỏ `.sorted` trong `normalize`. Nếu cần thứ tự ổn định, sắp xếp riêng phần kết quả tìm kiếm, vốn ít hơn nhiều. Trong `prepareIndex`, thay `localizedStandardCompare` lặp lại bằng khóa so sánh tính sẵn một lần cho mỗi tên. Có thể dùng chuỗi đã gập về dạng chuẩn cho trường hợp phổ biến và chỉ gọi so sánh localized khi hai khóa bằng nhau.

### P0-3. Tra mục ZIP theo offset, không dò tuyến tính

`ArchiveReader.swift:387-402`. Mỗi lần giải nén một mục để xem trước, mở bằng ứng dụng, làm ảnh thu nhỏ hay kéo ra Finder đều phải làm ba việc:

- gọi `isEncryptedArchive`, tức đọc lại toàn bộ central directory;
- mở `Archive(url:)`;
- gọi `archive[entry.path]`, tức `first { $0.path == path }` trên iterator đọc local header (`ZipFoundation/Archive.swift:275`).

Một lượt như vậy mất khoảng 445 ms với ZIP 100.000 mục. Ở chế độ Lưới có N ảnh thì chi phí là O(N × số mục).

**Đề xuất:** khi mở, tính cờ mã hóa một lần và giữ lại trong reader. Dùng bảng `path → offset local header` lấy từ P0-1 để đọc thẳng mục cần lấy. Có thể dùng `Archive` và dựng `Entry` theo offset, hoặc tự đọc stream rồi inflate bằng `Data+Compression` sẵn có. Dự kiến thời gian giảm từ 445 ms xuống khoảng 1 ms cộng thời gian giải nén thật.

### P0-4. Tìm kiếm: ra khỏi MainActor, có debounce, không sắp xếp hai lần

`ArchiveModel.swift:203-238`, `ContentView.swift:276`.

- `visibleEntries` lọc toàn bộ danh mục ngay trong `body` ở mỗi phím. `isVisiblePath` còn `split("/")` đường dẫn cho từng mục, tạo nhiều cấp phát bộ nhớ.
- Kết quả bị sắp xếp theo đường dẫn, sau đó `displayedEntries` sắp xếp lại theo tên (`isDefault` luôn sai khi đang tìm). Lượt thứ hai tốn khoảng 790 ms.

**Đề xuất:**

1. Lưu cờ hiển thị vào chỉ mục cho từng mục dưới dạng bitmask (ẩn dấu chấm, `__MACOSX`, `~$`). Khi lọc, chỉ cần so bit.
2. Debounce khoảng 150 ms và chạy lọc trong `Task.detached` trên snapshot bất biến. Giao diện giữ kết quả cũ kèm chỉ báo nhỏ cho tới khi có kết quả mới.
3. Lọc tăng dần: nếu từ khóa mới chứa từ khóa cũ thì lọc trên kết quả cũ.
4. Chỉ sắp xếp một lần theo cột người dùng chọn. Với từ khóa rất ngắn, giới hạn số kết quả hiển thị, ví dụ 5.000 kết quả kèm thông báo.

### P0-5. Tổng hợp thư mục tính sẵn, không tính trong `body`

`ExtractionPlan.expandedEntries` (`ExtractionService.swift:38`) có độ phức tạp O(n·độ sâu), sau đó sắp xếp localized toàn bộ kết quả. Hàm này đang được gọi trực tiếp khi vẽ giao diện:

- `BrowserPanels.swift:188`: tóm tắt khi chọn nhiều mục, ví dụ ⌘A ở thư mục gốc làm treo khoảng 3 s, và lặp lại ở mỗi lần vẽ;
- `BrowserPanels.swift:222`: mục "Bên trong" khi chọn **một thư mục**, là thao tác rất thường gặp;
- `BrowserPanels.swift:275-321`: thuộc tính `expanded` của hộp Giải nén được gọi 5 lần trong một lần vẽ;
- `ContentView.swift:974`: tính `progressTotal` trên MainActor.

**Đề xuất:** trong `prepareIndex`, chạy một lượt từ lá lên gốc để lưu cho mỗi thư mục: số tệp, số thư mục con, tổng dung lượng và tổng dung lượng nén. Tóm tắt một lựa chọn bằng cách cộng số liệu của các gốc được chọn, sau khi bỏ những mục là con của mục khác cũng được chọn. Chi phí khi đó là O(số mục chọn × độ sâu). Chỉ gọi `expandedEntries`, và chỉ sắp xếp, khi thực sự giải nén.

### P1-1. RAR gọi `lsar` hai lần khi mở

`ArchiveReader.swift:724` và `:764`. `init` chạy `lsar -j` trên toàn bộ archive chỉ để kiểm tra, sau đó `listEntries` chạy lại đúng lệnh đó. Với RAR lớn, thời gian mở tăng gấp đôi.

**Đề xuất:** giữ kết quả đã phân tích từ `init`, hoặc chỉ kiểm tra bằng lệnh nhẹ, rồi trả lại kết quả đó ở lần liệt kê đầu tiên.

### P1-2. `ArchiveFileLocator` quét cả cây thư mục khi không khớp

`ArchiveReader.swift:84-97`. Khi không khớp chính xác, hàm gọi `subpathsOfDirectory` trên **cả** thư mục cache. Cache càng lớn thì mỗi lần không khớp càng chậm: 31 ms với 3.000 tệp. Trong `RarArchiveReader.extractBatch`, hàm này được gọi cho mọi tệp tên tiếng Việt bị unar đổi sang NFD, nên chi phí là O(n²).

**Đề xuất:** chỉ liệt kê thư mục cha của đường dẫn, rồi so tên theo tương đương Unicode (`==` của Swift). Nếu cần duyệt từng cấp thư mục, giữ một bảng đã chuẩn hóa NFC.

### P1-3. Cache ảnh thu nhỏ

`ThumbCache.swift`.

- `store` gọi `evictIfNeeded` ở **mỗi** ảnh. Hàm này liệt kê và đọc thuộc tính của toàn bộ thư mục cache, nên chi phí là O(n²) khi cache lớn. Nên dọn theo lô, ví dụ sau mỗi 50 ảnh hoặc khi ứng dụng rảnh, và giữ tổng dung lượng trong bộ nhớ.
- Ảnh được mã hóa thành PNG qua TIFF, vừa chậm vừa nặng. Nên dùng `CGImageDestination` với HEIC hoặc JPEG chất lượng 0,8, mã hóa trực tiếp từ `CGImage`.
- `image(forKey:)` ghi mtime ở mỗi lần đọc. Nên bỏ, hoặc chỉ cập nhật khi mtime đã cũ hơn một ngày.
- Thêm cache trong RAM bằng `NSCache` để cuộn lại không phải đọc đĩa.

### P1-4. Ảnh thu nhỏ trong Lưới ghi nguyên ảnh ra đĩa

`GalleryView.swift:148`. Mỗi ảnh thu nhỏ đi qua `extractedURLAsync`, tức giải nén **toàn bộ** ảnh vào thư mục tạm. Một nghìn ảnh 5 MB là khoảng 5 GB ghi đĩa. Với TAR.GZ hoặc 7z solid, mỗi ảnh còn phải giải nén lại từ đầu archive.

**Đề xuất:** với ảnh nhỏ hơn khoảng 32 MB, giải nén vào `Data` trong RAM rồi gọi `CGImageSourceCreateWithData`. Với TAR/7z, gom các ô đang hiện thành một lượt `extractBatch`.

### P1-5. Xem trước

`PreviewPane.swift`.

- Ảnh nhỏ hơn 32 MB được giải mã ở **độ phân giải gốc** (dòng 333). Ảnh JPEG 50 MP chiếm khoảng 200 MB RAM, trong khi vùng xem chỉ rộng khoảng 300 pt. Nên downsample về khoảng 2 lần kích thước vùng xem, ví dụ 2.048 px, và chỉ tải bản gốc khi người dùng phóng to quá 100%.
- PDF bị phân tích hai lần: lần đầu ở nền để kiểm tra (dòng 340), lần sau trên luồng giao diện trong `updateNSView`. Nên chuyển luôn đối tượng `PDFDocument` đã mở sang view.
- Văn bản mã cũ, như Windows-1258 hay TCVN3 của tài liệu tiếng Việt cũ, thường không được nhận đúng mã. Tìm trong nội dung (`scanFile`) chỉ đọc UTF-8 nên bỏ sót các tệp này. Nên dùng chung hàm `readText` có thử thêm mã.

### P1-6. Kéo ra Finder chặn luồng giao diện

`ColumnBrowserView.swift:17`. Với tệp nhỏ hơn hoặc bằng 32 MB chưa có trong cache, `extractedURL` giải nén **đồng bộ trên luồng chính** ngay lúc bắt đầu kéo. Kết hợp với P0-3, việc này làm khựng hơn 0,5 s. Với RAR, cần khởi chạy cả tiến trình `unar`.

**Đề xuất:** hạ ngưỡng xuống khoảng 2 MB, hoặc dùng file promise cho mọi tệp chưa có trong cache.

### P1-7. Tìm trong nội dung

`ArchiveModel.swift:502-551`.

- Danh sách ứng viên được lọc hai lần trên toàn bộ danh mục ở mỗi phím, trước cả bước debounce. Nên chuyển phần lọc vào sau debounce và làm một lần.
- `scanFile` tách tệp thành mảng dòng rồi gập dấu từng dòng. Nên gập dấu cả văn bản một lần, tìm vị trí khớp, rồi mới cắt ra dòng chứa nó.
- Quét theo cụm 8 tệp và chờ cả cụm xong mới sang cụm sau, nên một tệp chậm giữ cả cụm. Nên dùng task group giữ cố định số việc đang chạy, ví dụ 8.
- `.onChange(of: searchInContent)` được khai báo **hai lần** (`ContentView.swift:391` và `:661`), nên mỗi lần bật hoặc tắt sẽ chạy quét hai lần.

### P2. Dọn dẹp thuật toán và mã chết

- `ArchiveOpenCache`: cách giới hạn hiện tại theo số mục và tổng dung lượng là hợp lý. Có thể bỏ việc tính lại `reduce` trong vòng lặp bằng cách giữ một biến tổng.
- `ExtractionService.validateTarget` gọi `stat` cho mọi cấp thư mục của mọi mục, và chạy hai lần. Nên nhớ các thư mục đã kiểm tra.
- Mã chết: `CompactTabLayout`, chỉ test dùng còn `TabStrip` tự tính bố cục, nên bộ `test-compact-tabs` đang kiểm tra mã không chạy; `runShell`; `outlineChildren`; `deletingLastPathComponentOrRoot`; `scanContent(...)` ("API cũ cho test" nhưng không còn nơi gọi); `doubleClickOpensFile()` luôn trả `true`; `DirectoryPreview`, vì Inspector không bao giờ mở Xem trước cho thư mục.
- Số liệu không khớp: `fileCount` chỉ trừ tệp bắt đầu bằng dấu chấm. Khi bật "Ẩn metadata macOS" hoặc "Ẩn tệp tạm Office", số "N tệp" vẫn tính cả `__MACOSX/…` và `~$…`. `folderCount` cũng tính cả thư mục ẩn.
- Mặc định không khớp: Cài đặt ghi cỡ chữ xem trước là 13 pt, nhưng `PreviewPane` dùng `@AppStorage("textPreviewFontSize") = 12`.

## 4. Giao diện và bố cục

Phần này giữ nguyên các quy tắc đã chốt trong `scripts/check-ui-structure.py` (W1–W7, T1–T5, S1–S3, M1–M2): khung cửa sổ không dựng lại theo tab, `safeAreaBar`, chỉ một nút thu gọn cây thư mục của hệ thống, chỉ một nút Xem trước.

### 4.1 Cân đối chiều dọc

Mỗi lớp giao diện chiếm khoảng:

- thanh công cụ: 52 pt;
- hàng tab: 48 pt;
- hàng lọc khi tìm kiếm: khoảng 30 pt;
- thanh đáy dạng viên nang: 34 pt cộng 10 pt lề.

Ở cửa sổ mặc định cao 760 pt, các lớp này chiếm khoảng 19–23% chiều cao. Khi chỉ mở **một** tệp, tên tệp xuất hiện hai lần: trên tiêu đề cửa sổ (`windowTitle`) và trên hàng tab.

**Đề xuất:**

- Giảm hàng tab xuống 40 pt: viên nang 32 pt cộng 4 pt lề trên dưới.
- Thêm tùy chọn ẩn hàng tab khi chỉ có một tab, giống Safari và Finder. Khi đó tên tệp chỉ còn ở tiêu đề.

### 4.2 Thanh đáy quá tải

Một viên nang 34 pt đang chứa: đường dẫn, số mục, phần đã chọn kèm dung lượng, tiến trình kèm nút Hủy, chỉ báo "Đang chuẩn bị tệp…", huy hiệu định dạng và nhãn "Chỉ đọc". Đường dẫn có `layoutPriority(-1)` nên bị bóp hoặc mất đầu tiên khi cửa sổ hẹp hoặc khi đang giải nén. Nhãn "Chỉ đọc" luôn đúng với mọi archive (`isReadOnly` luôn `true`), nên chiếm chỗ thường trực mà không mang thông tin mới.

**Đề xuất:**

- **Trái:** đường dẫn kiểu Finder, ưu tiên giữ lại.
- **Phải:** một vùng trạng thái duy nhất, ưu tiên theo thứ tự tiến trình, rồi lựa chọn, rồi số mục.
- Đưa "Chỉ đọc" và định dạng vào tooltip hoặc vùng Thông tin. Có thể giữ huy hiệu định dạng nếu muốn.
- Chuyển chỉ báo "Đang chuẩn bị tệp…" thành vòng quay nhỏ cạnh số mục.

### 4.3 Hàng lọc tìm kiếm

Hàng lọc có 4 Picker với độ rộng tối đa đặt tay khác nhau (180, 130, 140, 130), một checkbox và cảnh báo màu cam nằm cùng hàng. Ở cửa sổ hẹp, cảnh báo bị đẩy ra ngoài. Hàng này cũng chưa cho biết bộ lọc nào đang bật.

**Đề xuất:**

- Hiển thị phạm vi tìm kiếm thành segmented control "Toàn bộ | Thư mục này", đặt đầu hàng.
- Gom Loại, Dung lượng và Ngày vào một nút "Bộ lọc" có số bộ lọc đang bật. Mỗi bộ lọc đang bật hiện thành thẻ có nút ✕.
- Đặt cảnh báo kết quả chưa đủ thành dòng phụ dưới hàng.
- Kết quả tìm kiếm hiện bỏ qua **thư mục** (`!e.isDirectory`), nên không tìm được thư mục theo tên. Nên cho phép tìm thư mục, ít nhất qua bộ lọc Loại.

### 4.4 Chế độ Cột

`folderColumnWidth` chia đều bề rộng khi có ít cột. Khi chỉ có cột gốc, cột này kéo **hết cửa sổ**, mũi tên › nằm sát mép phải và mắt phải quét rất xa. Mọi cột cũng dùng chung độ rộng của cột rộng nhất.

**Đề xuất:**

- Mỗi cột rộng vừa nội dung của chính nó, trong khoảng 200–340 pt.
- Để vùng còn lại trống như Finder, hoặc giới hạn mức giãn tối đa khoảng 1,5 lần độ rộng vừa nội dung.
- Thay `simultaneousGesture(TapGesture(count:2))` trên từng hàng bằng `contextMenu(forSelectionType:primaryAction:)` như Table đang dùng. Cách bấm đúp sẽ đồng nhất và mỗi hàng bớt một gesture.

### 4.5 Thống nhất ba chế độ xem

| Hành vi | Danh sách | Cột | Lưới |
|---|---|---|---|
| Bấm đúp | `primaryAction` | `TapGesture(count:2)` | `clickCount` của NSEvent |
| Menu nhiều mục | Có | Không | Không |
| Nhãn menu | Chuỗi literal | `L10n.text` | Trộn hai cách |
| Theo thứ tự sắp xếp | Có | Không | **Không** (bỏ qua `sortOrder`) |
| Thư mục trước | Chỉ khi sắp xếp Tên tăng dần | Luôn luôn | Luôn luôn |

**Đề xuất:**

- Dùng một hàm dựng menu chuột phải chung, gồm Mở, Mở bằng…, Xem nhanh, Giải nén…, Thông tin, Chia sẻ… và Sao chép đường dẫn trong archive. Hàm này cũng hỗ trợ chọn nhiều mục.
- Lưới dùng cùng `displayedEntries(sortedBy:)` với Danh sách.
- Quy ước thư mục luôn đứng trước ở mọi chiều sắp xếp, hoặc thêm thành một tùy chọn.

### 4.6 Vùng bên phải (Inspector)

- Đầu mục gồm biểu tượng, tên hai dòng và dòng phụ, nằm cùng hàng với cụm nút thu phóng (3 nút cộng nhãn rộng 48 pt). Ở độ rộng tối thiểu 240 pt, tên bị cắt nhiều. **Đề xuất:** chuyển cụm thu phóng hoặc cỡ chữ xuống một thanh nhỏ ở góc dưới phải của thẻ xem trước. Đầu mục khi đó giống hệt giữa Xem trước và Thông tin.
- Khi đang tải bản xem trước, chỉ báo đang hiện "Đang giải nén để xem trước…". Nên hiện thêm tiến độ, hoặc ít nhất có nút Hủy, khi tệp lớn hơn khoảng 8 MB.
- Khi mở archive, lớp phủ chỉ ghi "Đang xử lý…" và **không có nút Hủy**, dù mã đã có `openCancellation`. Nên hiện "Đang mở ‹tên›…" kèm nút Hủy và số mục đã đọc.

### 4.7 Hệ quy chuẩn kiểu chữ và khoảng cách

Mã đang dùng 12 cỡ chữ cố định (10, 11, 12, 12.5, 13, 22, 23, 32, 34, 36, 48…) xen với font ngữ nghĩa (`.caption`, `.callout`). Lề có 16 giá trị: 1, 2, 3, 4, 5, 6, 8, 10, 12, 13, 14, 15, 16, 20, 22, 24. Tiêu đề cột ở chế độ Cột cố định 11 pt nên không theo cài đặt "Cỡ chữ danh sách".

**Đề xuất:** gom vào một tệp `DesignTokens.swift`:

- **Khoảng cách:** 4, 8, 12, 16, 20, 24. Lề vùng là 12, lề hộp thoại là 20.
- **Chữ:** chỉ dùng font ngữ nghĩa `.title3`, `.headline`, `.body`, `.callout`, `.caption`, `.caption2`. Phần bảng và cột co giãn theo `browserFontSize`.
- **Bo góc:** 10 cho thẻ, 6 cho huy hiệu.
- **Độ cao hàng:** 24 (gọn) và 30 (thoáng).

Thêm một quy tắc vào `check-ui-structure.py` để cấm `.system(size:)` ngoài tệp token. Cách này phù hợp với quy ước kiểm giao diện bằng script vì giao diện không được xem trực tiếp.

### 4.8 Trạng thái trống và hộp thoại

- `SearchEmptyView` và `FolderEmptyView` tự dựng, trong khi Xem trước dùng `ContentUnavailableView`. Nên dùng `ContentUnavailableView.search(text:)` và `ContentUnavailableView` cho mọi trạng thái trống để đồng nhất với hệ thống.
- Kích thước hộp thoại đặt tay theo từng nơi (720×580, 460×420, 560, 580, 600). Nên dùng chung 2 cỡ: 560 cho biểu mẫu và 720×560 cho xem nhanh.
- Màn hình bắt đầu đọc UserDefaults và gọi `fileExists` cho từng tệp gần đây ở mỗi lần vẽ. Nên dùng `workspace.recentArchiveURLs`, vốn đã có và tự cập nhật.

## 5. Lộ trình đề xuất

| Đợt | Nội dung | Kết quả mong đợi | Cách kiểm |
|---|---|---|---|
| 1 (P0, thuật toán) | P0-1, P0-2, P0-3 | Mở ZIP 100.000 mục dưới 1,5 s, xem trước 1 tệp dưới 20 ms | `benchmark-open.sh` thêm fixture 100.000 mục, chạy lại toàn bộ bộ kiểm tra hồi quy, Unicode và ngày giờ |
| 2 (P0, giao diện mượt) | P0-4, P0-5, bỏ `onChange` trùng | Gõ tìm kiếm không khựng, chọn thư mục hoặc ⌘A không treo | Thêm ca đo thời gian chặn MainActor khi tìm và khi chọn |
| 3 (P1) | RAR, Locator, cache ảnh, Lưới, Xem trước, kéo ra Finder | Cuộn Lưới nghìn ảnh không ghi GB ra đĩa, RAM xem ảnh ổn định | Đo dung lượng thư mục tạm và RAM tối đa |
| 4 (Giao diện) | 4.1–4.8, token thiết kế, quy tắc checker mới | Bố cục gọn và thống nhất giữa các chế độ | `check-ui-structure.py` thêm quy tắc, người dùng gửi ảnh chụp sau khi cài |
| 5 (P2) | Mã chết, số liệu đếm, mặc định lệch | Mã gọn, số liệu đúng | Bộ kiểm tra hiện có |

Đợt 1 và 2 không đổi hành vi nghiệp vụ, như phạm vi chỉ đọc, staging hay chính sách trùng tên, nên rủi ro thấp và kiểm chứng được tự động. Đợt 4 đổi giao diện, cần người dùng duyệt qua ảnh chụp.

## 6. Kết quả triển khai đợt 1–2 (build 25, 12/11/2026)

Đo lại trên cùng ZIP 100.000 mục và cùng máy (`docs/verification/PERF-WAVE12-20261112/`).

| Thao tác | Trước | Sau |
|---|---:|---:|
| Liệt kê ZIP | 1.348 ms | ~480 ms |
| Chuẩn hóa danh mục | 1.702 ms | ~20 ms |
| Dựng chỉ mục | 1.261 ms | ~840 ms |
| **Tổng thời gian mở** | **~4,3 s** | **~1,3 s** |
| Lọc tìm kiếm mỗi phím | 228 ms trên MainActor | ~80 ms ở nền, sau 120 ms chờ gõ |
| Sắp xếp kết quả theo tên | 788 ms trên MainActor | ~170 ms ở nền |
| Thống kê thư mục gốc / ⌘A | 2.888 ms trên MainActor | dưới 1 ms |
| Giải nén 1 tệp để xem trước | 445 ms | 2–5 ms; lần đầu sau khi mở lại từ cache ~280 ms |

Những gì đã làm:

- **P0-1 và P0-3.** Đọc central directory một lần bằng `pread`, ghép đúng các `Entry` như iterator cũ. Ghi nhớ vị trí bản ghi của từng mục và tập mục mã hóa, gắn với dấu vân tay tệp. Mỗi lần tra đều xác nhận lại tên mục; nếu không khớp thì dò tuyến tính như cũ. Giờ DOS được nhớ theo mã để không phải chuyển đổi lại.
- **P0-2.** Bỏ bước sắp xếp toàn bộ danh mục khi mở. Gộp dấu chạy song song. Sắp xếp từng thư mục vẫn chạy tuần tự, vì đã đo được rằng so sánh theo ngôn ngữ chạy song song còn chậm hơn. Xuất danh mục vẫn sắp theo đường dẫn, nhưng làm ở nền.
- **P0-4.** Mỗi mục có cờ ẩn tính sẵn. Tìm theo tên được debounce, lọc và sắp xếp ở nền, tự hủy khi điều kiện đổi. Trong lúc chờ, bảng vẫn giữ kết quả cũ.
- **P0-5.** Chỉ mục có thêm tổng hợp hậu duệ của từng thư mục. Inspector, hộp Giải nén và tổng tiến trình đọc từ số liệu này. Đã bỏ `onChange` bị lặp của tìm trong nội dung.

Kiểm chứng: 443 ca tự động đạt, gồm 4 ca mới:

- danh mục mới khớp cách đọc cũ trên 64 ZIP / 24.525 mục, kể cả ZIP do `ditto` tạo;
- tra vị trí vẫn đúng sau khi tệp bị ghi lại tại chỗ;
- thống kê khớp `expandedEntries` trên 128 lựa chọn;
- tìm nền khớp tìm đồng bộ.

Ngoài ra: cấu trúc giao diện 45/45, bản địa hóa đạt, đã chạy thử bản cài thật. Giao diện chưa được Claude xem trực tiếp.

Còn lại: dựng chỉ mục vẫn tốn khoảng 0,35 s cho sắp xếp theo ngôn ngữ và khoảng 0,3 s cho băm tên tiếng Việt. Giải nén toàn bộ vẫn chạy `expandedEntries` ở nền, mất khoảng 2,9 s trước khi bắt đầu ghi. Đợt 3 xem mục 7, đợt 4 xem mục 8, đợt 5 xem mục 9.

## 7. Kết quả triển khai đợt 3 (build 26, 12/11/2026)

Đo trên fixture tổng hợp, Apple M1 Pro. Mã đo và kết quả lưu trong `docs/verification/PERF-WAVE3-20261112/`.

| Hạng mục | Cách cũ | Cách mới |
|---|---:|---:|
| Lưới TGZ 150 ảnh: lấy từng ô so với giải nén một lượt | 824 ms | 71 ms |
| Lưới ZIP 150 ảnh: ghi ra đĩa so với đọc vào RAM | 149 ms, ghi 33 MB | 32 ms, ghi 0 MB |
| Lưu 1.500 ảnh thu nhỏ vào cache | 8.401 ms | 1.040 ms |
| Bộ nhớ xem ảnh 8000×6000 | 183 MB | 12 MB (bản gốc chỉ tải khi phóng to) |
| Mở RAR | chạy `lsar` 2 lần | 1 lần |
| Định vị tệp không có trong cache 3.000 tệp | 31 ms | 0,7 ms |

Những gì đã làm:

- **P1-1.** Kết quả `lsar -j` của bước kiểm tra lúc mở được dùng lại đúng một lần, kèm dấu vân tay tệp.
- **P1-2.** `ArchiveFileLocator` dò tên tương đương Unicode theo từng cấp thư mục, không quét cả cây cache.
- **P1-3.** Cache ảnh:
  - dọn theo lô (64 ảnh hoặc 16 MB);
  - mã hóa thẳng từ `CGImage`: JPEG 0,8 cho ảnh không trong suốt, PNG khi có alpha;
  - thêm `NSCache` trong RAM;
  - đọc ảnh không ghi lại ngày sửa, trừ khi ảnh đã cũ hơn một ngày;
  - cache PNG của bản cũ vẫn đọc được.
- **P1-4.** Ảnh thu nhỏ ZIP/RAR được làm từ RAM (`extractData`, có kiểm tra CRC và dung lượng). Với TAR/7Z, ảnh của thư mục đang xem được giải nén một lượt vào cache tab, các ô chờ lượt này xong rồi mới tự lấy ảnh.
- **P1-5.** Xem trước:
  - ảnh lớn hơn 2048 điểm ảnh hiện bản giảm nhưng giữ đúng kích thước logic, nên mức 100% không đổi; bản gốc chỉ tải khi phóng to cần thêm điểm ảnh;
  - PDF chỉ phân tích một lần ở nền;
  - văn bản đọc theo thứ tự UTF-8 → mã có BOM → Windows-1258.
- **P1-6.** Kéo ra Finder chỉ giải nén đồng bộ với tệp đến 2 MB; tệp lớn hơn dùng file promise.
- **P1-7.** Tìm trong nội dung:
  - lọc ứng viên sau debounce và ngoài MainActor;
  - giữ cửa sổ 8 tệp chạy liên tục thay vì chờ từng cụm;
  - đọc được tệp Windows-1258.

Chạy thử trên bản cài: tạm đặt kiểu xem mặc định là Lưới.

- **TGZ phẳng 150 ảnh:** ảnh được giải nén một lượt vào cache tab, 20 ảnh thu nhỏ của các ô đang hiện được tạo.
- **ZIP:** 20 ảnh thu nhỏ, không có thư mục giải nén tạm nào.

Cài đặt đã được khôi phục. Đã xóa ảnh thu nhỏ do lần thử tạo ra (cache trước đó trống).

Điểm chưa đạt hoặc cần lưu ý:

- **Tìm trong nội dung không nhanh hơn.** Thời gian quét mỗi tệp tương đương cách cũ; lượt đo đơn còn chậm hơn 10–15%. Bước "loại nhanh" đã thử rồi bỏ, vì tệp không khớp vẫn phải gộp dấu toàn bộ nên chỉ tốn thêm công.
- **JPEG không phải lúc nào cũng nhỏ hơn.** Với ảnh tổng hợp kẻ sọc màu phẳng, JPEG lớn hơn PNG (5,4 MB so với 2,1 MB cho 1.500 ảnh). Ảnh chụp hoặc ảnh scan thật thường cho kết quả ngược lại, nhưng chưa đo trên dữ liệu thật.
- **Giới hạn của Lưới TAR/7Z:** chỉ áp dụng cho tối đa 400 ảnh hoặc 512 MB mỗi thư mục, và mỗi ảnh tối đa 32 MB.
- **Kéo RAR nhỏ hơn 2 MB** vẫn khởi chạy `unar` đồng bộ.
- Giao diện chưa được Claude xem trực tiếp.

## 8. Kết quả triển khai đợt 4 — giao diện (build 27, 12/11/2026)

Bằng chứng nằm trong `docs/verification/UI-WAVE4-20261112/`. **Claude chưa xem giao diện trực tiếp**, nên các thay đổi bố cục dưới đây cần được duyệt qua ảnh chụp.

| Mục | Đã làm |
|---|---|
| 4.1 Chiều dọc | Hàng tab giảm từ 48 xuống 40 điểm (viên nang 32, tab 26, nút + 32). |
| 4.2 Thanh đáy | Đường dẫn được ưu tiên giữ chỗ. Bên phải chỉ còn một vùng trạng thái: tiến trình, rồi lựa chọn, rồi số mục; "Đang chuẩn bị tệp…" thành vòng quay nhỏ. Nhãn "Chỉ đọc" thường trực đã bỏ; thông tin chỉ đọc và số tệp, thư mục, tổng dung lượng chuyển vào chú thích của huy hiệu định dạng. |
| 4.3 Hàng lọc | Phạm vi là segmented control đặt đầu hàng. Loại, Dung lượng và Ngày sửa gom vào một nút "Bộ lọc (n)". Bộ lọc đang bật hiện thành thẻ có ✕. Cảnh báo kết quả chưa đủ nằm ở dòng riêng. Thêm loại "Thư mục": tìm thư mục (kể cả thư mục suy ra từ đường dẫn tệp) theo tên của chính nó. |
| 4.4 Cột | Mỗi cột rộng vừa nội dung của nó (200–340), chỉ giãn thêm tối đa 50%, phần còn lại để trống như Finder. Bấm đúp dùng hành động chính của hệ thống (`primaryAction`), không gắn cử chỉ cho từng hàng. |
| 4.5 Thống nhất | Một `EntryContextMenu` dùng cho Danh sách, Cột và Lưới: Mở, Mở bằng…, Xem nhanh, Giải nén…, Thông tin, Chia sẻ…, Sao chép đường dẫn; menu nhiều mục ở cả ba kiểu xem. Lưới theo cột sắp xếp của bảng. Thư mục luôn đứng trước ở mọi cột và mọi chiều. |
| 4.6 Inspector | Đầu mục chiếm cả hàng, giống nhau giữa Xem trước và Thông tin. Nút thu phóng/cỡ chữ nổi ở góc dưới phải của thẻ. Tệp lớn hơn 8 MB có nút Hủy khi đang giải nén. Lớp phủ khi mở tệp hiện "Đang mở ‹tên›…" kèm nút Hủy (Esc). |
| 4.7 Token | Thêm `DesignTokens.swift` cho khoảng cách, bo góc, độ cao hàng (24/30), hàng tab, thanh đáy, cỡ hộp thoại và cỡ chữ cố định. Cài đặt giữ nguyên cỡ chữ đã duyệt, chỉ đặt tên qua token. Checker có thêm quy tắc D1–D4 và C1–C6; đã tự kiểm bằng cách cố ý đưa lại 5 lỗi, cả 5 đều bị bắt. |
| 4.8 Trạng thái trống | Dùng `ContentUnavailableView`. Hộp thoại dùng chung cỡ 560 (biểu mẫu) và 720×560 (xem nhanh). Màn hình bắt đầu đọc danh sách tệp gần đây đã theo dõi, không đọc đĩa mỗi lần vẽ. |

Kiểm chứng:

- 455 ca tự động đạt, gồm 3 ca mới: tìm thư mục, thư mục đứng trước khi sắp xếp, hủy khi đang mở.
- Cấu trúc giao diện 55/55; bản địa hóa đạt, có thêm 6 chuỗi mới vi/en.
- Chạy thử bản cài ở cả ba kiểu xem, không có báo cáo lỗi.

Chưa làm hoặc cần lưu ý:

- **Chưa có tùy chọn ẩn hàng tab khi chỉ có một tab.** Việc này cần thêm một lựa chọn vào Cài đặt (hiện có 44) và bộ kiểm tra Cài đặt.
- **Lớp phủ khi mở chưa hiện số mục đã đọc**, vì engine chưa báo tiến độ trong lúc liệt kê.
- **Thông tin chỉ đọc chỉ còn trong chú thích huy hiệu định dạng.** Nếu muốn luôn thấy, có thể đưa lại vào vùng Thông tin.

## 9. Kết quả triển khai đợt 5 — dọn mã và số liệu (build 28, 12/11/2026)

Bằng chứng nằm trong `docs/verification/CLEANUP-WAVE5-20261112/`.

- **Mã chết đã xóa:**
  - `CompactTabLayout` và `CompactTabSlot`;
  - `ExternalTool.runShell`, `ArchiveFormat.isReadOnly`, `TempJanitor.prefixes`;
  - `ArchiveModel.scanContent`, `extractEntries`, `createZip`, `Array.chunked`, `deletingLastPathComponentOrRoot`;
  - `maxInlineTextPreviewSize`, `revealIfNeeded`, `FolderNode.outlineChildren`;
  - token `emptyStateIcon` không còn dùng, và lệnh ghi khóa `doubleClickOpensFile`.
- **Hàng tab:** phép tính bề rộng chuyển vào `TabStripMetrics`, do `TabStrip` dùng thật. Bộ `test-compact-tabs` giờ kiểm tra phép tính này thay cho bố cục không còn dùng, nên số ca đổi từ 54 xuống 47. `DirectoryPreview` được giữ lại vì Xem nhanh từ menu vẫn dùng cho thư mục.
- **Số liệu:** số tệp và thư mục trong Thông tin, trong chú thích huy hiệu và trong trạng thái "không tìm thấy" được đếm theo cả ba bộ lọc: tệp ẩn, metadata macOS và tệp tạm Office.
- **Mặc định:** cỡ chữ xem trước văn bản là 13 pt, khớp với Cài đặt.
- **Thuật toán:**
  - cache mở tệp giữ tổng dung lượng cộng dồn, không cộng lại toàn bộ mỗi lần thêm;
  - lượt lập kế hoạch giải nén nhớ các thư mục cha đã kiểm tra; lượt ghi thật vẫn kiểm tra lại mọi cấp ngay trước khi ghi.

Kiểm chứng:

- 449 ca tự động đạt, gồm ca mới về cách đếm theo bộ lọc và các ca `TabStripMetrics`.
- Cấu trúc giao diện 55/55; bản địa hóa đạt sau khi build sạch.
- Lần kiểm tra bản địa hóa đầu tiên lỗi chỉ vì iCloud nhân bản một tệp trung gian cũ (`ContentView 2.stringsdata`) trong `build/DerivedData`. Thư mục này đã được chuyển vào Thùng rác và build lại từ đầu.

Còn lại:

- `ArchiveModel.refresh()` (đọc lại nguồn) đã có kiểm thử nhưng chưa có lệnh nào trên giao diện gọi tới.
- Cảnh báo trình biên dịch về `weak self` trong `openEntry` vẫn còn.

## 10. Kết quả triển khai đợt 6 — giải nén song song, tìm kiếm, sắp xếp (build 34, 22/12/2026)

Đo trên Apple M1 Pro 10 nhân, macOS 27.2, biên dịch `-O`, cùng một bộ tệp sinh tự động, trước và sau thay đổi. Mỗi số là một lượt chạy, chỉ để so sánh tương đối.

| Thao tác | Build 33 | Build 34 |
|---|---:|---:|
| Kiểm tra toàn vẹn ZIP 433 MB (24 tệp) | 1.721–1.756 ms | 233 ms |
| Kiểm tra toàn vẹn ZIP 10.000 tệp nhỏ | 200–214 ms | 67 ms |
| Giải nén ZIP 433 MB (788 MB sau giải nén) | 1.901–1.943 ms | 288–583 ms |
| Giải nén ZIP 10.000 tệp nhỏ | 8.314–8.997 ms | 4.428 ms |
| Lọc tên trong 100.000 mục | 95 ms | 14 ms |
| Lập chỉ mục 100.000 mục | 1.203–1.244 ms | 504–511 ms |
| Đọc danh mục 100.000 mục | 494–527 ms | 383–409 ms |
| Mở rộng và sắp xếp lựa chọn 100.000 mục | 2.458–2.467 ms | 791–806 ms |

Tìm trong nội dung không nhanh hơn rõ rệt: 1.438 → 1.270 ms khi có nhiều kết quả, 250 → 284 ms khi không có kết quả (dao động giữa các lượt đo).

**Thuật toán**

- Mỗi mục ZIP nén độc lập nên được giải nén trên tối đa 8 luồng, mỗi luồng một con trỏ đọc. Kết quả vẫn giao tuần tự đúng thứ tự, nên báo cáo, mục lỗi, Hủy và quy tắc trùng tên giữ như cũ. Tên chỉ khác hoa/thường thì chạy tuần tự. CRC32 và dung lượng vẫn được kiểm tra cho từng tệp.
- Chuyển tệp vào đích bằng đổi tên nguyên tử có cờ từ chối ghi đè; kiểm tra liên kết tượng trưng bằng `lstat`.
- Sắp xếp kiểu Finder chuyển khóa sang UTF-16 một lần; kết quả trùng `localizedStandardCompare`.
- Gộp dấu tiếng Việt bằng bảng thẳng; ký tự ngoài bảng và chuỗi NFD vẫn đi đường chuẩn hóa đầy đủ.

**Giao diện**

- Cây thư mục bên trái xếp “Hồ sơ 2” trước “Hồ sơ 10”, giống danh sách.
- Thanh trạng thái tính cả nội dung trong thư mục đang chọn (trước đây hiện 0 byte).
- Kiểm tra toàn vẹn ZIP báo số mục thật; định dạng chưa biết tổng số dùng thanh chạy liên tục.
- Hộp kết quả giải nén có nút “Hiện trong Finder” khi chưa bật tự mở thư mục kết quả.
- Màn hình bắt đầu không đọc lại đĩa theo từng phím gõ hoặc khi đổi cỡ cửa sổ.

**Giới hạn còn lại**

- Với hàng chục nghìn tệp nhỏ, phần lớn thời gian còn lại là lệnh đổi tên của hệ thống tệp.
- RAR, 7Z, TAR và ZIP có mật khẩu vẫn giải nén tuần tự.
