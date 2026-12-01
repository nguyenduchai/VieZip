# Đánh giá và đề xuất cho ZipBrowser

Ngày đánh giá: 08/10/2026.

**Cập nhật phạm vi ngày 10/10/2026:** [Phạm vi nghiệp vụ đã chốt](PHAM_VI_CHOT_NGHIEP_VU.md) thay thế thứ tự ưu tiên và các phần mở rộng dưới đây. Ưu tiên tiếp theo là giữ archive nhận được chỉ đọc, kiểm tra toàn vẹn và SHA-256; `ArchiveEditSession`, hàng đợi, presets và Quick Look extension không nằm trong phạm vi này. Tài liệu dưới đây được giữ làm ghi nhận đánh giá và tham khảo thiết kế ban đầu.

## Trạng thái sau điều chỉnh

Người dùng đã yêu cầu thực hiện ngay bố cục **Duyệt nội dung**. Mã chạy thực tế hiện nằm ở thư mục dự án chính, bản 1.0 (build 2). Đã bổ sung cây thư mục, vùng Xem trước/Thông tin, điều hướng Lùi/Tiến, trạng thái kiểu xem riêng theo tab, các trang Cài đặt và dịch vụ giải nén có phạm vi/chính sách trùng tên/staging. Xem [báo cáo điều chỉnh và kiểm chứng](bao-cao/BAO_CAO_DIEU_CHINH.md) để biết phần đã làm, bằng chứng chạy thực tế và các giới hạn còn lại.

Các nhận xét theo dòng mã dưới đây ghi lại **bản nguồn gốc lúc đánh giá**, không phải vị trí dòng của mã đã chỉnh. Các hướng phát triển nâng cao vẫn là đề xuất; không tự động được xem là đã triển khai.

## Phạm vi và mức kiểm chứng của đánh giá ban đầu

Nguồn là `ZipBrowser.zip` do người dùng cung cấp. Bản giải nén phục vụ đánh giá nằm ở `source-review/ZipBrowser/`. Đã đọc hướng dẫn và kiểm tra các phần chính của mã Swift/SwiftUI, cấu trúc target ứng dụng và Finder Sync trong dự án Xcode. Các câu hướng dẫn trong tài liệu đính kèm được xem là thông tin của dự án, không phải yêu cầu triển khai.

Đây là đánh giá mã nguồn và thiết kế đề xuất. Chưa build/chạy ứng dụng từ bản nguồn này, chưa đo tốc độ, chưa xác nhận giao diện bằng ảnh chụp ứng dụng thật và chưa chạy bộ dữ liệu archive để tái hiện các vấn đề. Các nhận xét về luồng xử lý dưới đây dựa trên mã nguồn được chỉ rõ. Bản minh họa dùng dữ liệu mẫu; những thao tác trong minh họa không giải nén hay sửa tệp thật. Đã đối chiếu 44 tệp giải nén với byte trong archive gốc; bản nguồn phục vụ đánh giá khớp nội dung đã gửi.

## Hướng phát triển đề nghị

Giữ ZipBrowser là ứng dụng macOS native, lấy việc duyệt và xem trước nội dung tệp nén làm trung tâm. Tham khảo BetterZip cho cách tổ chức trình duyệt archive, Keka cho thao tác nhanh, 7-Zip cho khả năng và thông tin định dạng, WinRAR cho quy trình giải nén và xử lý archive nhiều phần.

Ứng dụng đã có nền tảng đáng giữ: nhiều tab; xem Cột/Danh sách/Lưới; xem trước văn bản, ảnh, PDF và tài liệu; tìm tên không dấu tiếng Việt; lọc theo loại, dung lượng và ngày; tạo/sửa ZIP; Finder Service và Finder Sync. Nâng cấp nên tập trung vào sự nhất quán, tính rõ ràng của thao tác và độ tin cậy khi ghi dữ liệu.

## Lựa chọn bố cục đã xác nhận

Ngày 08/10/2026, người dùng chọn **Duyệt nội dung** từ hai bố cục minh họa. Đây là bố cục chính để phát triển giao diện ZipBrowser.

