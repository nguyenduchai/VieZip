# ZipBrowser 1.1 (build 3) — báo cáo triển khai và kiểm thử

Hoàn tất báo cáo ngày **11/10/2026**. Dữ liệu kiểm thử thu thập ngày 10–11/10/2026, lưu tại `docs/verification/CASEWORK-20261010/`.

**Đã triển khai sáu nhóm tính năng đã chốt, build Release và cài bản 1.1 (build 3) vào `/Applications/ZipBrowser.app`.** Kết quả cuối: **115/115 ca nghiệp vụ PASS**, **12/12 ca hồi quy PASS**, **6/6 kiểm tra dữ liệu độc lập PASS**. Kiểm thử giao diện ghi nhận **18 nhóm PASS, 2 nhóm SKIP** ở menu Finder trực tiếp. Không còn FAIL trong các bộ đã chạy; không suy rộng kết quả thành bảo đảm cho mọi archive hoặc mọi phiên bản macOS.

## Phần đã thực hiện

| Phạm vi | Kết quả trong bản 1.1 |
|---|---|
| Duyệt tài liệu | Giữ bố cục Duyệt nội dung, tab, Cột/Danh sách/Lưới, tìm tên tiếng Việt và xem trước. 7Z/TAR đọc danh mục trước bằng libarchive; không giải nén toàn bộ vào cache khi mở. |
| Bảo toàn nguồn | Loại bỏ lệnh thêm/xóa/đổi tên trực tiếp và tùy chọn đưa archive nguồn vào Thùng rác. App, kéo thả và QuickExtractor chỉ tạo đầu ra riêng; luôn giữ archive nhận được. |
| Giải nén | Dùng cùng ExtractionService; giữ mục ẩn/AppleDouble, cấu trúc, tên và thư mục rỗng. Hỏi/Giữ cả hai/Bỏ qua/Thay thế; kiểm tra dữ liệu trước khi thay tệp. Hủy/lỗi ghi đúng phần đã làm, lỗi và chưa xử lý. |
| Kiểm tra/hash | ZIP thường stream toàn bộ và so CRC32/dung lượng; ZIP mã hóa và các định dạng khác dùng libarchive. SHA-256 stream, đối chiếu, hủy và phát hiện nguồn thay đổi trong lúc băm. |
| Báo cáo | CSV/TXT UTF-8 cho toàn bộ, lựa chọn hoặc lần giải nén gần nhất; đường dẫn gốc, đích thực tế, ngày archive, trạng thái, lỗi, phiên bản, thời gian/múi giờ và hash khi được tính. Chỉ lưu tên mới. |
| Bàn giao | Tạo ZIP thường hoặc AES-256 mới, kiểm tra trước khi công bố; giữ nguồn đầu vào. AES cần 7zz/7z có sẵn bên ngoài. Không tự hạ xuống ZipCrypto. |

Không bổ sung editor, Undo/write-back, kho mật khẩu, cơ sở dữ liệu hồ sơ, OCR/AI, cloud, hàng đợi lâu dài, engine tạo định dạng khác hoặc hệ thống plugin mới.

## Môi trường và phương pháp

