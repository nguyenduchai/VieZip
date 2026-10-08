# Hướng dẫn sử dụng ZipBrowser

ZipBrowser là ứng dụng macOS native (Swift + SwiftUI) để **xem, tìm kiếm và giải nén**
file archive **.zip, .rar, .7z, .tar.gz…** với giao diện kiểu Finder.

## 1. Cài đặt

- App đã được cài tại `/Applications/ZipBrowser.app`. Mở bằng Launchpad, Spotlight (`⌘Space` → gõ `ZipBrowser`), hoặc double-click file archive trong Finder.
- **File RAR** cần thêm công cụ `lsar`/`unar` (miễn phí). Cài một lần bằng Terminal:
  ```bash
  brew install unar
  ```
  Kiểm tra trong app: `ZipBrowser > Cài đặt… (⌘,) > Công cụ RAR`. Nếu mở file RAR mà thiếu tool, app sẽ báo lỗi kèm hướng dẫn.
- File **.7z / .tar.gz** dùng `bsdtar` có sẵn của macOS, không cần cài thêm.

## 2. Mở archive

| Cách | Thao tác |
|---|---|
| Trong app | Menu **Mở** trên toolbar (`⌘O`), chọn một hoặc nhiều file |
| Kéo-thả | Kéo file archive thả vào cửa sổ app |
| Từ Finder | Double-click file (nếu đã đặt ZipBrowser làm mặc định), hoặc chuột phải → **Open With → ZipBrowser** |

Mỗi archive mở trong **một tab riêng trên thanh tab** (nút `+` hoặc `⌘T` để mở thêm,
`×` để đóng, chuột phải có "Đóng các tab khác").
Mở nhiều file cùng lúc (chọn nhiều trong hộp Open, kéo-thả nhiều file) → mỗi file một tab.
Click để chuyển qua lại giữa các tab — trạng thái duyệt/tìm kiếm của từng tab được giữ nguyên.
Màn hình chào liệt kê file **mở gần đây** (bấm để mở lại), nút tạo ZIP mới.

## 3. Duyệt và tìm kiếm

- **Chế độ Cột** (mặc định, giống Finder): cột tự giãn theo tên dài nhất; click thư mục để mở cột con bên phải; phím **←** về thư mục cha, **→** vào thư mục con, **Enter** mở file.
- **Chế độ Danh sách**: bảng co giãn — kéo đường phân cách để chỉnh rộng cột, click tiêu đề cột để sắp xếp (Tên/Loại/Ngày sửa/Dung lượng).
- **Chế độ Lưới**: thumbnail lớn, phù hợp archive nhiều ảnh/file scan; double-click để mở.
- **Chế độ Lưới**: thumbnail lớn, phù hợp archive nhiều ảnh/file scan; double-click để mở.
- **Tìm kiếm**: ô search góc phải trên — tìm toàn bộ archive, hiện cả đường dẫn file.
  Khi đang tìm, hàng bộ lọc hiện dưới breadcrumb:
  - **Loại file**: Tất cả / Văn bản / Tài liệu / Hình ảnh / Nghe nhìn / Archive / Khác.
  - **Dung lượng**: mọi mức / dưới 1 MB / 1–10 MB / trên 10 MB.
  - **Ngày sửa**: mọi thời gian / 7 ngày qua / 30 ngày qua / năm qua / trước 1 năm.
  - **Trong nội dung**: tìm cả bên trong file văn bản, hiện trích đoạn khớp.
    Gõ không dấu vẫn tìm được chữ có dấu (vd `quyet dinh` khớp `Quyết định`).

## 4. Xem trước (Preview)

- Chọn một file → panel bên phải (chế độ Danh sách) hoặc cột cuối (chế độ Cột) hiện nội dung:
  - Văn bản/mã nguồn (txt, md, swift, json…): hiển thị trực tiếp, chọn-copy được.
  - Hình ảnh (png, jpg, gif, webp…): nút **− / % / +**, **pinch 2 ngón** để zoom, **double-click** chuyển đổi vừa khung ↔ 100%.
  - PDF: tự fit ngang trang, cuộn dọc, nút zoom.
  - Word (.doc/.docx/.rtf/.odt): chuyển sang HTML hiển thị full-width, nút cỡ chữ.
  - Các loại khác: dùng QuickLook chuẩn macOS (tự có zoom riêng).
- Nút **Xem trước** trên toolbar để bật/tắt panel. Panel chế độ Danh sách **kéo divider** để chỉnh rộng (double-click về tự động).

## 5. Mở file và giải nén

- **Mở file**: double-click file (hoặc Enter, hoặc chuột phải → Mở file) — app giải nén ra bộ nhớ tạm và mở bằng ứng dụng mặc định.
- **Kéo-thả ra ngoài**: kéo file từ danh sách thả thẳng vào Finder/Desktop để giải nén nhanh.
- **Giải nén trong app**: nút **Giải nén** → *mục đã chọn* hoặc *tất cả* → chọn thư mục đích (có thanh tiến trình % và nút Hủy).
- **Giải nén nhanh từ Finder**: chuột phải vào file archive →
  - **Menu top-level**: "Giải nén nhanh với ZipBrowser" hiện ngay trong menu chuột phải
    (cần bật 1 lần: System Settings → General → Login Items & Extensions → Extensions → Finder → bật ZipBrowser).
  - Dự phòng: **Services → Giải nén nhanh với ZipBrowser**.
  Kết quả là thư mục **cùng tên với file** nằm ngay cạnh file gốc (trùng tên thì `tên 2`, `tên 3`…), tự mở trong Finder.