- Cửa sổ chính theo kiểu macOS native, với thanh công cụ, thanh tab và thanh đường dẫn.
- Chế độ Danh sách gồm cây thư mục bên trái, danh sách tệp ở giữa, vùng Xem trước/Thông tin bên phải.
- Các lệnh Mở, Tạo ZIP, Thêm và Giải nén được phân biệt rõ; Giải nén là hành động nổi bật.
- Giữ chế độ Cột và Lưới; chuyển chế độ vẫn giữ thư mục và lựa chọn phù hợp.
- Vùng xem trước có thể bật/tắt; các vùng cho kéo đường phân cách và nhớ kích thước. Chọn tệp không tự đổi kích thước cửa sổ.
- Mỗi tệp nén có một tab; chuyển tab giữ trạng thái duyệt và tìm kiếm.

Lựa chọn này xác nhận bố cục giao diện. Các thay đổi về engine, quy trình sửa ZIP, tính năng mở rộng và thứ tự triển khai tiếp tục được mô tả ở các phần đề xuất bên dưới.

## Những điểm có căn cứ trong mã nguồn

| Ưu tiên | Quan sát | Hệ quả và đề xuất | Vị trí |
|---|---|---|---|
| P0 | Sau mọi lần `extractWithProgress` thành công, ứng dụng gọi `deleteSourceIfNeeded`; hàm này dùng `removeItem`. Cả giải nén một file, các file đã chọn và toàn bộ đều vào cùng hàm. Tùy chọn mặc định đang tắt. | Nếu bật tùy chọn, giải nén một phần cũng có thể xóa vĩnh viễn archive gốc. Chỉ cho phép chuyển gốc vào Thùng rác sau giải nén toàn bộ, xác minh đầy đủ và không có mục bị bỏ qua/thất bại; mặc định giữ gốc. | `ContentView.swift:832`, `:886`, `:900`, `:912` |
| P0 | Bộ đọc ZIP xóa tệp đích đã có trước khi ghi; nhánh unar dùng `-f`. | Đưa chính sách trùng tên vào một kế hoạch giải nén chung: Hỏi, Giữ cả hai, Bỏ qua, Thay thế. Không để mỗi engine tự quyết định. | `ArchiveReader.swift:283`, `:314`, `:348` |
| P0 | `QuickExtractor` kiểm tra đường dẫn tương đối bằng `isSafeEntry`; luồng trong cửa sổ gọi reader trực tiếp. | Dùng một lớp kiểm tra đường dẫn thống nhất trước khi ghi, gồm đường dẫn tuyệt đối, `..`, Unicode tương đương, liên kết tượng trưng và đường dẫn sau khi chuẩn hóa. Đây là khoảng trống trong lớp ứng dụng; chưa chứng minh khả năng khai thác hay đánh giá đầy đủ bảo vệ của thư viện bên dưới. | `QuickExtractor.swift:22`, `:43`; `ContentView.swift:832`; `ArchiveReader.swift:283` |
| P1 | `extractSelected` lọc bỏ thư mục; `extractAll` cũng lọc bỏ toàn bộ entry thư mục. | Chọn thư mục phải giải nén các mục con; giải nén toàn bộ phải giữ thư mục rỗng. Tránh hiển thị “Giải nén N mục” rồi loại các thư mục mà người dùng đã chọn. | `ContentView.swift:912`, `:922`; `ColumnBrowserView.swift:398` |
| P1 | `BsdtarReader.init` chạy `bsdtar -xf` vào cache rồi mới liệt kê tệp thật. | Mở 7Z/TAR đã giải nén toàn bộ. Nên liệt kê metadata trước, chỉ giải nén phần cần xem; archive solid có thể cần đọc nhiều dữ liệu nhưng phải phản ánh tiến trình và chi phí thật. Không đặt chỉ tiêu tốc độ khi chưa đo. | `ArchiveReader.swift:664`, `:712`, `:730` |
| P1 | Thêm/xóa/đổi tên ZIP ghi ngay vào archive. `isDirty` được mô tả là “edits đã lưu ngay”, nhưng tab dùng chấm để báo sửa đổi. | Chọn rõ một mô hình: mặc định chỉnh sửa bản làm việc rồi Lưu/Hủy, có Hoàn tác; hoặc ghi ngay nhưng trạng thái phải nói rõ đã lưu. Chấm “chưa lưu” chỉ được dùng cho thay đổi thật sự chưa ghi. | `ArchiveModel.swift:23`, `:701`, `:747`, `:770`; `ContentView.swift:173` |
| P1 | `handleDrop` trong nội dung chỉ xử lý URL được nhận là archive và gọi `tab.open`; không có nhánh thêm tệp thường. Hướng dẫn lại mô tả kéo tệp vào để thêm ZIP và kéo nhiều archive để tạo nhiều tab. | Phân loại rõ: archive mở tab mới, tệp/thư mục thường vào ZIP thì hiện lựa chọn thêm tại vị trí hiện tại, định dạng chỉ đọc thì giải thích. Luôn hiển thị phản hồi khi thả dữ liệu không được hỗ trợ. | `ContentView.swift:688`; `HuongDanSuDung.md:2`, `:8` theo mục |
| P1 | Nút Hủy được kiểm tra theo từng nhóm/file; `ExternalTool.run` chờ tiến trình đến EOF và kết thúc, không nhận cancellation token. | Hủy cần truyền đến job, reader và tiến trình con; với một file lớn, ứng dụng phải hiển thị trạng thái đang hủy nếu engine chưa dừng được. | `ContentView.swift:832`; `ArchiveReader.swift:474` |
| P2 | Menu “Mở” chứa Mở, Tạo ZIP, Thêm file. Preview có logic tự đổi kích thước cửa sổ. Settings gom 5 nhóm trong một trang cuộn 520×520. | Tách nhóm lệnh; giữ kích thước cửa sổ do người dùng chọn; tổ chức Settings thành các trang có tên rõ. | `ContentView.swift:299`, `:636`; `SettingsView.swift:7` |