- Mã nền: commit `2b6efca`, nhánh `codex/content-browser`. Thay đổi của đợt này chưa commit/push.
- Máy kiểm thử: **Apple Silicon arm64, macOS 27.0.1 (26A434), Xcode 27.0**. Deployment target vẫn macOS 14; macOS 14 và Intel chưa chạy thực tế.
- Công cụ trên máy: **7-Zip 26.03**, `unar` 1.10.7 và `lsar`, libarchive hệ thống. Không cài thêm hoặc nhúng binary engine ngoài vào app.
- Fixture tự tạo có Unicode NFC/NFD, dấu phẩy/ngoặc kép/xuống dòng, ký tự wildcard, mục ẩn, AppleDouble, thư mục rỗng, ZIP64, lỗi CRC, ZIP cắt cụt, đường dẫn không an toàn, link và mục trùng. Ca lớn dùng tệp 64 MiB; không phải kiểm thử tải cỡ TB.
- Fixture RAR lấy từ test suite libarchive ở commit đã ghim `bfcf2a5bd241a4d4ccc814e16a618d188746cb88`; URL và SHA-256 nằm trong [fixture-provenance.json](../verification/CASEWORK-20261010/fixture-provenance.json). Không dùng nội dung hồ sơ người dùng làm fixture.
- Tester chạy cả dữ liệu hợp lệ, mật khẩu đúng/sai, hủy đang stream, lỗi engine, lỗi ghi tiêm có kiểm soát và nguồn đổi khi băm. Đối chiếu byte/hash bằng Python, shasum, libarchive và 7-Zip ngoài đường tạo tương ứng.
- Kiểm thử native UI bằng trạng thái Accessibility và ảnh hiển thị trực tiếp; [gui-results.json](../verification/CASEWORK-20261010/gui-results.json) là bản ghi quan sát tester, không phải một bộ XCTest UI tự chạy lại.

## Ma trận kết quả cuối

| Nhóm ca nghiệp vụ | Số ca | Kết quả |
|---|---:|---|
| SHA-256, đối chiếu, lỗi đọc, hủy, nguồn thay đổi (`H`) | 14 | PASS |
| Kiểm tra toàn vẹn, CRC, ZIP64, ZIP hỏng/cắt cụt (`V`) | 9 | PASS |
| Giải nén, trùng tên, thư mục, byte, hủy/lỗi và đường dẫn/link (`E`, `P`) | 27 | PASS |
| ZIP AES/ZipCrypto, mật khẩu đúng/sai/thiếu và Unicode (`A`) | 18 | PASS |
| RAR4/RAR5 thường/solid và từ chối link (`R`) | 4 | PASS |
| 7Z/TAR metadata không tạo cache giải nén toàn bộ (`L`) | 3 | PASS |
| Tạo ZIP thường/AES, bảo vệ đích, hủy/lỗi, thiếu engine (`C`) | 19 | PASS |
| CSV/TXT, tên đặc biệt, hash, tên đích và trạng thái (`M`) | 10 | PASS |
| Tiến trình ngoài: pipe lớn, hủy và UTF-8 argv (`T`) | 3 | PASS |
| Tìm tiếng Việt, ẩn thư mục cha, tổng dung lượng và nguồn (`U`) | 5 | PASS |
| Ngày giờ đọc/tạo/giải nén ZIP (`D`) | 3 | PASS |
| **Tổng nghiệp vụ** | **115** | **115 PASS / 0 FAIL** |

Kết quả từng ca: [casework-results.json](../verification/CASEWORK-20261010/casework-results.json); log cuối: [casework-final.log](../verification/CASEWORK-20261010/casework-final.log).

| Bộ kiểm tra khác | Kết quả | Bằng chứng |
|---|---|---|
| Hồi quy nền | 12/12 PASS | [regression-final.log](../verification/CASEWORK-20261010/regression-final.log) |
| Dữ liệu sinh từ UI, kiểm bằng công cụ độc lập | 6/6 PASS | [independent-gui-results.json](../verification/CASEWORK-20261010/independent-gui-results.json) |
| Nhóm kiểm thử giao diện | 18 PASS / 2 SKIP | [gui-results.json](../verification/CASEWORK-20261010/gui-results.json) |
| Release app và Finder extension | BUILD SUCCEEDED | [release-build-final.log](../verification/CASEWORK-20261010/release-build-final.log) |
| Ký ad hoc cục bộ, deep/strict verify | PASS | [signing.log](../verification/CASEWORK-20261010/signing.log) |
| Cài đặt và đối chiếu bundle với Release | PASS | [installation.json](../verification/CASEWORK-20261010/installation.json) |

