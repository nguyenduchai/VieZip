# ZipBrowser 1.1 — build 10: Thanh bên tinh gọn

Ngày bàn giao: **21/10/2026**. Bằng chứng build và kiểm thử của đợt triển khai được lưu tại `docs/verification/REFINED-20261020/`.

## Kết quả

Đã triển khai phương án **Thanh bên tinh gọn** vào ứng dụng native, bổ sung đủ **6 lựa chọn mới**, hoàn thiện giao diện **Tiếng Việt / English / Theo hệ thống** và cài build **1.1 (10)** tại `/Applications/ZipBrowser.app`.

Kết quả tự động cuối: **439/439 ca PASS, 0 FAIL**. Kiểm thử giao diện thật xác nhận đủ 44 điều khiển ở cả hai ngôn ngữ, tìm cài đặt, Lưu/Hủy, đổi ngôn ngữ, xác nhận mở script, đóng nhiều tab, cảnh báo giải nén và giới hạn khôi phục phiên. **Banner thông báo macOS còn SKIP** do quyền thông báo chưa được cấp; điều kiện bật/tắt và ứng dụng ở trước/nền đã PASS trong kiểm thử tự động.

## Giao diện đã triển khai

- Thanh bên chia thành **Sử dụng / Tác vụ / Hệ thống**, giữ 7 nhóm chức năng đã chốt.
- Mỗi nhóm có mô tả ngắn; lựa chọn được chia thành các cụm có tiêu đề, đường phân cách và cột điều khiển thẳng hàng.
- Ngôn ngữ có vị trí riêng ở đầu nhóm Chung. Đổi ngôn ngữ dùng **Lưu & mở lại**, đồng bộ trình duyệt, menu và hộp thoại.
- Ô **Tìm trong cài đặt…** tìm theo tên, mô tả, nhóm và lựa chọn bằng Việt/Anh; hỗ trợ tiếng Việt không dấu. Chọn kết quả chuyển đúng nhóm, mở Nâng cao khi cần và cuộn đến lựa chọn.
- Lựa chọn ít dùng nằm trong **Nâng cao**; 6 lựa chọn bổ sung có nhãn **Mới**. Các điều khiển phụ thuộc được vô hiệu hóa khi lựa chọn cha tắt.
- Giữ bản nháp, Lưu/Hủy và khôi phục nhóm/toàn bộ. Khôi phục bị vô hiệu trong lúc đang xem kết quả tìm kiếm để tránh đặt lại nhầm nhóm.

| Nhóm | Lựa chọn lưu được |
|---|---:|
| Chung | 6 |
| Duyệt tệp & tab | 5 |
| Giao diện | 7 |
| Tìm kiếm & xem trước | 9 |
| Giải nén | 7 |
| Báo cáo | 6 |
| Lưu trữ & công cụ | 4 |
| **Tổng** | **44** |

Các nút đặt ứng dụng mặc định, chọn công cụ, dọn cache và cấp quyền thông báo là thao tác phụ, không được cộng thêm vào số 44.

## Sáu lựa chọn mới và hành vi thực tế

| Lựa chọn | Hành vi |
|---|---|
| Số tab khôi phục tối đa | 5/10/20; chỉ áp dụng khi khởi động thường và bật khôi phục phiên. Bỏ đường dẫn thiếu, thư mục và mục trùng trước khi tính giới hạn. Mở trực tiếp từ Finder và mở lại để đổi ngôn ngữ không bị cắt theo giới hạn này. |
| Ghi lịch sử mở tệp | Tắt để ngừng ghi thêm hoặc đưa tệp vừa mở lên đầu danh sách. Giữ lịch sử cũ; khôi phục phiên được quản lý riêng. |
| Hỏi khi đóng nhiều tab | Xác nhận khi đóng từ 3 tab khác cùng lúc hoặc thoát ứng dụng có từ 3 archive mở. Hủy không thay đổi tab hay phiên đã lưu. Đổi ngôn ngữ dùng luồng mở lại riêng, không hỏi đóng tab lần nữa. |
| Hỏi trước khi mở tệp chạy | Kiểm tra phần mở rộng ứng dụng/script phổ biến và một số chữ ký tệp thực thi thường gặp trước khi chuyển bản tạm cho ứng dụng mặc định hoặc ứng dụng được chọn. Hủy dừng thao tác mở. Không chạy script trong QA. |
| Cảnh báo giải nén lớn | Trên 1/5/10 GB hoặc Tắt. Hộp giải nén tính tổng dung lượng khai báo của đúng phạm vi đã chọn, bỏ phần dung lượng thư mục và tránh tràn số. Hỏi trước khi gửi công việc giải nén. |
| Báo khi giải nén xong | Dùng thông báo macOS khi tùy chọn đã lưu đang bật, macOS cho phép và ZipBrowser không ở trước tại thời điểm hoàn tất. Không đưa tên hồ sơ hoặc đường dẫn vào banner. |

