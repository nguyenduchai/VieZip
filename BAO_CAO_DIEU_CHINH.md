# Báo cáo điều chỉnh ZipBrowser

Ngày 08/10/2026. Bố cục đã chọn: **Duyệt nội dung**. Phiên bản: **1.0 (build 2)**. Mã nguồn trên nhánh `codex/content-browser`; baseline nhập từ ZIP gốc: `ba83b6f`.

## Phần đã triển khai

- Danh sách là chế độ mặc định, có cây thư mục trái, bảng Tên/Loại/Dung lượng/Ngày sửa và vùng Xem trước/Thông tin phải.
- Mở, Tạo ZIP, Thêm, Giải nén thành các nút riêng có chữ; thao tác không phù hợp định dạng hoặc lúc bận bị vô hiệu hóa.
- Lùi/Tiến và thanh đường dẫn; giữ cột gốc ở chế độ Cột. Mỗi tab giữ kiểu xem, lựa chọn, đường dẫn và tìm kiếm trong phiên hiện tại.
- Inspector hiển thị metadata hoặc nội dung thật; chọn nhiều mục tổng hợp dung lượng và nội dung thư mục. Space mở bảng xem nhanh ở Danh sách/Cột/Lưới.
- Kéo phân cách và nhớ chiều rộng các vùng; không tự đổi frame cửa sổ khi chọn tệp/bật xem trước.
- Phạm vi tìm kiếm toàn bộ hoặc thư mục hiện tại; giữ bộ lọc và tìm tiếng Việt không dấu hiện có.
- Cài đặt có năm trang: Chung, Hiển thị, Giải nén, Định dạng & công cụ, Nâng cao; giữ bản nháp và Lưu/Thoát.
- Giải nén có hộp chọn phạm vi/đích/thư mục bao ngoài/chính sách trùng tên. Chọn thư mục bao gồm mục con và thư mục rỗng.
- Giải nén vào staging riêng trước khi ghi tệp đích; Hỏi/Giữ cả hai/Bỏ qua/Thay thế có quy tắc chung. Không dùng engine để tự ghi đè vào đích người dùng.
- Luồng cửa sổ kiểm tra đường dẫn và symlink đích trước khi ghi; kiểm tra lại trước khi chuyển từng tệp kết quả. Đây là kiểm tra các trường hợp đã nêu, không phải chứng nhận bảo mật toàn bộ engine.
- Giải nén một phần, lỗi, hủy hoặc có mục bị bỏ qua giữ nguồn. Tùy chọn chuyển nguồn vào Thùng rác chỉ áp dụng cho toàn bộ thành công và không bỏ qua. Không xóa vĩnh viễn nguồn sau giải nén.
- Không cho chuyển/đóng tab khi đang xử lý; tệp mở từ Finder trong lúc bận chờ công việc hiện tại kết thúc. Hủy hiển thị chờ engine xử lý xong mục đang chạy; báo các mục đã hoàn tất vẫn ở thư mục đích.
- Kéo nhiều tệp nén mở nhiều tab; tệp thường được thêm vào ZIP. Bỏ dấu chấm giả “chưa lưu” cho sửa đổi đã ghi ngay.

## Cấu trúc mã

`BrowserPanels.swift` chứa sidebar, inspector và lựa chọn giải nén. `ExtractionService.swift` chịu trách nhiệm kế hoạch, đường dẫn, trùng tên, staging, tiến trình và kết quả. `Workspace.swift` giữ trạng thái điều hướng/kiểu xem và kích thước vùng. View điều phối giao diện, không còn tự xóa nguồn hoặc quyết định ghi đè trực tiếp trong vòng lặp giải nén.

Engine, ZIPFoundation vendored và Finder Sync được giữ từ dự án gốc. Hai tệp mới đã được khai báo trong target ứng dụng Xcode. Không thêm thư viện hoặc tự cài công cụ ngoài.

## Kiểm chứng tự động

Chạy `./scripts/check.sh`: **12/12 PASS**.

| Kiểm tra | Kết quả |
|---|---|
| Chọn thư mục gồm mục con, thư mục rỗng; bytes archive nguồn giữ nguyên | PASS |
| Giải nén toàn bộ và điều kiện được chuyển gốc vào Thùng rác | PASS |
| Hỏi trùng tên trước khi ghi, không sửa tệp đích | PASS |
| Giữ cả hai với tên tiếng Việt | PASS |
| Bỏ qua, giữ tệp đích và không cho chuyển gốc vào Thùng rác | PASS |
| Thay thế sau khi giải nén thành công | PASS |
| Trùng thư mục/tệp: đổi tên thư mục mới và giữ cây con | PASS |
| Hủy trước khi ghi, không tạo đích | PASS |
| Từ chối đường dẫn `../` trước khi ghi | PASS |
| Từ chối symlink trong đường dẫn đích, không ghi ra ngoài | PASS |
| Lựa chọn Unicode NFC/NFD tương đương; bỏ hậu tố `.tar.gz` đúng | PASS |
| Lùi/Tiến, trạng thái tab riêng, phạm vi tìm kiếm | PASS |