Giao diện đã kiểm: bốn lệnh chính và chỉ đọc; các kiểu xem/tab; tìm `ghi chu` ra `Ghi chú.txt`; preview/Thông tin/Space; kiểm tra ZIP; hash khớp shasum và đối chiếu; xuất CSV/TXT; giải nén đầy đủ; báo cáo lần giải nén với hash từng tệp; xác nhận mật khẩu; tạo AES và kiểm tra thiếu/sai/đúng mật khẩu; Cài đặt; chạy bản đã cài. Byte đầu ra của GUI, tên thô trong ZIP, tệp ẩn và hash báo cáo được kiểm độc lập, không chỉ nhìn thông báo thành công.

## Lỗi đã phát hiện và sửa

| Phát hiện | Sửa và kiểm lại |
|---|---|
| ZIP native chưa đối chiếu CRC trả về, có thể công bố dữ liệu hỏng | So CRC/dung lượng trước commit; fixture CRC hỏng không thay tệp đích đã có. |
| Foundation chuẩn hóa UTF-8 argv, gây lệch tên/mật khẩu | POSIX spawn giữ byte argv; truyền mật khẩu tạo AES qua stdin; kiểm UTF-8 độc lập và tên wildcard/Unicode. |
| Liệt kê thư mục và libarchive có thể bỏ/ghép AppleDouble | Duyệt directory thô và tắt `mac-ext` đúng bằng nil; toàn bộ giải nén/đóng gói giữ `._metadata`. |
| Ngày DOS ZIP bị diễn giải lệch múi giờ | Đọc metadata hệ thống, chuyển đúng wall-clock khi ghi ZIP native; ba ca ngày giờ PASS. Độ phân giải DOS là 2 giây. |
| Tiến trình có output lớn có nguy cơ đầy pipe; hủy chậm | Drain stdout/stderr và quản lý kết thúc child process; ca output lớn và hủy PASS. |
| Lỗi giữa thao tác cần báo rõ phần chưa làm | Lưu kết quả từng mục, gồm Lỗi/Đã hủy/Chưa xử lý; fixture lỗi sau mục hoàn tất giữ báo cáo đúng. |
| Hash có thể đọc một nguồn đang thay đổi | Kiểm inode/device/size/mtime quanh lần đọc; nguồn đổi bị từ chối và yêu cầu tính lại. |
| Thư mục cha ẩn và tổng dung lượng cực lớn | Lọc cả tổ tiên ẩn; cộng bão hòa tránh overflow/crash. |
| Lỗi hash dùng tiền tố “Giải nén thất bại” | Tách lỗi nghiệp vụ đúng ngữ cảnh; kiểm lại trên bản đã cài. |

Một số lỗi thuộc **harness/công cụ đối chiếu**, không sửa thành lỗi của sản phẩm: fixture RAR4 có symlink nên giải nén toàn bộ phải bị từ chối; kiểm riêng lựa chọn an toàn và ca từ chối link. 7-Zip có thể đổi xuống dòng trong tên khi giải nén, nên so tên ZIP thô riêng và toàn bộ multiset hash byte đầu ra. Trước đó 7-Zip đọc một fixture RAR cho đầu ra không phù hợp; đối chiếu RAR của `unar` chuyển sang libarchive độc lập. Kết quả cuối giữ nguyên tiêu chí an toàn thay vì nới để test xanh.

## Giới hạn và ca chưa kiểm chứng