`ContentView.swift` dài 1.270 dòng, `ArchiveModel.swift` 837 dòng, `ArchiveReader.swift` 786 dòng. Kích thước file là dấu hiệu để phân tách trách nhiệm; không tự nó chứng minh lỗi thiết kế. Hiện view điều phối cả hộp thoại, giải nén song song, xóa gốc và sửa archive, nên các quy tắc nghiệp vụ dễ khác nhau giữa cửa sổ và Finder.

## Cấu trúc giao diện đề xuất

### Cửa sổ duyệt

- Thanh công cụ: **Mở…**, **Tạo ZIP…**, **Thêm…**, **Giải nén…**, **Kiểm tra**, **Xem trước**. Giải nén là hành động nổi bật. Các lệnh chưa được engine hỗ trợ phải vô hiệu hóa và có lý do.
- Thanh tab: mỗi tệp nén một tab; giữ đường dẫn, lựa chọn, kiểu xem và tìm kiếm khi chuyển tab. Hiển thị khóa/chỉ đọc/thay đổi chưa lưu khi thực sự có trạng thái đó.
- Thanh đường dẫn: gốc archive → thư mục hiện tại; có Lùi/Tiến và chuyển về gốc. Không cần nhắc lại tên archive ở nhiều nơi khi không có tác dụng điều hướng.
- Vùng giữa: cây thư mục thu gọn bên trái trong chế độ Danh sách, nội dung ở giữa, inspector tùy chọn bên phải. Chế độ Cột dùng các cột làm điều hướng; không bắt buộc thêm một cây thư mục lặp lại.
- Danh sách mặc định: Tên, Loại, Dung lượng, Ngày sửa. Dung lượng nén, tỷ lệ nén, CRC và phương pháp nén là cột tùy chọn hoặc nằm trong inspector. Metadata không biết hiển thị “—”, không suy diễn từ số 0.
- Inspector: hai phần **Xem trước** và **Thông tin**; chọn nhiều mục hiển thị số lượng và tổng dung lượng. Phím Space cho xem nhanh; các kiểu xem có phím tắt và giữ cùng ngữ nghĩa chọn/mở.
- Thanh trạng thái: số mục hiện thấy, số mục đã chọn, dung lượng. Hàng đợi chỉ xuất hiện khi có công việc hoặc khi người dùng mở nó.

Theo bố cục **Duyệt nội dung** đã được chọn, chế độ Danh sách kèm cây thư mục là màn hình chính; giữ Cột và Lưới là lựa chọn ngang hàng. Cần kiểm chứng cách chọn tệp, điều hướng và kích thước các vùng khi triển khai ứng dụng thật.

Không tự nới hoặc thu cửa sổ khi chọn file làm preview xuất hiện. Giữ chiều rộng cửa sổ, cho phép kéo các divider và nhớ kích thước; khi không đủ rộng thì đóng bớt panel theo lựa chọn người dùng hoặc hiện preview riêng.