## 6. File có mật khẩu

- Mở archive mã hóa (zip ZipCrypto, rar thường/RAR5 kể cả mã hóa tên file `-hp`) → app hiện bảng nhập mật khẩu.
  Nhập sai được báo và nhập lại; mật khẩu chỉ giữ trong phiên làm việc, tắt app là mất.
- Lưu ý: zip mã hóa chuẩn **AES (WinZip)** không mở được (giới hạn của engine `unar`).

## 7. Tạo và thêm file vào ZIP

- Menu **Mở** → **Archive ZIP mới từ thư mục…**: chọn file/thư mục → chọn nơi lưu → tạo `.zip` giữ nguyên cấu trúc, tự mở trong tab mới.
- Menu **Mở** → **Thêm file vào archive này…**: thêm file/thư mục vào file `.zip` đang mở, đặt dưới thư mục đang xem (mục trùng tên được bỏ qua).
- Chỉ áp dụng cho `.zip` (RAR/7Z/TAR chỉ đọc — do giới hạn bản quyền/định dạng).

## 8. Sửa ZIP, xem thông tin, tiện ích, chia sẻ

- **Xóa**: chuột phải file/thư mục → Xóa (xác nhận, thư mục xóa kèm toàn bộ bên trong). Chỉ `.zip`.
- **Đổi tên**: chuột phải file → Đổi tên… (giữ nội dung, ngày sửa). Chỉ `.zip`, không áp dụng file mã hóa/thư mục.
- **Thêm file**: kéo file từ Finder thả vào cửa sổ app (khi đang mở file `.zip`) để thêm dưới thư mục hiện tại.
- **Chia sẻ**: chuột phải file → Chia sẻ… (AirDrop, Mail, Lưu…) — app giải nén ra tạm rồi mở Share sheet chuẩn macOS.
- **Đặt làm mặc định**: Cài đặt → Chung → "Đặt làm mặc định…" cho ZIP/RAR/7Z/TAR.
- **Thông tin** (chuột phải → Thông tin): đường dẫn, loại, dung lượng, tỉ lệ nén, CRC32, phương pháp nén, ngày sửa, trạng thái mã hóa. File mã hóa có huy hiệu ổ khóa trong danh sách.
- **Mở gần đây**: màn hình chào liệt kê file đã mở (bấm để mở lại, `×` để gỡ).
- **Đặt làm mặc định**: Cài đặt → Chung → "Đặt làm mặc định…" (ZIP/RAR/7Z/TAR).

## 9. Cài đặt (`⌘,`)

| Nhóm | Tùy chọn |
|---|---|
| Chung | Hiện panel preview khi mở app; cỡ chữ preview văn bản; dung lượng text preview trực tiếp tối đa; đặt app mặc định; mở lại phiên làm việc; kiểu double-click |
| Hiển thị | Chế độ xem mặc định (Cột/Danh sách/Lưới); hiện file ẩn; xuống dòng khi xem văn bản; nền xem ảnh; cỡ thumbnail Lưới |
| Giải nén | Giải nén vào thư mục cạnh file không hỏi; mở thư mục kết quả sau khi xong; xóa file gốc sau khi xong |
| Hiệu năng | Số luồng giải nén song song; dọn bộ nhớ tạm ngay; xóa cache thumbnail |
| Công cụ RAR | Trạng thái `lsar`/`unar`, thư mục công cụ tùy chọn, nút sao chép lệnh cài đặt |

## 10. Phím tắt

| Phím | Tác dụng |
|---|---|
| `⌘O` | Mở archive |
| `⌘T` | Tab mới |
| `⌘,` | Cài đặt |
| `←` / `→` / `Enter` | Điều hướng cột / mở file |
| Double-click | Mở file / vào thư mục |

## 11. Xử lý sự cố

- **Không thấy menu giải nén nhanh**: nó nằm trong *chuột phải → Services* (không phải menu top-level). Mở app một lần từ `/Applications` để hệ thống nhận diện; đăng xuất/đăng nhập lại nếu vẫn thiếu.
- **Mở RAR báo thiếu tool**: chạy `brew install unar`, hoặc chỉ đường dẫn trong Cài đặt → Công cụ RAR.
- **File trong archive tên `._` hoặc `.DS_Store`**: là file ẩn của macOS — bật "Hiện file ẩn" trong Cài đặt → Hiển thị nếu cần xem.
- **Archive có mật khẩu**: nhập khi app hỏi; zip AES không hỗ trợ.
- **Nhật ký chẩn đoán**: app ghi sự kiện mở file/service vào `/tmp/zb-open.log` (hữu ích khi báo lỗi cho dev).
