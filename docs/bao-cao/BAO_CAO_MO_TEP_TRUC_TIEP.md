# Báo cáo mở tệp trực tiếp và tab — ZipBrowser 1.1 (build 4)

Ngày kiểm chứng: 11/10/2026, trên máy Mac arm64 hiện tại. Đây là bản bổ sung cho bản nghiệp vụ build 3; báo cáo và bằng chứng nghiệp vụ trước đó được giữ nguyên.

## Kết quả thực hiện

Mở tệp nén trực tiếp từ Finder bằng ZipBrowser sẽ đọc chính tệp đó và chọn tab của tệp. Mỗi tệp khác được mở trong tab riêng ở cùng cửa sổ. Mở lại tệp đã có tab sẽ chuyển về tab đó, giữ tìm kiếm, lựa chọn và kiểu xem. Tên tệp hiện trên tab ngay từ lúc đang tải, kể cả nếu tệp bị lỗi.

Việc nhận tệp từ macOS được tập trung tại AppDelegate, với một Workspace dùng chung theo vòng đời ứng dụng. Loại bỏ bộ URL chờ và đường nhận trùng ở từng ContentView. Tệp mở lúc ứng dụng khởi động có ưu tiên hơn phiên cũ. Tab mới không cần đợi tab đang chọn tải xong. Ứng dụng vẫn chạy khi đóng cửa sổ; tệp mới từ Finder hiện lại cửa sổ với các tab đang có.

Không thêm engine, thư viện hoặc định dạng mới. Tệp nén nguồn tiếp tục chỉ đọc theo phạm vi nghiệp vụ đã chốt. Không tự thay đổi ứng dụng mặc định của macOS: dùng **Mở bằng → ZipBrowser**; bấm đúp nếu định dạng đó đã được đặt mở bằng ZipBrowser.

## Kiểm thử tự động: 27/27 PASS

`Tests/DirectOpenChecks.swift` có **15/15 PASS**:

1. Mở trước khi giao diện xuất hiện, ưu tiên tệp được yêu cầu hơn phiên cũ.
2. Tệp thứ hai mở ngay trong tab khác khi tệp đầu còn đang tải.
3. Mở lại tệp đang tải không tạo tab trùng.
4. Nội dung A/B được đọc đúng và không lẫn giữa các tab.
5. Mở lại tệp giữ tìm kiếm, kiểu xem và lựa chọn.
6. Đường dẫn liên kết tới cùng nguồn chọn tab hiện có.
7. Mở nhiều tệp tạo các tab duy nhất theo thứ tự và lưu phiên đúng.
8. Tệp không hỗ trợ, URL từ xa và thư mục không thay tab đang chọn.
9. Danh sách hỗn hợp vẫn mở tệp nén hợp lệ.
10. Tệp đã bị xóa có lỗi và tên tab riêng; các tab khác được giữ.
11. Tệp hỏng được giữ riêng khi mở tiếp một tệp hợp lệ.
12. Tệp đã đóng tab có thể mở lại trong tab mới.
13. Chạy ứng dụng thông thường khôi phục các tệp hợp lệ một lần; tệp Finder mở sau đó có tab riêng.
14. Tắt khôi phục phiên vẫn cho mở trực tiếp tệp.
15. Byte của mọi nguồn kiểm thử vẫn nguyên vẹn.

`Tests/RegressionChecks.swift` có **12/12 PASS**, kiểm tra giải nén, trùng tên, hủy, đường dẫn/liên kết không an toàn, Unicode, điều hướng và trạng thái tab độc lập.

## Kiểm thử ứng dụng thực tế

Các ca dưới đây được thao tác bằng Finder và cửa sổ ZipBrowser, dùng ZIP tổng hợp riêng; không dùng hồ sơ người dùng.