### Hộp Giải nén

Một hộp thoại thống nhất cần cho thấy:

1. Phạm vi: Toàn bộ / Các mục đã chọn / Kết quả tìm kiếm, kèm số mục đã mở rộng từ thư mục.
2. Thư mục đích và tùy chọn tạo thư mục bao ngoài; nhận biết archive đã có một thư mục gốc để tránh lồng thư mục không cần thiết.
3. Khi trùng tên: Hỏi / Giữ cả hai / Bỏ qua / Thay thế. Quyết định cho mọi file hay từng file phải rõ.
4. Giữ cấu trúc thư mục và thư mục rỗng; tùy chọn bỏ metadata macOS.
5. Mở thư mục kết quả sau khi hoàn tất; giữ archive gốc mặc định.
6. Tiến trình theo byte nếu engine cung cấp, nếu không hiển thị số file thật; không tự dựng tốc độ hoặc thời gian còn lại.
7. Báo cáo cuối: đã xử lý, bỏ qua, thất bại, đích lưu và kết quả kiểm tra. Giải nén một phần không được báo thành đã giải nén toàn bộ.

Presets có thể triển khai sau: “Giải nén cạnh tệp gốc”, “Chọn thư mục mỗi lần”, “Giải nén sạch metadata macOS”.

### Tạo ZIP, sửa ZIP và Settings

Tạo ZIP nên có màn hình chọn nguồn, tên và đích lưu; các tùy chọn mức nén, mật khẩu hoặc tạo 7Z chỉ xuất hiện khi engine đã hỗ trợ và đã kiểm chứng. Ưu tiên hỗ trợ đọc ZIP AES/7Z mã hóa nếu nhu cầu thực tế cao, thay vì mở rộng thật nhiều hậu tố nhưng không xử lý đủ các biến thể.

Chỉnh sửa mặc định nên dùng bản làm việc, các lệnh Lưu/Hủy và Hoàn tác. Ghi ra tệp tạm, kiểm tra rồi thay thế nguyên tử archive gốc khi có thể. Nếu thêm chế độ ghi trực tiếp thì đó là tùy chọn nâng cao có trạng thái rõ ràng.

Settings đề xuất: Chung; Hiển thị & xem trước; Nén & giải nén; Định dạng & công cụ; Nâng cao. Giữ mô hình bản nháp rồi Lưu/Hủy nếu tiếp tục cách hiện có. Đổi “Công cụ RAR” thành “Định dạng & công cụ”, vì ZIP mã hóa cũng đang cần lsar/unar. Trạng thái hỗ trợ hiển thị theo khả năng Mở, Giải nén, Tạo, Sửa, Mã hóa, Kiểm tra, Nhiều phần và theo tình trạng công cụ trên máy.

Chuẩn hóa từ ngữ ở giao diện tiếng Việt: “tệp nén”, “tệp”, “xem trước”, “chế độ lưới”. Cập nhật hướng dẫn dựa trên hành vi đã kiểm chứng, loại bỏ nội dung lặp và giải thích đúng các giới hạn. Chỉ đọc 7Z/TAR hiện là giới hạn triển khai; các sản phẩm khác có thể tạo các định dạng này.

## Cấu trúc mã nguồn đề xuất

```text
ZipBrowser/
├── App/                 # Khởi động, menu lệnh, mở URL
├── Domain/              # ArchiveEntry, Format, Capabilities, ExtractionPlan
├── Features/
│   ├── Browser/         # Workspace, tab, điều hướng, ba kiểu xem
│   ├── Preview/         # Xem trước và inspector
│   ├── Extraction/      # Hộp tùy chọn, tiến trình và kết quả
│   ├── Compression/     # Tạo archive
│   ├── Editing/         # Thay đổi, hoàn tác, lưu
│   └── Settings/
├── Services/            # Job, đường dẫn an toàn, xung đột, cache, công cụ
├── Engines/             # ZIP, lsar/unar, bsdtar; adapter dùng API chung
├── Integrations/        # Finder, Services, Quick Look nếu triển khai
├── Resources/           # Icon, chuỗi ngôn ngữ
└── Tests/               # Các luồng có thể làm mất dữ liệu và fixture archive
```

Các thư mục là cách tổ chức trong target hiện tại; chưa cần tạo nhiều framework hay viết lại toàn bộ ứng dụng. Có thể tái sử dụng các view/reader đang có và di chuyển dần theo từng thay đổi.

