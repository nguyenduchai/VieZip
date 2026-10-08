# Hướng dẫn sử dụng ZipBrowser — bản Duyệt nội dung

Bản 1.0 (build 2), điều chỉnh ngày 08/10/2026. ZipBrowser là ứng dụng macOS native dùng Swift/SwiftUI để duyệt, tìm kiếm, xem trước và giải nén tệp nén.

## Mở và duyệt tệp nén

Bấm **Mở…** hoặc `⌘O`, chọn một hoặc nhiều tệp. Mỗi tệp nén mở trong một tab. Nút `+` hoặc `⌘T` mở thêm; `×` đóng tab. Chuyển tab giữ thư mục, kiểu xem, lựa chọn và tìm kiếm trong phiên hiện tại. Tùy chọn mở lại phiên chỉ khôi phục danh sách tệp nén sau khi chạy lại ứng dụng.

Chế độ mặc định **Danh sách** có cây thư mục bên trái, bảng nội dung ở giữa và vùng **Xem trước / Thông tin** bên phải. Bấm thư mục trên cây hoặc bấm đúp thư mục trong bảng để đi vào. Thanh đường dẫn có nút Lùi, Tiến và về gốc. Bấm tiêu đề bảng để sắp xếp theo Tên, Loại, Dung lượng hoặc Ngày sửa.

Thanh công cụ còn có **Cột** và **Lưới**. Cột giữ các thư mục cha để điều hướng; Lưới dùng thumbnail hoặc biểu tượng. Chuyển kiểu xem giữ thư mục và các mục đang chọn. Trong Lưới, `⌘`-bấm để thêm/bớt lựa chọn, `Shift`-bấm để chọn một đoạn.

Nút **Cây thư mục** và **Xem trước** bật/tắt các vùng tương ứng. Kéo đường phân cách để đổi chiều rộng; bấm đúp đường phân cách để về tự động. Ứng dụng nhớ chiều rộng. Chọn tệp hoặc bật xem trước không tự thay đổi kích thước cửa sổ.

## Xem trước và thông tin

Chọn tệp để xem nội dung bên phải. Văn bản hiển thị trực tiếp; ảnh, PDF và các tài liệu dùng các trình xem có sẵn của dự án. Tab **Thông tin** hiển thị đường dẫn, loại, dung lượng, kích thước nén, phương pháp nén, CRC32, ngày sửa và trạng thái mã hóa khi engine cung cấp. Giá trị chưa biết hiển thị dấu `—` hoặc “Không rõ”. Chọn nhiều mục hiển thị số lượng và tổng dung lượng, tính cả nội dung thư mục.

**Space** mở bảng xem nhanh; **Enter** mở tệp bằng ứng dụng mặc định hoặc đi vào thư mục trong Danh sách/Lưới. Bấm đúp tệp mở bằng ứng dụng mặc định nếu tùy chọn tương ứng đang bật. Tệp được giải nén vào vùng tạm trước khi mở.

## Tìm kiếm

Gõ vào ô **Tìm trong tệp nén**. Tìm tên hỗ trợ tiếng Việt không dấu, ví dụ `huong dan` khớp `Hướng dẫn.md`. Khi tìm kiếm, hàng bộ lọc cho chọn phạm vi **Toàn bộ tệp nén** hoặc **Thư mục hiện tại**, loại, dung lượng và ngày sửa. Bật **Trong nội dung** để tìm trong những tệp văn bản được engine hỗ trợ. Điều hướng sang thư mục khác sẽ xóa truy vấn.

## Giải nén

Bấm **Giải nén…** để mở hộp giải nén toàn bộ. Để giải nén một phần, chọn tệp/thư mục rồi bấm **Giải nén mục này…** trong vùng bên phải, hoặc dùng menu chuột phải. Chọn nhiều mục rồi dùng nút giải nén các mục đã chọn. Một thư mục được chọn bao gồm toàn bộ mục con; cấu trúc và thư mục rỗng được giữ.

Hộp giải nén cho chọn phạm vi, thư mục đích, tạo thư mục bao ngoài và cách xử lý trùng tên:

| Cách xử lý | Hành vi |
|---|---|
| Hỏi trước khi thay thế | Kiểm tra trước khi ghi; khi có trùng tên sẽ hỏi cách xử lý |
| Giữ cả hai | Thêm số vào tên mới; giữ nguyên cây con nếu phải đổi tên thư mục |
| Bỏ qua | Giữ mục đích đã có; báo số mục bị bỏ qua |
| Thay thế tệp | Chỉ thay tệp sau khi giải nén vào vùng tạm thành công; không xóa đệ quy thư mục đích |

**Giữ tệp nén gốc** là mặc định. Tùy chọn đưa gốc vào Thùng rác chỉ có hiệu lực khi giải nén toàn bộ hoàn tất và không có mục bị bỏ qua. Giải nén một phần luôn giữ gốc. Hủy hoặc lỗi cũng giữ gốc; các mục đã hoàn tất ở thư mục đích vẫn còn. Nếu engine đang xử lý một mục lớn, giao diện hiển thị đang chờ mục đó hoàn tất trước khi hủy. Tiến trình tính theo số mục thực tế.

Nếu bật vị trí cạnh tệp trong Cài đặt, hộp giải nén điền sẵn thư mục đích; vẫn có thể đổi trong từng lần. Thư mục bao ngoài tự thêm số khi đã tồn tại.

## Tạo và sửa ZIP

**Tạo ZIP…** chọn nguồn và nơi lưu. **Thêm…** thêm tệp/thư mục vào ZIP đang mở, dưới thư mục hiện tại. Kéo tệp nén vào cửa sổ mở tab; kéo tệp/thư mục thường vào ZIP để thêm. Định dạng chỉ đọc sẽ báo lý do nếu thao tác không được hỗ trợ.

Xóa và đổi tên nằm trong menu chuột phải. Các thao tác sửa ZIP vẫn ghi ngay vào tệp theo engine hiện tại; bản này không bổ sung Hoàn tác hoặc mô hình bản làm việc rồi Lưu/Hủy. Tab không dùng dấu chấm “chưa lưu” cho các thay đổi đã ghi. Nên dùng bản sao nếu cần thử các thao tác sửa dữ liệu.

## Định dạng và công cụ

| Định dạng | Khả năng hiện có |
|---|---|
| ZIP thường | Mở, xem trước, giải nén, tạo, thêm/xóa/đổi tên theo engine hiện có |
| ZIP ZipCrypto, RAR | Cần `lsar`/`unar`; có hộp mật khẩu khi cần |
| 7Z, TAR và các TAR nén được engine nhận diện | Đọc/giải nén qua `bsdtar` có sẵn trên macOS |
| ZIP AES | Chưa được hỗ trợ |

Kiểm tra công cụ trong **Cài đặt → Định dạng & công cụ**. Nếu thiếu `unar`, trang này có nút sao chép lệnh cài đặt. Không có công cụ mới được cài tự động bởi đợt điều chỉnh này. Khi mở 7Z/TAR, engine hiện tại vẫn giải nén toàn bộ vào cache trước khi duyệt; chưa có tối ưu liệt kê metadata trước.

## Cài đặt và phím tắt

`⌘,` mở Cài đặt với năm trang: **Chung**, **Hiển thị**, **Giải nén**, **Định dạng & công cụ**, **Nâng cao**. Các thay đổi nằm trên bản nháp; bấm **Lưu** để áp dụng hoặc **Thoát** để hủy.

| Phím | Tác dụng |
|---|---|
| `⌘O` | Mở tệp nén |
| `⌘T` | Mở thêm tab |
| `⌘,` | Cài đặt |
| `⌘⌥P` | Bật/tắt vùng xem trước |
| `Space` | Xem nhanh mục đang chọn |
| `Enter` | Mở tệp hoặc thư mục |
| `←` / `→` trong Cột | Điều hướng cột |
| `Escape` | Đóng hộp đang mở khi có nút Hủy/Đóng |

## Giải nén nhanh từ Finder

Finder Service và Finder Sync được giữ. Giải nén nhanh tạo thư mục cùng tên cạnh tệp gốc và thêm số nếu trùng. Finder Sync cần được bật trong cài đặt Extensions của macOS. Service nằm trong menu **Services**; Finder Sync cung cấp lệnh riêng khi được hệ thống nạp. Bộ kiểm tra của bản này tập trung vào ứng dụng chính và dịch vụ giải nén mới; chưa kiểm tra lại menu Finder Sync sau đăng xuất/đăng nhập.