| Ca | Kết quả | Quan sát |
|---|---|---|
| G01: Bấm đúp A khi ứng dụng chưa chạy | PASS | Một tab A, đọc `Chỉ thuộc A.txt`; phiên cũ không chiếm chỗ |
| G02: Bấm đúp B khi ứng dụng đang chạy | PASS | Hai tab A/B trong cùng cửa sổ; B được chọn, đọc `Chỉ thuộc B.txt` |
| G03: Bấm đúp lại A/B | PASS | Số tab không tăng |
| G04: Giữ tìm kiếm riêng giữa A/B | PASS | `thuộc A` còn trong A khi mở lại; không xuất hiện trong B |
| G05: Chọn hai tệp C và Nhiều mục rồi Mở | PASS | Thêm hai tab riêng; tổng bốn tab, tệp cuối được chọn |
| G06: Đóng cửa sổ, mở tiếp C từ Finder | PASS | Tiến trình vẫn giữ nguyên PID khi đóng; cửa sổ hiện lại, tab A/B giữ nguyên và có thêm C |
| G07: Thông báo lỗi của tệp hỏng trong giao diện Finder | SKIP | Thao tác Finder khác trên máy làm gián đoạn ca cuối. Thử thêm từ hộp Mở: nút Mở bị vô hiệu với ZIP cố ý không hợp lệ, nên chưa quan sát được thông báo lỗi. Xử lý tệp hỏng và giữ tab đã được xác nhận trong bộ tự động |

G01–G06 được xác nhận trên bản build 4 cuối cùng sau sửa hành vi đóng cửa sổ. Trong lúc debug, bản trung gian đã tự thoát khi đóng cửa sổ; bổ sung xử lý vòng đời AppKit và thử lại bằng PID cùng sự kiện mở tệp thực tế đã khắc phục hành vi này. Không có lỗi chưa sửa trong 27 ca tự động hoặc sáu nhóm giao diện đã thực hiện. Không coi SKIP là PASS.

## Build, cài đặt và bàn giao

Release của ứng dụng và Finder extension build thành công. Bản đã ký cục bộ được cài tại `/Applications/ZipBrowser.app`, phiên bản **1.1, build 4**, arm64. Byte/chế độ tệp của bundle cài đặt khớp bản Release và kiểm tra chữ ký sâu/nghiêm ngặt đạt. Build 3 được giữ trong bản sao lưu được ghi ở `installation.json`.

Gói bàn giao đặt trong `build/`:

- `ZipBrowser-1.1-build4-macOS.zip`: ứng dụng đã cài và kiểm chứng.
- `ZipBrowser-1.1-build4-source.zip`: nguồn hiện tại cùng tài liệu/bằng chứng, loại dữ liệu giải nén sinh ra, build và bản nguồn gốc dùng để đánh giá.
- `ZipBrowser-1.1-build4-SHA256SUMS.txt`: checksum hai gói.

Script đóng gói kiểm tra CRC ZIP, khôi phục app và so sánh byte/chế độ tệp/chữ ký, đối chiếu từng tệp nguồn trong ZIP với workspace. Kết quả cuối ở `docs/verification/DIRECT-OPEN-20261011/handoff-results.json`. Gói build 3 cũ vẫn được giữ.

## Bằng chứng và giới hạn

`docs/verification/DIRECT-OPEN-20261011/` chứa kết quả 15 ca mở trực tiếp, log 12 ca hồi quy, biên bản GUI, log build/chữ ký, kết quả cài đặt, kiểm tra nguồn và đóng gói. Cả năm ZIP tổng hợp dùng cho giao diện giữ nguyên SHA-256 sau kiểm thử. Bốn khóa cài đặt dùng cho kiểm thử được sao lưu riêng bên ngoài gói nguồn và khôi phục sau khi thoát ứng dụng kiểm thử; các cài đặt hiện tại khác được giữ.

Bộ nghiệp vụ 115 ca của build 3 không chạy lại trong thay đổi này; các engine không thay đổi. Kết quả và giới hạn định dạng tiếp tục căn cứ vào `BAO_CAO_KIEM_THU_NGHIEP_VU.md`. Chưa kiểm thử thay đổi mở tệp trên Mac Intel hoặc macOS 14. Đây là bản cục bộ, chưa Developer ID/notarization.

Thiết kế dùng callback [NSApplicationDelegate.application(_:open:)](https://developer.apple.com/documentation/appkit/nsapplicationdelegate/application(_:open:)) và một scene [Window](https://developer.apple.com/documentation/swiftui/window) của Apple; hành vi cuối được kiểm chứng trực tiếp trên ứng dụng đã cài.
