# ZipBrowser 1.1 — build 9

Ngày bàn giao: **19/10/2026**. Phương án đã chốt: **Thanh bên theo chức năng**.

## Kết quả bàn giao

Đã triển khai Cài đặt mới, Việt/Anh, menu phân loại và bấm đúp mở tệp/thư mục vào ứng dụng native. Bản **1.1 (9)** đã được cài tại `/Applications/ZipBrowser.app`, build Release cả ứng dụng và Finder extension. Bản cài trùng byte, quyền thực thi và liên kết với bản Release; chữ ký cục bộ kiểm tra thành công.

Kết quả cuối: **390/390 kiểm thử tự động PASS, 0 FAIL**. Kiểm thử giao diện thật đã xác nhận các luồng chính nêu dưới đây. Các lỗi phát hiện trong quá trình kiểm thử được giữ trong nhật ký lịch sử và có bằng chứng kiểm tra lại sau sửa; không tính các lần chạy lại thành ca mới.

## Những gì đã triển khai

### Cài đặt có thanh bên

7 nhóm, **38 lựa chọn lưu được**. Các thao tác phụ như đặt ứng dụng mặc định, chọn thư mục công cụ, dọn cache và khôi phục mặc định không được cộng vào số 38.

| Nhóm | Số lựa chọn | Nội dung |
|---|---:|---|
| Chung | 4 | Việt/Anh/theo hệ thống; khôi phục phiên; màn hình bắt đầu; số tệp gần đây |
| Duyệt tệp & tab | 3 | Chuyển sang tab mới; nhớ thư mục/vị trí cuộn từng tab; vị trí chèn tab |
| Giao diện | 7 | Sáng/tối/theo hệ thống; chế độ xem; mật độ; cỡ chữ; tệp ẩn; metadata macOS; tệp tạm Office |
| Tìm kiếm & xem trước | 9 | Phân biệt dấu; phạm vi tìm; tìm nội dung; vùng xem trước; xuống dòng; giới hạn văn bản; cỡ chữ xem trước; ảnh thu nhỏ; nền ảnh |
| Giải nén | 5 | Đích mặc định; thư mục bao ngoài; xử lý trùng; mở kết quả; giữ ngày sửa |
| Báo cáo | 6 | CSV/TXT; toàn bộ/đã chọn; SHA-256 nguồn; SHA-256 đầu ra; định dạng ngày; nhớ lựa chọn xuất |
| Lưu trữ & công cụ | 4 | Tuổi tệp tạm; ngân sách tệp tạm; cache ảnh; tìm công cụ tự động/thư mục tùy chọn |

Thay đổi được giữ ở **bản nháp**. Lưu chỉ bật khi có thay đổi; Hủy bỏ bản nháp. Khôi phục theo nhóm hoặc toàn bộ cũng tác động vào bản nháp và cần Lưu để áp dụng. Các tùy chọn nâng cao được gom trong nhóm liên quan. Cửa sổ dùng chiều rộng thanh bên đủ để hiện nhãn dài ở cả hai ngôn ngữ.

Đổi ngôn ngữ dùng **Lưu & mở lại** để giao diện, menu và hộp thoại chuyển cùng nhau. Ứng dụng chuyển lại các archive đang mở sang phiên mới, kể cả khi tùy chọn khôi phục phiên đang tắt. Khi đang xử lý tác vụ, ngôn ngữ mới áp dụng ở lần mở lại tiếp theo.

### Menu và thao tác mở

Menu chính: **Tệp / Sửa / Xem / Điều hướng / Tệp nén / Cửa sổ / Trợ giúp**, tương ứng **File / Edit / View / Go / Archive / Window / Help**. Trong Tệp nén, các lệnh được nhóm thành giải nén, kiểm tra/đối chiếu và báo cáo. Tùy chọn hiển thị dẫn thẳng đến nhóm Giao diện trong Cài đặt.

