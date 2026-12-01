# Báo cáo triển khai “Một hàng gọn” — ZipBrowser 1.1 build 8

Ngày 18/10/2026. Đã triển khai trong dự án hiện có, build Release và cài tại `/Applications/ZipBrowser.app`. Bản build 7 được giữ lại để có thể quay về. Không commit hoặc push.

## Giao diện bàn giao

Tab và tìm kiếm nằm chung **một hàng tiêu đề native**, cạnh các nút cửa sổ macOS. Các chức năng mở, tạo ZIP, giải nén, kiểm tra, hash, xuất báo cáo và chọn chế độ xem tiếp tục nằm trong menu đã chốt ở build 7.

- Một archive cũng có tab. Tab đang chọn được ưu tiên bề rộng; các tab còn lại có cùng cỡ chữ và bề rộng giới hạn. Tên ngắn được đo theo chữ thực tế, không kéo giãn ra toàn hàng.
- Tên dài rút gọn ở giữa, giữ phần cuối và đuôi định dạng. Rê chuột xem tên đầy đủ. Nhãn trợ năng đọc đủ tên, gồm tiếng Việt NFC/NFD.
- Khi mở nhiều tệp, chỉ các tab vừa chỗ được vẽ; tab đang chọn luôn nằm trong vùng này. Nút `⌄` kèm tổng số mở danh sách đủ tên của tất cả tab, đánh dấu tab đang chọn. Chọn tab đang ẩn đưa tab đó lên thanh. Cuối danh sách có **Đóng các tab khác**.
- Nút `+` và `⌘T` mở hộp chọn thêm archive. `×` đóng riêng tab; `⌘W` đóng tab đang chọn. Không áp giới hạn số tab mới.
- Tìm kiếm cố định bên phải. `⌘F` hoặc **View → Tìm trong tệp nén…** đưa con trỏ vào ô và chọn từ khóa hiện tại. Tìm trong tab đang chọn; chuyển tab giữ từ khóa riêng. Nút xóa chỉ xóa từ khóa của tab hiện tại.
- Breadcrumb ghi **Tất cả nội dung** và các thư mục bên trong, không lặp tên archive. Giữ nút Quay lại/Tiến tới/Về gốc.
- Đóng archive cuối trở về màn hình chào, ẩn tab, breadcrumb và tìm kiếm. Màn hình chào giữ Mở/Tạo ZIP. Các yêu cầu nhập tìm kiếm đến muộn khi archive đã đóng bị bỏ qua.

Phần bố trí dùng chữ 13 điểm, tab đang chọn nhiều tệp tối đa 248 điểm; tab không chọn 150–184 điểm; tab đơn dài tối đa 520 điểm nếu đủ chỗ. Ô tìm kiếm 180–240 điểm tùy bề rộng. Các giá trị này giới hạn bề rộng, không thu nhỏ chữ. Không thêm engine, thư viện hoặc chức năng nghiệp vụ mới.

## Kiểm thử tự động

Bảy bộ chạy sau bản sửa đóng tab bằng ID ổn định; mã nguồn được giữ nguyên trong suốt lượt chạy. Sau đó chỉ sửa `ContentView.swift` để đặt Đóng các tab khác vào menu tab và hoàn thiện trạng thái tìm kiếm khi về màn hình chào. Các tệp được biên dịch trong bảy bộ không thay đổi; đã build Release và chạy lại những luồng native bị ảnh hưởng trên bundle cuối. Chi tiết `source-validation-phases.json`.

| Bộ kiểm thử | PASS | FAIL |
|---|---:|---:|
| Bố trí tab, biên kích thước, focus, query riêng, snapshot khi đóng tab | 54 | 0 |
| Menu, bật/tắt, định tuyến và yêu cầu hộp thoại trùng | 27 | 0 |
| Hồi quy điều hướng, tìm kiếm và giải nén an toàn | 12 | 0 |
| Mở trực tiếp, chống trùng, tab độc lập, khôi phục phiên | 15 | 0 |
| Nghiệp vụ: giải nén, mật khẩu, hash, CSV/TXT, tạo ZIP, lỗi và bảo vệ nguồn | 115 | 0 |
| Unicode với fixture kiểm soát | 24 | 0 |
| Chỉ mục, cache, thay đổi nguồn, hủy mở và footer ZIP | 16 | 0 |
| **Tổng** | **263** | **0** |