Các fixture được tạo riêng trong thư mục tạm và dọn sau kiểm tra. Kiểm tra điều kiện xóa gốc không thực sự đưa tệp người dùng vào Thùng rác.

## Kiểm chứng giao diện macOS thật

- Mở ZIP fixture có tên tiếng Việt; vào Tài liệu bằng cây thư mục; xem nội dung Hướng dẫn.md và metadata dung lượng/nén/CRC32.
- Chuyển Danh sách → Cột → Lưới giữ đường dẫn và lựa chọn; Space mở xem nhanh ở cả ba chế độ.
- Tìm `huong dan` trả Hướng dẫn.md. Mở ZIP thứ hai rồi trở về: giữ truy vấn, thư mục, lựa chọn và chế độ Lưới của tab đầu.
- Hộp giải nén riêng tệp hiển thị đúng 1 tệp + thư mục cha, chọn đích bằng NSOpenPanel, vô hiệu hóa đưa nguồn vào Thùng rác cho phạm vi một phần.
- Giải nén qua giao diện thành công: 2 mục, bỏ qua 0; bytes tệp kết quả khớp dữ liệu trong ZIP; nguồn vẫn còn.
- Tắt vùng xem trước giữ kích thước ảnh cửa sổ **2924 × 1510** trước/sau; vùng bên phải ẩn đúng theo accessibility tree.
- Cài đặt hiển thị năm trang và trạng thái lsar/unar trên máy, có Lưu/Thoát.

Ảnh chụp cửa sổ thật được lưu ở `docs/images`. Bản đã cài tại `/Applications`:

![Duyệt nội dung trong ứng dụng đã cài](docs/images/content-browser.jpg)

Hộp giải nén và kết quả:

![Tùy chọn giải nén](docs/images/extraction-options.jpg)

![Giải nén hoàn tất](docs/images/extraction-completed.jpg)

![Cài đặt](docs/images/settings.jpg)

## Giới hạn còn giữ từ engine hiện tại

- 7Z/TAR vẫn giải nén toàn bộ vào cache khi mở; chưa đổi sang liệt kê metadata trước.
- ZIP AES chưa hỗ trợ. Chưa bổ sung tạo 7Z/mã hóa, kiểm tra toàn vẹn tổng quát hoặc quản lý archive nhiều phần mới.
- Sửa ZIP vẫn ghi ngay; chưa có bản làm việc, Lưu/Hủy hay Hoàn tác. Không còn ký hiệu khiến người dùng hiểu nhầm là chưa lưu.
- Hủy giữa một tệp lớn chờ engine trả về, không chấm dứt cưỡng bức tiến trình con. Bộ hồi quy kiểm tra hủy trước khi ghi; chưa đo thời gian hủy trên archive lớn.
- Không có số đo tốc độ, giới hạn bộ nhớ hoặc QA toàn bộ các loại file xem trước. Finder Sync build cùng ứng dụng nhưng menu chưa được kiểm tra lại sau nạp lại extension/đăng nhập.
- Đây là bản dùng tại máy phát triển, ký cục bộ. Chưa có Developer ID/notarization cho phân phối công khai.

## Bản build và cài đặt

- Release Xcode: **BUILD SUCCEEDED**, gồm ứng dụng và extension. Chỉ có thông báo bỏ qua AppIntents metadata vì dự án không dùng AppIntents.
- Bản cài: `/Applications/ZipBrowser.app`, phiên bản 1.0, build 2.
- Đã đóng phiên kiểm thử trước khi thay ứng dụng. Đã mở lại bản ở `/Applications` và xác nhận cây thư mục/chọn tệp/xem trước chạy đúng.
- Bản cũ giữ tại `/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build2-20261008-082358.app`.
- So sánh toàn bộ cây tệp và SHA-256: **khớp bản Release đã kiểm tra**.
- `codesign --verify --deep --strict`: **PASS** cho bản Release và bản đã cài.
- SHA-256 binary: `1c5808b8ec6557c775c0264d5526af2437eb7f6350e6ed82447299cf1f2096cf`.
- `git diff --check`: **PASS**.
- Nhật ký build và kiểm tra được lưu trong `docs/verification`; fixture và tệp đối chiếu tại `build/verification` trong workspace, không nằm trong gói nguồn.