Bấm một lần chọn mục và xem trước. Bấm đúp thư mục để đi vào; bấm đúp tệp để mở bằng ứng dụng mặc định. Return mở mục đang chọn. Đã kiểm chứng bằng thao tác con trỏ thực trong **Danh sách, Cột và Lưới**. Mở tệp từ bên trong archive tạo bản tạm; không ghi ngược vào archive nguồn.

Giữ giao diện **Một hàng gọn**: tab và tìm kiếm chung hàng tiêu đề. Thư mục, chế độ xem, tìm kiếm và vị trí cuộn được giữ riêng theo tab khi bật tùy chọn tương ứng.

### Phạm vi và dung lượng

Không thêm engine giải nén, dịch vụ mạng, cơ sở dữ liệu hoặc hàng đợi nền lâu dài. Các chức năng nghiệp vụ đã chốt và bộ xử lý archive hiện có tiếp tục được dùng. Dung lượng file trong bundle tăng từ **5.271.312 byte** của build 8 lên **5.963.984 byte** của build 9, tăng **692.672 byte**, khoảng **0,66 MiB**; đây là dung lượng bundle trước khi nén, không phải RAM.

Tệp tạm có cơ chế nhận diện ứng dụng đang dùng bản tài liệu mở ra. Dọn tự động bỏ qua vùng tạm được bảo vệ khi tiến trình nhận vẫn còn chạy; đây là cách bảo thủ theo vòng đời tiến trình, không phải xác định chính xác từng tab tài liệu của ứng dụng khác.

## Kiểm thử tự động cuối

Các bộ được biên dịch và chạy lại với mã nguồn cuối; bằng chứng ở [SETTINGS-20261019](../verification/SETTINGS-20261019/automated-summary.json).

| Bộ | PASS | FAIL |
|---|---:|---:|
| Hồi quy nền tảng | 12 | 0 |
| Menu và điều phối lệnh | 27 | 0 |
| Tab gọn | 54 | 0 |
| Mở tệp trực tiếp | 15 | 0 |
| Nghiệp vụ, giải nén, lỗi và bảo vệ nguồn | 115 | 0 |
| Unicode | 24 | 0 |
| Tối ưu mở tệp và cache | 16 | 0 |
| Cài đặt và tích hợp mới | 127 | 0 |
| **Tổng** | **390** | **0** |

Bộ Cài đặt kiểm tra định danh đủ 38 lựa chọn, lưu/đọc lại các giá trị, giới hạn đầu vào, tương thích khóa cũ, bản nháp/Hủy/khôi phục, lựa chọn xuất báo cáo, bộ lọc hiển thị, tìm có/không dấu, thứ tự/focus tab, ngày giải nén, quyền bảo vệ tệp tạm và ngân sách cache. Bộ fixture Cài đặt cũng đã được tạo mới ở thư mục riêng và chạy lại 127 ca; lần này không được cộng trùng vào tổng.

Kiểm tra bản dịch: **414 khóa mỗi ngôn ngữ**, đối chiếu **244 khóa UI do trình biên dịch trích xuất**, không thiếu khóa và không lệch tham số định dạng. Bằng chứng: [localization-results.json](../verification/SETTINGS-20261019/localization-results.json).

## Kiểm thử giao diện thật