Bộ bố trí kiểm tra cửa sổ hẹp/rộng và 1, 4, 12, 120 tab tại đầu/giữa/cuối danh sách; tab đang chọn luôn nằm trong vùng hiển thị, tổng bề rộng không vượt ngân sách, tab không chọn không bị bóp dưới mức đọc được. Có ca giữ snapshot cũ sau khi mảng tab đã thu ngắn để bảo vệ lỗi phát hiện qua native.

**SKIP 2** ca Unicode dùng archive thực của các lần trước: phiên này chỉ dùng dữ liệu tổng hợp, không đưa hồ sơ thực vào bộ test và không tính kết quả cũ thành PASS hiện tại. Bộ 24 fixture Unicode đã chạy lại đầy đủ.

## Kiểm thử native

Đã quan sát **36 ca PASS trong đợt triển khai/debug**, qua AX và ảnh của ứng dụng macOS, với 12 archive tổng hợp có tên dài và tiếng Việt. Từng ca và giai đoạn quan sát được ghi tại `gui-results.json`; các ca trên bundle cuối được đánh dấu `final-bundle`. Đây không phải tuyên bố rằng toàn bộ 36 ca được chạy nguyên bộ sau mỗi thay đổi nhỏ. Những ca liên quan đến lỗi đã sửa được kiểm tra lại.

Các đường đã kiểm tra gồm:

- Một tab, bốn tab và 12 tab; chống trùng khi chọn lại archive đã mở; danh sách đủ tên và dấu chọn; chọn tab đang ẩn hiển thị đúng dữ liệu riêng.
- Cửa sổ 1000 × 700 điểm: ba tab vừa chỗ, tab chọn rộng hơn, ô tìm kiếm ở bên phải. Đã kiểm tra native zoom sang cửa sổ rộng hơn và thanh tự hiện thêm tab. Kích thước tối thiểu được chuẩn bị bằng giá trị frame riêng cho phiên test rồi khôi phục; không dùng các lần kéo cửa sổ không thành công để tính PASS.
- `⌘F`, thay từ khóa, tìm `de nghi` ra `Đề nghị.txt`, tìm tên chỉ thuộc archive khác trả 0; chuyển qua lại giữ query riêng; xóa một query không xóa query tab khác.
- Tên NFD và nội dung xem trước tiếng Việt; Danh sách, Cột, Lưới; mở thư mục, breadcrumb và nút Quay lại.
- `⌘E` từ archive 07 mở phạm vi một tệp đã chọn, giải nén thật thành công. Đọc lại đầu ra bằng ZIP độc lập: chỉ một tệp được tạo, toàn bộ byte khớp payload trong archive. Kết quả `gui-output-verification.json`.
- Menu tìm kiếm vô hiệu khi hộp giải nén/Cài đặt đang có focus; đóng Cài đặt bằng `⌘W` vẫn giữ 12 archive.
- Khôi phục phiên 12 tệp; đóng tab không chọn gần cuối, đóng tab cuối đang chọn, đóng tab đầu bằng `⌘W` khi tìm kiếm có focus; đóng các tab khác; đóng tệp cuối về màn hình chào sạch; mở lại và tìm kiếm thành công.
- Trên bundle cuối đã lặp lại chuỗi **12 → 11 → 10 → 1 → màn hình chào → mở lại**, gồm ca từng gây crash, menu đóng các tab khác và tìm kiếm mới sau khi mở lại.