| Mục | Trạng thái và phạm vi |
|---|---|
| Menu Finder Sync và Finder Service trực tiếp | **SKIP UI**. Extension 1.1 build/đăng ký/bật đã xác nhận; backend QuickExtractor PASS. Công cụ UI dừng khi Finder bị thay đổi bởi thao tác trên máy, chưa có bằng chứng hoàn tất từ menu. |
| Hết dung lượng thật, ổ ngoài/network/FAT | **CHƯA KIỂM CHỨNG thực tế**. Đã PASS lỗi disk-full tiêm có kiểm soát; không làm đầy ổ đĩa của người dùng. |
| macOS 14, Intel, tải cỡ TB và hàng triệu mục | **CHƯA KIỂM CHỨNG**; không suy từ deployment target/build hoặc tệp 64 MiB. |
| RAR mã hóa, 7Z mã hóa/header và archive nhiều volume | **CHƯA KIỂM CHỨNG đầy đủ**; không quảng bá từ phần mở rộng. Tạo nhiều volume/repair nằm ngoài phạm vi. |
| TAR kiểm tra toàn vẹn | PASS cấu trúc/header/engine và dung lượng trên fixture; TAR không có CRC nội dung từng tệp như ZIP. |
| AES tạo mới | Cần 7zz/7z; engine giới hạn **1–99 ký tự ASCII in được**. Dấu tiếng Việt/emoji khi tạo mới bị báo lỗi rõ ràng. Đọc ZIP AES nhận được đã kiểm bằng fixture; không suy ra mọi biến thể ZIP mã hóa. |
| Mật khẩu và thao tác kiểm tra | Sau nhập mật khẩu, metadata có thể liệt kê mà chưa chứng minh mật khẩu đúng. Bấm lại Kiểm tra/giải nén để thực hiện đọc nội dung; sai mật khẩu bị báo ở bước đó. |
| Phân phối công khai | Chỉ ký ad hoc dùng cục bộ; chưa Developer ID/notarization và chưa có kiểm chứng public release. |

Giới hạn tạo mật khẩu được xác nhận trong engine và [mã nguồn 7-Zip ZIP handler](https://github.com/ip7z/7zip/blob/main/CPP/7zip/Archive/Zip/ZipHandlerOut.cpp), [WzAes.h](https://github.com/ip7z/7zip/blob/main/CPP/7zip/Crypto/WzAes.h). Ứng dụng không hạ mức mã hóa để lách giới hạn này.

Chỉ đọc trong ZipBrowser ngăn lệnh sửa nguồn của app; không khóa nguồn trước phần mềm khác. SHA-256 đối chiếu byte, không tự chứng minh nguồn gốc/thời điểm tiếp nhận hay thay thế hệ thống chuỗi bảo quản chứng cứ.

## Cài đặt, kích thước và bàn giao

- Bản đang cài: `/Applications/ZipBrowser.app`, **1.1 (build 3)**. Bundle khớp byte với bản Release đã ký.
- Dự phòng trước cập nhật: `/Users/admin/Library/Application Support/ZipBrowser/Backups/ZipBrowser-before-build3-20261010-131718.app`.
- Tổng byte các tệp trong bundle: **5.053.424 byte**, từ **4.570.432 byte**, tăng **482.992 byte (10,57%)**. Không nhúng 7-Zip/unar, không thêm framework bên ngoài hoặc database.
- Đã khôi phục preferences có sẵn sau kiểm thử, tránh để fixture trở thành phiên làm việc của người dùng.
- Gói app Apple Silicon (arm64): `build/ZipBrowser-1.1-build3-macOS.zip`. Gói nguồn: `build/ZipBrowser-NghiepVu-source.zip`. Kiểm CRC/byte ở [handoff-results.json](../verification/CASEWORK-20261010/handoff-results.json); SHA-256 hai gói nằm riêng trong `build/ZipBrowser-1.1-SHA256SUMS.txt`, tránh vòng tự tham chiếu hash bên trong gói nguồn.
- Không commit/push trong đợt này; bản nguồn gốc `source-review` giữ nguyên và không đưa vào gói bàn giao.

Chạy lại kiểm thử:

```sh
./scripts/check.sh
./scripts/test-casework.sh
```

`scripts/verify-casework-gui.py` kiểm lại các artifact GUI đã tạo trong `build/casework-gui`; script này không tự điều khiển giao diện và cần có artifact đó. Các lần test đầu chưa PASS được giữ trong evidence để theo dõi debug; trạng thái nghiệm thu căn cứ vào log/JSON cuối đã nêu.