| Luồng | Kết quả cuối | Bằng chứng/giới hạn |
|---|---|---|
| 7 nhóm Cài đặt Việt/Anh, phần nâng cao | PASS | Cây truy cập và ảnh cửa sổ thực; nhãn dài không còn cắt |
| Lưu/Hủy và khôi phục theo nhóm | PASS | Hủy không đổi thiết lập đã lưu; khôi phục chỉ sửa bản nháp |
| Lưu giao diện tối, hàng gọn, cỡ chữ | PASS | Kiểm tra cả hiển thị và giá trị đã lưu |
| Việt → Anh → Việt | PASS | Menu và trình duyệt đổi ngôn ngữ; giữ archive đang mở qua lần khởi động lại |
| Menu mới và nhóm lệnh Tệp nén | PASS | Menu native Việt/Anh, ba nhóm chức năng |
| Bấm một lần chọn, bấm đúp mở thư mục/tệp | PASS | Danh sách, Cột, Lưới; mở ứng dụng mặc định đã nhận đúng bản tạm |
| Tab độc lập và tìm tên tiếng Việt không dấu | PASS | Mỗi tab giữ thư mục, chế độ xem và từ khóa riêng |
| Giữ cuộn khi chuyển tab | PASS | Danh sách: 0,402394 → 0,402394; Cột: 0,389693 → 0,389693; Lưới: 0,163105 → 0,163105 |
| Mặc định hộp giải nén | PASS | Đích/thư mục bao ngoài/mở kết quả lấy đúng thiết lập |
| Giải nén toàn bộ qua UI | PASS | 91 mục, 0 bỏ qua; so sánh độc lập đủ 87 tệp, đúng byte |
| Xuất danh mục CSV tiếng Anh qua UI | PASS | 89 dòng; UTF-8; tiêu đề tiếng Anh; tên Unicode và SHA-256 nguồn đúng |

Các trị số cuộn là giá trị chuẩn hóa của thanh cuộn native trong cùng cửa sổ kiểm thử, không phải số giây. Bằng chứng cuối được lưu riêng trong [native-scroll-final.json](../verification/SETTINGS-20261019/native-scroll-final.json), cùng cây giao diện của từng bố cục.

Giải nén toàn bộ giữ cả `.DS_Store`, `__MACOSX` và `~$Office.docx` dù trình duyệt đang ẩn chúng. Đối chiếu với nội dung archive độc lập cho kết quả **87/87 file khớp byte**. SHA-256 archive nguồn trước/sau giữ nguyên:

```text
a30a5a2bf42af78a751167b6daed450e4e8882b5a4dcd4a7b2b4d5a5e50dcc52
```

Bằng chứng: [native-extraction-validation.json](../verification/SETTINGS-20261019/native-extraction-validation.json), [report-export-validation.json](../verification/SETTINGS-20261019/report-export-validation.json), [columns-default-open-validation.json](../verification/SETTINGS-20261019/columns-default-open-validation.json).

## Lỗi phát hiện và đã sửa

1. **Nhãn thanh bên bị cắt:** tăng bề rộng thanh bên và kiểm tra lại đủ 7 nhóm Việt/Anh.
2. **Mở nhóm Lưu trữ & công cụ có thể làm ứng dụng thoát:** loại bỏ việc gọi tiến trình tìm công cụ trong lúc SwiftUI dựng giao diện; chuyển sang kiểm tra đường dẫn thực thi bằng hệ thống tệp. Đã mở lại cả hai ngôn ngữ thành công.
3. **Bấm đúp không ổn định ở chế độ Cột:** native List nuốt sự kiện; vùng xem trước còn làm cột đổi chiều rộng giữa hai lần bấm. Đã xử lý sự kiện từng hàng và giữ chiều rộng cột ổn định, kiểm tra lại cả thư mục và tệp chưa chọn.
4. **Mất vị trí cuộn khi chuyển tab:** chọn đúng vùng cuộn native, chỉ ghi cho tab đang hoạt động và khôi phục sau khi hàng đã được bố trí. Lần cuối cả ba bố cục giữ đúng vị trí như bảng trên.
5. **Giải nén toàn bộ từ chối tệp tạm Office ở gốc:** quy tắc cũ chặn mọi tên bắt đầu bằng `~`. Đã cho phép tên literal `~$...`, tiếp tục chặn `~/...`, đường dẫn tuyệt đối, `..` và liên kết không an toàn. Bổ sung ca hồi quy và giải nén lại qua UI thành công.
6. **Một số chuỗi tiếng Anh và lựa chọn số chưa nhất quán:** bổ sung bản dịch động, menu và báo cáo; chuẩn hóa giá trị số khi đọc lại Cài đặt. Kiểm tra bản dịch và lưu/đọc lại đều đạt.