Để dùng banner, vào **Cài đặt → Giải nén → Nâng cao → Cho phép thông báo…** nếu macOS chưa cấp quyền. Tùy chọn này không tự mở hộp xin quyền trong lúc giải nén. Kiểm tra tệp chạy là xác nhận thao tác, không phải bộ quét mã độc. Cảnh báo dung lượng dựa trên metadata, không phải giới hạn cứng cho engine hoặc đo hiệu năng archive lớn.

## Kiểm thử tự động

| Bộ | PASS | FAIL |
|---|---:|---:|
| Cài đặt và tích hợp | 176 | 0 |
| Hồi quy nền tảng | 12 | 0 |
| Menu | 27 | 0 |
| Tab gọn | 54 | 0 |
| Mở trực tiếp | 15 | 0 |
| Nghiệp vụ và giải nén | 115 | 0 |
| Unicode | 24 | 0 |
| Tối ưu mở tệp | 16 | 0 |
| **Tổng** | **439** | **0** |

Bộ Cài đặt tăng từ 127 lên 176 ca: lưu/đọc đủ giá trị của 44 lựa chọn, giới hạn/di chuyển thiết lập cũ, bản nháp và khôi phục, lịch sử bật/tắt, khôi phục sau lọc/trùng, mở Finder không bị giới hạn, Hủy/đồng ý đóng tab, nhận diện script/tệp thực thi, ngưỡng dung lượng/biên/tràn số/phạm vi chọn, thông báo trước/nền/tắt và tìm cài đặt Việt/Anh.

Các bộ hồi quy chạy với mã core cuối. Sau đó chỉ chỉnh UI trong `SettingsView.swift`: mã nhận diện trợ năng và việc ẩn mục Nâng cao rỗng. Đã build Release lại, kiểm tra từng điều khiển trong cả hai ngôn ngữ và kiểm tra lại ba nhóm được thu gọn. Bằng chứng: [automated-summary.json](../verification/REFINED-20261020/automated-summary.json), [settings-results.json](../verification/REFINED-20261020/settings-results.json), [source-freeze-note.json](../verification/REFINED-20261020/source-freeze-note.json).

Kiểm tra bản dịch đạt **482 khóa mỗi ngôn ngữ**, đối chiếu **247 khóa UI do trình biên dịch trích xuất**, không thiếu khóa hoặc lệch tham số định dạng. Các trường và nhóm tạo động cũng được kiểm tra bằng cây giao diện native Việt/Anh. Bằng chứng: [localization-results.json](../verification/REFINED-20261020/localization-results.json).

## Kiểm thử trên ứng dụng thật

| Luồng | Kết quả cuối | Bằng chứng |
|---|---|---|
| 7 nhóm, đủ 44 điều khiển riêng ở Việt/Anh | PASS | `category-*-vi-final.ax.txt`, `category-*-en.ax.txt` |
| Tìm không dấu và tìm tiếng Anh | PASS | `search-unaccented.ax.txt`, `search-english.ax.txt` |
| Sửa lựa chọn mới rồi Hủy | PASS | Giá trị cũ được giữ khi mở lại Cài đặt |
| Việt → Anh → Việt, menu và trình duyệt | PASS | `language-relaunch-nine-tabs.ax.txt` và ảnh thực tế |
| Xác nhận mở script và Hủy | PASS | `executable-confirmation-en.ax.txt` |
| Đóng 3 tab khác: Hủy/đồng ý | PASS | `close-three-tabs-confirmation.ax.txt`; Hủy giữ đủ 4 tab, đồng ý giữ tab đang dùng |
| Thoát khi mở nhiều tab: Hủy | PASS | `quit-many-confirmation.ax.txt`; giữ đủ 9 tab |
| Cảnh báo dung lượng lớn trước ghi dữ liệu | PASS | `large-extraction-confirmation.ax.txt`; Hủy không tạo thư mục đầu ra |
| Giải nén dưới ngưỡng | PASS | 85 mục hoàn tất, 0 bỏ qua; 83 tệp so sánh byte độc lập |
| Đổi ngôn ngữ với giới hạn khôi phục 5 | PASS | Giữ đủ 9 tab đang mở khi đổi ngôn ngữ |
| Khởi động thường với giới hạn 5 | PASS | `startup-restore-five-tabs.ax.txt`; đúng 5 tab được mở |
| Lịch sử tắt, bảo vệ nguồn | PASS | Giữ thứ tự/số mục lịch sử, 9 SHA-256 nguồn không đổi |
| Tùy chọn và nút xin quyền thông báo | PASS | `notification-permission-state.ax.txt` |
| Banner thông báo macOS thực tế | **SKIP** | Quyền đang chưa được cấp; giữ nguyên quyền hệ thống trong QA |

