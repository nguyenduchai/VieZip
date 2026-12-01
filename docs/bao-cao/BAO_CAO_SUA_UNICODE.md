# Báo cáo sửa tên Unicode trong ZIP — 1.1 build 5

Ngày kiểm tra: 11/10/2026. Bản Release **1.1 (build 5)** đã build, ký cục bộ và cài tại `/Applications/ZipBrowser.app`. Lỗi tên tiếng Việt trong ảnh người dùng gửi đã được tái hiện bằng metadata của hai ZIP và sửa trong bộ đọc tên. Kiểm tra giao diện bản cài xác nhận tên thư mục, tệp và thanh đường dẫn hiển thị đúng.

## Nguyên nhân và thay đổi

Hai ZIP đã báo lỗi có **24 và 76 mục**, tổng cộng **100 tên** lưu bằng UTF-8 nhưng không đặt cờ UTF-8 trong ZIP. Các dấu tiếng Việt ở dạng tổ hợp NFD. Bộ đọc trước đây chọn bảng mã DOS CP437 khi thiếu cờ, tạo ra chuỗi ký tự sai như trong ảnh. Tên ZIP bên ngoài do hệ thống tệp cung cấp nên vẫn đúng. Lỗi nằm ở giải mã tên, không phải font chữ.

`Entry.path` hiện dùng cùng một bộ giải mã cho danh mục, tra cứu tệp, xem trước và giải nén. Bộ giải mã đọc trường Unicode Path `0x7075` ở cả central directory và local header; chỉ dùng trường có phiên bản 1, CRC tên gốc khớp và tên UTF-8 hợp lệ. Các điều kiện phiên bản/CRC dựa trên [đặc tả ZIP của PKWARE](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT).

Nếu không có trường Unicode hợp lệ, tên khai báo UTF-8 được đọc theo UTF-8. Khi thiếu cờ mã chữ, ứng dụng thử UTF-8 hợp lệ trước và dùng CP437 nếu byte không phải UTF-8. Giữ nguyên byte biểu diễn tên Unicode sau giải mã, gồm NFC/NFD, để tránh làm lệch tra cứu. Scanner trạng thái mã hóa trong danh mục ZIP dùng cùng bộ giải mã. Trường bổ sung thiếu byte/độ dài không hợp lệ được bỏ qua an toàn; tên khai báo UTF-8 nhưng không hợp lệ bị báo lỗi rõ ràng thay vì âm thầm bỏ mục.

Không thêm engine hoặc thư viện vào ứng dụng. Không đổi tên hoặc ghi lại ZIP nguồn. Các chức năng đã chốt và mở tệp khác trong tab khác được giữ.

## Kết quả kiểm thử

| Bộ kiểm tra chạy trên mã build 5 | Kết quả | Bằng chứng |
|---|---:|---|
| Unicode và hai ZIP báo lỗi | **26/26 PASS** | `docs/verification/UNICODE-20261011/unicode-results.json` |
| Nghiệp vụ, engine, giải nén và bảo vệ nguồn | **115/115 PASS** | `docs/verification/UNICODE-20261011/casework/casework-results.json` |
| Hồi quy duyệt, điều hướng và giải nén | **12/12 PASS** | `docs/verification/UNICODE-20261011/regression.log` |
| Mở trực tiếp, tab riêng, chống trùng và khôi phục phiên | **15/15 PASS** | `docs/verification/UNICODE-20261011/direct-open-results.json` |
| Giao diện native trên bản đã cài | **7/7 PASS** | `docs/verification/UNICODE-20261011/gui-results.json` |

Tổng **168/168 kiểm tra tự động PASS**, cộng **7 kiểm tra giao diện PASS**. Đây là số ca cụ thể trong các bộ đã chạy, không suy rộng thành mọi ZIP hoặc mọi bảng mã.

Các fixture Unicode kiểm tra UTF-8 NFC/NFD có/thiếu cờ; CP437; tên trộn nhiều cách mã hóa; Unicode Path ở một hoặc cả hai header; CRC sai, phiên bản sai, tên trống, UTF-8 sai, trường ngắn hoặc bị cắt; trường lỗi đứng trước trường hợp lệ; và đường dẫn không an toàn trong trường Unicode. Mỗi fixture tên hợp lệ kiểm tra độc lập tên, tra cứu, giải nén chọn mục/toàn bộ, byte nội dung và hash nguồn. Tìm tên tiếng Việt không dấu và xuất CSV/TXT giữ đúng tên cũng PASS.