Nhật ký [native-observations-final.json](../verification/SETTINGS-20261019/native-observations-final.json) giữ cả FAIL ban đầu, gồm các lần sửa cuộn chưa đạt. Không được đọc các dòng lịch sử đó như kết quả cuối hoặc xóa chúng để tạo một báo cáo toàn PASS. [native-acceptance-final.json](../verification/SETTINGS-20261019/native-acceptance-final.json) tổng hợp kết quả cuối theo luồng.

## Giới hạn kiểm chứng

- Chưa thao tác thay đổi ứng dụng mở mặc định của hệ thống trong QA; nút chọn định dạng đã có nhưng không dùng để đổi liên kết tệp cá nhân.
- Finder extension đã build và ký cùng ứng dụng; chưa kiểm thử lại việc kích hoạt extension/Services bằng thao tác Finder trong đợt này.
- 38 lựa chọn được kiểm tra lưu/đọc và logic tự động; kiểm thử UI bao phủ các luồng chính và đủ nhóm, không tuyên bố đã thử thủ công mọi tổ hợp cấu hình.
- Dùng archive tổng hợp riêng cho đợt QA; không dùng hồ sơ nghiệp vụ thật để giải nén hoặc chỉnh sửa.
- Bản cài dành cho máy Apple Silicon, macOS 14 trở lên, ký **ad-hoc cục bộ**. Chưa có Developer ID/notarization để coi là bản phát hành công khai.

## Giữ trạng thái và đóng gói

Đã khôi phục chính xác toàn bộ **36 khóa** cài đặt gốc sau khi đóng phiên QA, chỉ bỏ các khóa do QA tạo thêm. Không thay đổi liên kết tệp mặc định trong kiểm thử. Đã đóng 3 tab tài liệu mẫu mở ở ứng dụng nhận, xác nhận không còn tab mẫu, giữ nguyên các tài liệu khác và ứng dụng nhận.

Bản build 8 được giữ tại:

```text
/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build9-20261019-082033.app
```

Bằng chứng: [preferences-restoration.json](../verification/SETTINGS-20261019/preferences-restoration.json), [native-cleanup.json](../verification/SETTINGS-20261019/native-cleanup.json), [release-validation.json](../verification/SETTINGS-20261019/release-validation.json). Không tạo commit hoặc push trong đợt này.

Gói bàn giao tại thư mục `build`:

- `ZipBrowser-1.1-build9-macOS.zip`: ứng dụng đã ký cục bộ; kiểm tra CRC, giải nén lại và đối chiếu byte/quyền/liên kết/chữ ký.
- `ZipBrowser-1.1-build9-source.zip`: mã nguồn hiện tại, tài liệu và bằng chứng; đối chiếu từng file với workspace, không chứa bản nguồn đánh giá `source-review`, Git nội bộ, dữ liệu build hoặc backup tùy chọn cá nhân.
- `ZipBrowser-1.1-build9-SHA256SUMS.txt`: SHA-256 của hai gói.

Kết quả đóng gói được ghi ở [handoff-results.json](../verification/SETTINGS-20261019/handoff-results.json). Các gói chỉ là bản bàn giao cục bộ, chưa tải lên dịch vụ bên ngoài.

## Ảnh giao diện thực tế

![Cài đặt tiếng Việt build 9](../verification/SETTINGS-20261019/settings-general-vi-final.jpg)

![Cài đặt tiếng Anh build 9](../verification/SETTINGS-20261019/settings-general-en.jpg)

Ảnh tiếng Anh chụp khi bản nháp đang chọn chuyển về Tiếng Việt, vì vậy nút Lưu & mở lại hiện hoạt động; phần menu và nội dung xung quanh vẫn ở tiếng Anh cho tới lần mở lại.