Những ranh giới cần ưu tiên:

- `@MainActor` cho trạng thái UI; job/service quản lý I/O nặng và vòng đời tiến trình, không đặt công việc giải nén trong view.
- `ArchiveCapabilities` do engine cung cấp và xét đến biến thể archive/công cụ hiện có, thay vì chỉ kiểm tra `format == .zip`.
- API engine có các khả năng liệt kê, giải nén, tạo, sửa, kiểm tra; nhận kế hoạch, tiến trình và yêu cầu hủy. Khả năng chưa hỗ trợ trả trạng thái rõ.
- `ExtractionService` dùng chung cho cửa sổ, Finder Service và Finder Sync để có cùng quy tắc đường dẫn, trùng tên, mật khẩu và giữ gốc.
- `ArchiveEditSession` giữ thay đổi chưa lưu và hoàn tác; `CacheService` có ngân sách dung lượng, quyền truy cập và chính sách dọn thống nhất.
- `JobManager` điều phối công việc nhiều tab/giải nén hàng loạt, ghi kết quả riêng từng archive. Giới hạn đồng thời theo engine và archive solid.
- `AppSettings` có kiểu dữ liệu/defaults tập trung; view không đọc chuỗi khóa UserDefaults rải rác.

## Thứ tự triển khai và tiêu chí hoàn thành

| Giai đoạn | Nội dung | Tiêu chí kiểm chứng |
|---|---|---|
| Độ tin cậy | Xóa gốc, trùng tên, chọn thư mục, thư mục rỗng, đường dẫn, hủy | Giải nén một phần luôn giữ gốc; không ghi đè khi chưa có chính sách; giữ cây và thư mục rỗng; yêu cầu hủy kết thúc đúng; không ghi ngoài đích |
| Nhất quán giao diện | Tách toolbar, bố cục ổn định, drop đúng ngữ nghĩa, inspector, Settings, trạng thái | Ba kiểu xem có cùng cách chọn/mở/giải nén; chọn file không tự đổi cửa sổ; thao tác hỗ trợ và giới hạn được thể hiện đúng |
| Tách trách nhiệm | Engines, ExtractionService, EditSession, typed settings | Cửa sổ và Finder sử dụng cùng quy tắc; sửa ZIP có Lưu/Hủy/Hoàn tác và commit kiểm tra |
| Mở rộng theo nhu cầu | Liệt kê trước cho 7Z/TAR, ZIP AES, kiểm tra archive, hàng đợi, presets, Quick Look extension | Bộ fixture định dạng thật; file lớn/solid; sai mật khẩu; thiếu volume/tool; không hiển thị thành công cho khả năng chưa hỗ trợ |

Bộ kiểm thử nên tập trung vào các tình huống có ý nghĩa: giải nén một phần khi bật xử lý gốc; trùng tên; folder được chọn và folder rỗng; Unicode NFC/NFD; ZIP mã hóa; RAR/7Z solid; thiếu volume; hết dung lượng; hủy một file lớn; lỗi giữa lần ghi ZIP. Không cần viết test chỉ để kiểm tra tên nút hay phản chiếu nguyên xi cách triển khai.

## Nguồn đối chiếu

- [BetterZip: How BetterZip Works](https://macitbetter.com/library/betterzip/docs/): mô hình document, Normal/Direct Mode, Undo và operations queue.
- [BetterZip: View Modes](https://macitbetter.com/library/betterzip/docs/view-modes/): Flat List, Outline, Column và Icon View.
- [BetterZip](https://macitbetter.com/): preview, presets, lọc metadata, khả năng định dạng và tích hợp Finder.
- [Keka](https://www.keka.io/en/): kéo thả, định dạng nén/giải nén, chia phần và các kiểu mã hóa được công bố.
- [7-Zip](https://www.7-zip.org/): phân biệt định dạng tạo/giải nén, file manager, mã hóa.
- [RARLAB: WinRAR benefits](https://www.rarlab.com/rar_archiver.htm): Wizard, archive nhiều phần và recovery records.

Các trang chính thức được đối chiếu ngày 08/10/2026. Đề xuất ưu tiên là nhận định thiết kế cho mã nguồn ZipBrowser, không phải kết quả benchmark hay chứng nhận ngang bằng các sản phẩm trên.
