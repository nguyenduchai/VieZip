# Báo cáo triển khai “Chỉ dùng menu” — ZipBrowser 1.1 build 7

Ngày 18/10/2026. Đã triển khai vào dự án hiện có và cài bản Release tại `/Applications/ZipBrowser.app`. Phạm vi là sắp xếp lại cách truy cập chức năng; không thêm engine, thư viện, cơ sở dữ liệu hoặc chức năng nghiệp vụ mới.

## Giao diện đã triển khai

- Bỏ các nút Mở, Tạo ZIP, Kiểm tra, Giải nén, bộ chọn kiểu xem, Thao tác, Cây thư mục và Xem trước khỏi toolbar. Khi archive đã mở, toolbar chỉ còn tìm kiếm.
- Chuyển lệnh sang các nhóm menu macOS. Giữ tên nhóm chuẩn theo hệ thống: **File (Tệp)**, **View (Hiển thị)**; các lệnh ZipBrowser và menu **Công cụ** dùng tiếng Việt. Không đổi tên các nhóm chuẩn bằng mã sau khi SwiftUI dựng menu.
- Ẩn thanh tab khi chỉ có một tab; thanh tab và nút `+` xuất hiện khi mở từ hai tệp. `⌘T` vẫn hoạt động khi thanh tab đang ẩn.
- Màn hình chào giữ nút Mở/Tạo ZIP để bắt đầu, không có tìm kiếm hoặc breadcrumb khi chưa mở archive.
- Một archive dùng tên tệp làm tiêu đề; nhiều tab dùng tiêu đề ZipBrowser. Giữ các thao tác theo ngữ cảnh tại danh sách/vùng xem trước.

| Menu | Lệnh chính |
|---|---|
| File / Tệp | Mở tệp nén `⌘O`; mở tệp trong tab mới `⌘T`; Mở gần đây; Tạo ZIP mới `⇧⌘N`; Giải nén toàn bộ `⇧⌘E`; Giải nén lựa chọn `⌘E`; Đóng tab `⌘W`; Đóng cửa sổ `⇧⌘W` |
| View / Hiển thị | Danh sách, Cột, Lưới; Cây thư mục; Xem trước `⌥⌘P`; Quay lại/Tiến tới `⌘[`/`⌘]`; Về gốc `⌥⌘↑` |
| Công cụ | Kiểm tra toàn vẹn; SHA-256/Đối chiếu; Xuất danh mục; Xuất kết quả giải nén; Thông tin tệp nén `⌥⌘I` |

Các nhóm Edit, Window, Help, Cài đặt và lệnh hệ thống vẫn dùng cơ chế macOS. Cửa sổ Cài đặt không nhận các lệnh xử lý archive. Xuất kết quả chỉ bật khi tab hiện tại có báo cáo giải nén; menu mở trực tiếp báo cáo gần nhất.

## Kiểm thử tự động

Tất cả sáu bộ đã chạy lại sau khi sửa luồng hộp thoại. Thay đổi cuối cùng sau đó chỉ loại bỏ mã đổi tên menu chuẩn trong AppDelegate; đã build và kiểm tra lại native trên bản cuối. Mã core trong sáu bộ không thay đổi sau lần chạy cuối.

| Bộ | PASS | FAIL | Bằng chứng trong `docs/verification/MENU-20261018/` |
|---|---:|---:|---|
| Menu, trạng thái bật/tắt, định tuyến theo tab và yêu cầu trùng | 27 | 0 | `menu-results.json`, `menu-tests.log` |
| Hồi quy điều hướng/tìm kiếm | 12 | 0 | `regression.log` |
| Mở trực tiếp, tab độc lập, chống trùng và khôi phục phiên | 15 | 0 | `direct-open-results.json`, `direct-open.log` |
| Nghiệp vụ: giải nén, mật khẩu, hash, CSV/TXT, tạo ZIP, lỗi và bảo vệ nguồn | 115 | 0 | `casework/casework-results.json`, `casework.log` |
| Unicode trên fixture có kiểm soát | 24 | 0 | `unicode/unicode-results.json`, `unicode.log` |
| Chỉ mục, cache, thay đổi nguồn, hủy mở và footer ZIP | 16 | 0 | `performance/open-results.json`, `performance.log` |
| **Tổng tự động** | **209** | **0** | `summary.json` |

Hai ca Unicode dùng archive thực của lần kiểm tra trước là **SKIP**: cả hai nguồn không còn ở đường dẫn metadata đã lưu. Không dùng kết quả cũ để tính PASS lần này. Lần gọi kiểm tra với metadata cũ được giữ tại `unicode-unavailable-archive-attempt.log`; sau đó bộ 24 fixture độc lập đã chạy PASS. Không đưa tên hồ sơ thật, đường dẫn nguồn riêng tư hoặc nội dung tài liệu vào bằng chứng mới.

## Kiểm thử native trên ứng dụng đã cài

**26 ca chức năng PASS**, ghi từng ca tại `gui-results.json`. Đã quan sát thực tế qua giao diện macOS bằng `cua_repl`, với dữ liệu tổng hợp:

- Mở archive qua `⌘O`; `⌘T` mở tệp thứ hai vào tab riêng; chuyển lại tab đọc đúng dữ liệu; thanh tab tự ẩn khi còn một tệp.
- Tên tiếng Việt NFD hiển thị đúng; tìm `de nghi` khớp `Đề nghị.txt`; xem trước đúng nội dung tiếng Việt.
- `⌘E` chọn phạm vi lựa chọn. Giải nén thành công một tệp cùng thư mục cha; kiểm tra độc lập byte đầu ra.
- Xuất báo cáo giải nén ra CSV UTF-8, bật hash nguồn và đầu ra. Đọc lại CSV bằng Python, kiểm tra đường dẫn Unicode, phiên bản `1.1 (7)`, SHA-256 nguồn, SHA-256 đầu ra và nội dung tệp.
- Chuyển Danh sách/Cột/Lưới từ menu. Cây thư mục vô hiệu khi Cột không tìm kiếm. `⌥⌘P` ẩn/bật vùng xem trước.
- Kiểm tra toàn vẹn báo PASS ba tệp bằng CRC32/dung lượng. Hộp SHA-256 đối chiếu KHỚP với hash nguồn đã kiểm tra độc lập.
- `⇧⌘E` mở đúng phạm vi toàn bộ và hủy trở về. `⇧⌘N` chọn nguồn, tạo ZIP thực tế và mở kết quả vào tab riêng; kiểm tra CRC, tên Unicode và payload bằng thư viện ZIP độc lập.
- Các lệnh Công cụ vô hiệu trong hộp thoại và khi Cài đặt đang có focus. `⌘W` đóng riêng Cài đặt, giữ các tab archive. Tab chưa giải nén không thể xuất kết quả; Xuất danh mục mặc định toàn bộ.
- Đóng các tab trở về màn hình chào. Đóng cửa sổ bằng nút native rồi `⌘O` mở lại cửa sổ/hộp chọn thành công.

Ba nguồn mẫu giữ nguyên byte sau toàn bộ lượt native. Bằng chứng độc lập: `gui-source-preservation.json`, `gui-export-verification.json`. Phiên test đã thoát an toàn; các giá trị phiên/hộp chọn do test thay đổi được khôi phục từ bản sao riêng tư. Danh sách gần đây được loại mục test và giữ các tệp thật còn tồn tại. Không đóng ứng dụng khác.

## Lỗi đã sửa và phòng hồi quy

1. **Phím tắt mở hộp chọn không hiện đúng:** lệnh từ menu được nhận nhưng `NSOpenPanel.runModal()` chạy ngay trong lượt cập nhật SwiftUI. Chuyển tiêu thụ yêu cầu sang lượt main queue tiếp theo, kiểm tra lại tab đích trước khi thực thi. `⌘O`, `⌘T` và luồng tạo ZIP đã kiểm chứng lại thành công trên bản cuối.
2. **Tên nhóm menu nhảy Việt/Anh:** SwiftUI có thể dựng lại menu chuẩn, ghi đè tên đặt thủ công. Loại bỏ cơ chế đổi tên; dùng tên chuẩn theo macOS nhất quán. Lệnh ứng dụng vẫn tiếng Việt.
3. **Lệnh chờ/đối tượng sai tab:** yêu cầu có UUID/tab đích; đổi hoặc đóng tab hủy yêu cầu cũ. Chỉ một yêu cầu hộp thoại được chờ, trạng thái được kiểm tra lại lúc nhận. Có ca kiểm thử cho lặp phím tắt, tab khác lấy lệnh, đổi tab, bận và lựa chọn không còn tồn tại.
4. **Xuất kết quả nhầm phạm vi:** tách lệnh Xuất danh mục và Xuất kết quả; hộp xuất nhận phạm vi khởi tạo phù hợp. Đã kiểm tra bằng dữ liệu giải nén thật và CSV đọc lại.

## Build, cài đặt và bàn giao

- Release **PASS** cho ứng dụng và Finder Sync, cả bốn cấu hình target dùng build 7.
- Chữ ký cục bộ `codesign --verify --deep --strict` **PASS**. Bundle đã cài khớp byte, quyền tệp và symlink với Release.
- Bản build 6 trước đó giữ tại `/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build7-20261018-123713.app`; chi tiết `installation.json`.
- Gói ứng dụng: `build/ZipBrowser-1.1-build7-macOS.zip`. Gói mã nguồn đầy đủ hiện tại: `build/ZipBrowser-1.1-build7-source.zip`.
- Quy trình đóng gói kiểm tra CRC của hai ZIP, toàn bộ byte nguồn, byte/quyền/symlink bundle sau bung và chữ ký bundle đã bung. Kết quả `handoff-results.json`; SHA-256 tại `build/ZipBrowser-1.1-build7-SHA256SUMS.txt`.
- Giữ lịch sử Git và các thay đổi sẵn có; không commit hoặc push. Bản nguồn đánh giá gốc `source-review` và các gói/bằng chứng cũ được giữ riêng. Gói nguồn loại `.git`, build, bản đánh giá gốc, xcuserdata và cây giải nén sinh khi test.

## Phạm vi chưa kết luận

Không tuyên bố đã chạy mọi tổ hợp định dạng, mật khẩu và lỗi bằng GUI: engine có 115 ca tự động riêng; native dùng fixture nhỏ để kiểm tra các đường menu. Hai archive thực nêu trên chưa được kiểm tra lại. Finder Service/Finder Sync không đổi ở lần này; trạng thái macOS nạp/bật extension không được kiểm thử lại bằng giao diện.

Công cụ AX có thể làm cửa sổ hiện lại khi truy vấn, nên không dùng nó để kết luận cửa sổ trống đã biến mất sau `⌘W`. Đã kiểm chứng đường đóng bằng nút native rồi mở lại bằng `⌘O`. Không có số đo thời gian khởi động/mở cửa sổ mới; bộ 16 ca bảo vệ các tối ưu mở tệp trước đây.

Bản cài/gói ứng dụng dùng cục bộ trên Apple Silicon arm64, ký ad-hoc. Chưa có Developer ID/notarization để phát hành công khai. Các giới hạn engine, định dạng và mật khẩu giữ theo hướng dẫn hiện tại.