Fixture `encrypted-filename-metadata.zip` chỉ dùng kiểm tra scanner tên và bit mã hóa, không chứa payload mã hóa thật. Kiểm tra giải mã AES/ZipCrypto thật thuộc 115 ca nghiệp vụ đã chạy lại; không dùng fixture metadata để tuyên bố giải mã thành công.

Giao diện đã kiểm tra:

- ZIP trong ảnh: tên thư mục/tệp bên trong và thanh đường dẫn đúng ở chế độ Cột.
- ZIP thử tiếng Việt NFD thiếu cờ: tên đúng ở Cột, Danh sách, cây thư mục và Lưới.
- Gõ `quyet dinh kiem tra` trả đúng một tệp `Quyết định kiểm tra.txt`.
- Chọn tệp thử: tên xem trước đúng, nội dung `Unicode fixture payload` hiển thị.
- Kết thúc phiên thử và khôi phục danh sách tab, tệp gần đây cùng trạng thái hộp mở tệp.

Không mở nội dung tài liệu nghiệp vụ để thử xem trước. Không đưa ZIP người dùng, đường dẫn hồ sơ hoặc ảnh chụp có tên hồ sơ thật vào gói bàn giao.

## Bảo toàn nguồn, build và cài đặt

100/100 tên trong hai ZIP báo lỗi đã đối chiếu đúng với byte UTF-8 gốc. SHA-256 của cả hai archive **không đổi** sau kiểm tra và thao tác giao diện; bằng chứng tổng hợp tại `source-preservation.json`, không chứa tên tài liệu hoặc đường dẫn riêng tư.

Release build **PASS**. Ký cục bộ ứng dụng và Finder Sync; `codesign --verify --deep --strict` **PASS**. Bundle cài tại `/Applications` khớp byte, quyền tệp và symlink với bundle Release. Bản trước được giữ tại:

`/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build5-20261011-185349.app`

Bằng chứng build/cài đặt: `release-build.log`, `signing.log`, `installation.json`. Gói ứng dụng và gói nguồn có kiểm tra CRC, đối chiếu byte, cùng kiểm tra chữ ký sau bung gói; kết quả được ghi trong `handoff-results.json` sau khi đóng gói. SHA-256 của hai ZIP bàn giao nằm trong tệp companion bên ngoài gói nguồn.

## Giới hạn còn lại

UTF-8 trước/CP437 sau khi thiếu cờ là quy tắc tương thích để xử lý tình huống thực tế này. Byte CP437 hiếm khi tình cờ cũng tạo thành UTF-8 hợp lệ có thể gây mơ hồ; chưa bổ sung chọn bảng mã thủ công hoặc bảo đảm cho CP1258, Shift-JIS và mọi bảng mã cũ. Không tự sửa tên đã bị mã hóa sai ngay từ phần mềm tạo ZIP.

Bản ứng dụng là arm64, ký cục bộ để dùng trên máy phát triển; chưa có Developer ID/notarization cho phân phối công khai. Các giới hạn định dạng/mật khẩu đã nêu trong hướng dẫn và báo cáo nghiệp vụ trước vẫn áp dụng.

## Chạy lại kiểm tra

```sh
./scripts/test-unicode.sh
./scripts/check.sh
./scripts/test-direct-open.sh
CASEWORK_EVIDENCE_DIR="$PWD/docs/verification/UNICODE-20261011/casework" ./scripts/test-casework.sh
```

`test-unicode.sh` chạy 24 ca fixture độc lập khi không có dữ liệu riêng tư. Hai ca bổ sung trong lần kiểm tra này nhận metadata cục bộ đã lưu ngoài dự án, chỉ đọc tên/hash của hai ZIP báo lỗi. Dữ liệu đó không được đóng gói. Fixture tổng hợp được tạo bằng `make-unicode-fixtures.py`; không cần hồ sơ thật để tái hiện lỗi NFD thiếu cờ.