SHA-256 của **12/12 archive mẫu giữ nguyên** sau toàn bộ lượt native. Tệp nguồn thật không được dùng làm đầu ra test. Thiết lập phiên, frame cửa sổ và nơi mở hộp chọn đã được khôi phục từ bản sao riêng tư; giữ danh sách gần đây ban đầu và loại các mục test của đợt này. Có kiểm tra đọc lại giá trị sau khôi phục tại `preferences-restoration.json`.

## Lỗi đã sửa

1. **Đóng tab có thể làm ứng dụng thoát:** `ForEach` giữ index của mảng tab cũ nhưng đọc lại mảng sống sau khi tab bị xóa, gây `Index out of range`. Đổi sang snapshot đối tượng/bề rộng và ID UUID ổn định trước khi SwiftUI dựng child. Đã thêm bốn ca tự động và lặp lại ca native gây crash trên bundle cuối.
2. **⌘F chưa focus được ô SwiftUI trong toolbar:** dùng `NSSearchField` native, yêu cầu first responder ở cửa sổ đang có focus, chọn từ khóa hiện tại; giữ kiểm tra khả dụng theo tab/hộp thoại.
3. **Tên một tệp ngắn bị rút gọn sớm:** đo đúng chữ medium và cộng đủ phần icon, nút đóng, khoảng đệm.
4. **Nhãn trợ năng nhiều tab bị kế thừa tên tab đầu:** chứa riêng nhóm trợ năng của từng tab, nhãn chọn/đóng đọc đúng tên đầy đủ.
5. **Sự kiện nhập còn chờ khi đóng tệp cuối:** ẩn search khi về màn hình chào, khởi tạo đúng trạng thái enabled ngay lúc tạo control và chặn delegate nếu archive không còn khả dụng.
6. **Menu ngữ cảnh tab bị menu toolbar AppKit chặn:** chuyển Đóng các tab khác vào cuối danh sách tab, đã kiểm tra từ nhiều tab về một tab thành công.

Lượt đầu của bộ test mới có lỗi ở mã test vì gán thuộc tính chỉ đọc `isArchiveOpen`; đã sửa test để mở ZIP thật và chờ tải hoàn tất. Lỗi biên dịch test, các lần build trước sửa và các lỗi native ban đầu được giữ ở `initial-attempt/` và `gui-initial-failures.json`, không thay bằng kết quả PASS.

## Build, cài và bàn giao

- Release ứng dụng và Finder Sync **PASS**; cả bốn cấu hình target dùng version 1.1/build 8.
- Bundle cài khớp byte, quyền tệp và symlink của Release; chữ ký `codesign --verify --deep --strict` **PASS**.
- Build 7 trước cập nhật giữ tại `/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build8-20261018-233433.app`. Không thay các gói build 7 đã bàn giao.
- Gói ứng dụng: `build/ZipBrowser-1.1-build8-macOS.zip`.
- Gói mã nguồn đầy đủ hiện tại: `build/ZipBrowser-1.1-build8-source.zip`, gồm mã ứng dụng, dự án, tests, scripts, hướng dẫn và bằng chứng. Loại `.git`, build, xcuserdata, `source-review` và cây đầu ra giải nén sinh khi test.
- Kiểm tra CRC hai ZIP; bung gói ứng dụng để so toàn bộ byte/quyền/symlink và chữ ký; so từng byte nguồn trong gói với checkout. Kết quả `handoff-results.json`; hash hai gói tại `build/ZipBrowser-1.1-build8-SHA256SUMS.txt`.

## Giới hạn kết luận

Native chạy trên máy hiện tại **macOS 27.0.1, Apple Silicon arm64**. Chưa chạy giao diện trên các macOS khác, chưa kiểm tra lại việc macOS nạp/bật Finder Sync/Services và chưa thử toàn bộ định dạng/mật khẩu/lỗi bằng GUI. 120 tab chỉ được kiểm tra thuật toán bố trí; native dùng tối đa 12. Không có số đo mới về thời gian khởi động hoặc mở archive trong đợt giao diện này.

Bản cài dùng chữ ký ad-hoc để chạy cục bộ; chưa có Developer ID/notarization để phát hành công khai.