Fixture cảnh báo chỉ khai báo dung lượng lớn bằng metadata có kiểm soát. Đã Hủy trước khi giải nén; không tạo dữ liệu 1 GB và không dùng ca này để tuyên bố hỗ trợ/hiệu năng archive thực dung lượng lớn.

Kết quả đối chiếu độc lập: **83/83 tệp đầu ra khớp byte**, gồm tên tiếng Việt và script được lưu như dữ liệu; **9/9 archive mẫu giữ nguyên SHA-256**; Hủy cảnh báo không tạo thư mục kết quả. Bằng chứng: [native-filesystem-validation.json](../verification/REFINED-20261020/native-filesystem-validation.json), [qa-source-sha256.json](../verification/REFINED-20261020/qa-source-sha256.json).

## Debug và giới hạn kiểm chứng

- Lần build đầu phát hiện hai điểm gọi hộp thoại chưa ràng buộc MainActor. Đã ràng buộc thao tác mở tệp/đóng nhiều tab vào MainActor và chuyển phản hồi lỗi mở tệp về đúng luồng; bản Release cuối không còn cảnh báo Swift về phần bắt giữ model này.
- Kiểm tra native phát hiện mã trợ năng đặt trên cả nhóm Nâng cao ghi đè mã điều khiển con. Đã bỏ mã ở nhóm và xác nhận lại đủ **44 điều khiển riêng** ở Việt/Anh. Dòng FAIL ban đầu vẫn được giữ trong [native-observations.json](../verification/REFINED-20261020/native-observations.json), kết quả sau sửa nằm trong [native-acceptance-final.json](../verification/REFINED-20261020/native-acceptance-final.json).
- Rà soát cuối phát hiện ba nhóm Duyệt tệp & tab, Giao diện và Báo cáo vẫn có dòng Nâng cao rỗng. Đã chỉ hiện mục này khi có nội dung và kiểm tra lại cả Việt/Anh.
- Không thay đổi liên kết tệp mặc định hoặc quyền thông báo macOS trong QA. Finder extension đã build và ký cùng ứng dụng; chưa kiểm thử lại thao tác kích hoạt extension/Services trong Finder ở đợt này.
- Toàn bộ lựa chọn có kiểm thử lưu/đọc và logic tự động. Native bao phủ các luồng chính, không tuyên bố đã thử thủ công mọi tổ hợp 44 lựa chọn hoặc đã kiểm thử đầy đủ mọi định dạng archive trên giao diện.

## Bản cài, trạng thái và gói bàn giao

Bản cài khớp Release theo byte, quyền thực thi và liên kết; kiểm tra chữ ký `deep/strict` đạt. Dành cho **Apple Silicon, macOS 14 trở lên**, ký **ad-hoc cục bộ**, chưa có Developer ID/notarization cho phân phối công khai.

Tổng file trong bundle tăng từ **5.963.984** lên **6.303.684 byte**, tăng **339.700 byte**, khoảng **0,32 MiB**. Không thêm engine giải nén, cơ sở dữ liệu hay dịch vụ mạng. Đây là dung lượng file trong bundle, không phải RAM.

Sau QA đã đóng phiên mẫu và khôi phục chính xác **66 khóa cài đặt gốc**, chỉ loại bỏ khóa do QA tạo thêm. Bản build 9 được giữ tại:

```text
/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build10-20261020-224751.app
```

Bằng chứng: [preferences-restoration.json](../verification/REFINED-20261020/preferences-restoration.json), [release-validation.json](../verification/REFINED-20261020/release-validation.json), [installation.json](../verification/REFINED-20261020/installation.json). Giữ các thay đổi có sẵn trong workspace; không tạo commit hoặc push.

Gói bàn giao cục bộ:

- `build/ZipBrowser-1.1-build10-macOS.zip`: ứng dụng đã ký cục bộ; kiểm CRC, giải nén lại, đối chiếu byte/quyền/liên kết và chữ ký.
- `build/ZipBrowser-1.1-build10-source.zip`: mã nguồn, hướng dẫn và bằng chứng hiện tại; đối chiếu từng file với workspace. Loại trừ `.git`, `build`, `source-review`, `xcuserdata`, đầu ra giải nén sinh tự động và backup tùy chọn cá nhân.
- `build/ZipBrowser-1.1-build10-SHA256SUMS.txt`: hash hai gói, đặt ngoài gói nguồn để tránh tham chiếu vòng.

Kết quả cuối của gói bàn giao: [handoff-results.json](../verification/REFINED-20261020/handoff-results.json).

## Ảnh giao diện thực tế

![Cài đặt tiếng Việt](../verification/REFINED-20261020/settings-vi-final.jpg)

![Cài đặt tiếng Anh](../verification/REFINED-20261020/settings-en-final.jpg)
