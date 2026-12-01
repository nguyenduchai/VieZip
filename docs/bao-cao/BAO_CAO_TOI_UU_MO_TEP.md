# Báo cáo tối ưu mở tệp — ZipBrowser 1.1 build 6

Ngày: 12/10/2026. Bản Release **1.1 (build 6)** đã được cài tại `/Applications/ZipBrowser.app`, giữ bản trước trong thư mục `Library/Application Support/ZipBrowser/Backups`. Tối ưu tập trung vào thời gian đọc danh mục và chuẩn bị duyệt archive, đặc biệt ZIP có nhiều thư mục và việc mở lại nguồn chưa đổi trong cùng phiên.

## Kết quả đo trước/sau

Đo trên cùng máy bằng Swift core tối ưu `swiftc -O`, ba lần cho mỗi fixture và mỗi phiên bản; bảng dùng trung vị. “Lần đầu” ở đây là xóa cache metadata của ứng dụng, không xóa cache đĩa của macOS. Thời gian tính tới khi model đã có danh mục/chỉ mục để duyệt, **không gồm khởi động tiến trình hoặc dựng cửa sổ SwiftUI**. Các số mili giây khi mở lại là thời gian xử lý dữ liệu, không phải cam kết toàn bộ cửa sổ hiện ra trong 2 ms.

| Fixture tổng hợp | Trước tối ưu | Sau tối ưu | Thay đổi |
|---|---:|---:|---:|
| ZIP 4.000 tệp trong 4.000 thư mục — lần đầu | 6.503,69 ms | 553,17 ms | Giảm **91,49%**, khoảng **11,8 lần** |
| ZIP 4.000 tệp trong 4.000 thư mục — mở lại trong cache | 6.125,42 ms | 2,10 ms | Dùng lại snapshot đã chuẩn bị |
| ZIP 20.000 tệp trong 200 thư mục — lần đầu | 1.205,14 ms | 1.094,69 ms | Giảm **9,17%** |
| ZIP 20.000 tệp trong 200 thư mục — mở lại trong cache | 609,31 ms | 2,12 ms | Dùng lại snapshot đã chuẩn bị |
| ZIP nhỏ 100 tệp — lần đầu | 10,09 ms | 10,11 ms | Tương đương trong độ phân giải phép đo |

Cây sidebar 4.000 thư mục trước đây tốn khoảng 5.962,75 ms mỗi lần lấy lại; hiện đọc cây đã chuẩn bị sẵn. Tick MainActor trong lúc mở fixture này trước đây có khoảng trống tối đa theo trung vị 6.395,28 ms, sau tối ưu khoảng 10,13 ms. Với fixture 20.000 tệp, khoảng trống tương ứng giảm từ 568,84 ms xuống 10,16 ms. Tick đo ở core, không đo tốc độ vẽ/scroll thực tế.

Phép đo chờ model dùng nhịp 8 ms cho mở mới và 1 ms cho mở lại. Không diễn giải giá trị dưới một mili giây thành tốc độ tuyệt đối. ZIP nhỏ không được tuyên bố nhanh hơn khi chênh lệch nằm trong sai số này.

Bằng chứng: `docs/verification/PERFORMANCE-20261012/before.json`, `after.json`, `comparison.json`; log từng lần và hash các fixture/binary benchmark được giữ để kiểm tra lại.

## Thay đổi chính

- Liệt kê, chuẩn hóa tên, dựng chỉ mục, thống kê và cây thư mục ở nền. MainActor chỉ nhận snapshot đã hoàn tất.
- Thay việc tìm từng thư mục trong mảng bằng map cha/con và tập đường dẫn; lưu sẵn cây đầy đủ và cây ẩn các mục ẩn. Lấy lại cây sidebar không dựng lại toàn bộ cây.
- Dùng lại cả danh mục lẫn chỉ mục trong cache. Các snapshot chia sẻ bằng copy-on-write; cache tối đa 5 archive và tổng 100.000 mục/thư mục, không giữ payload hay mật khẩu.
- Fingerprint gồm path chuẩn, device/inode, dung lượng, mtime và ctime. Nhận ra nguồn được sửa hoặc thay thế bên ngoài, gồm tình huống giữ nguyên mtime/độ dài. Chỉ đưa snapshot vào cache khi fingerprint ổn định suốt quá trình đọc.
- ZIP chỉ quét trạng thái mã hóa một lần khi liệt kê, chỉ đọc/giải mã tên những mục có bit mã hóa trong scanner đó.
- Đọc vùng footer ZIP một lần để tìm EOCD trong RAM, thay việc seek/read từng byte comment. Kiểm tra chiều dài comment để tránh nhận nhầm signature nằm trong comment.
- Lần mở mới thay thế lần cũ sẽ hủy chuẩn bị chỉ mục cũ; kết quả cũ không được ghi lên tệp đang được yêu cầu mới.

Bộ đọc ngày giờ, Unicode, metadata, checksum và giải nén được giữ. Nguồn nhận được vẫn chỉ đọc. Snapshot/chỉ mục dùng chung được khai báo trong `ArchiveEntry.swift` để cả ứng dụng và Finder Sync build được với tập nguồn của từng target.

## Kiểm thử

| Bộ kiểm tra | Kết quả | Bằng chứng trong `PERFORMANCE-20261012` |
|---|---:|---|
| Tối ưu mở, cache, thay đổi nguồn, hủy, giới hạn cache và footer | **16/16 PASS** | `open-results.json`, `open.log` |
| Unicode, tên sau giải nén và hai ZIP từng báo lỗi | **26/26 PASS** | `unicode/unicode-results.json`, `unicode.log` |
| Nghiệp vụ, engine, giải nén, lỗi và bảo vệ nguồn | **115/115 PASS** | `casework/casework-results.json`, `casework.log` |
| Hồi quy duyệt và điều hướng | **12/12 PASS** | `regression.log` |
| Mở trực tiếp, tab riêng và khôi phục phiên | **15/15 PASS** | `direct-open-results.json`, `direct-open.log` |

Tổng **184/184 ca tự động PASS**. Bộ mới kiểm tra cả thư mục rỗng lồng nhau chỉ có entry ở cấp sâu, tên tiếng Việt NFD, mục nằm dưới thư mục ẩn, tìm không dấu, alias symlink, thay payload cùng độ dài rồi khôi phục mtime, fingerprint không khớp, refresh, hủy chuẩn bị, mở liên tiếp, MainActor với 20.000 entry, ngân sách cache, LRU, comment ZIP tối đa có signature giả và comment bị cắt.

Kiểm thử native trên bản đã cài có **9 ca chức năng PASS**:

- Mở lại phiên hiện có, tên thư mục Unicode đúng.
- Mở ZIP 20.000 tệp/200 thư mục trong tab riêng và kiểm tra số lượng.
- Chuyển sang Danh sách/cây thư mục của ZIP này.
- Tìm `tai lieu 19999` khớp đúng một tệp `Tài liệu 19999.txt`.
- Xem trước tệp tổng hợp hiển thị đúng tên và `Open fixture 19999`.
- Mở ZIP 4.000 tệp/4.000 thư mục ở tab khác, kiểm tra số lượng.
- Danh sách 4.000 thư mục hiển thị đúng qua screenshot; chuyển tab thành công.
- Chuyển về tab trước giữ truy vấn, lựa chọn và nội dung xem trước.
- Đóng phiên thử và khôi phục các giá trị phiên/hộp mở tệp do test thay đổi.

Một phép kiểm tra bổ sung **PARTIAL**: công cụ `cua_repl` hết thời gian chờ khi lấy toàn bộ cây accessibility của Danh sách 4.000 thư mục. Ảnh hiển thị sau đó xác nhận danh sách đã vẽ và thao tác chuyển tab hoạt động. Không dùng độ trễ của công cụ này làm số đo thời gian mở ứng dụng, và không tuyên bố đã kiểm tra mọi hàng qua accessibility. Chi tiết tại `gui-results.json`.

Hai ZIP từng báo lỗi Unicode tiếp tục đối chiếu đúng **24 + 76 tên**; hash nguồn không đổi. `source-preservation.json` chỉ ghi kết quả tổng hợp. Không đưa tên hồ sơ, đường dẫn nguồn riêng tư hoặc ảnh có hồ sơ thật vào gói bàn giao; thử xem trước bằng văn bản tổng hợp.

## Build, cài và bàn giao

Release build **PASS** cho ứng dụng và Finder Sync. Ký cục bộ; kiểm tra `codesign --verify --deep --strict` **PASS**. Bundle cài trong `/Applications` khớp toàn bộ byte, quyền tệp và symlink với bản Release. Bản trước được giữ, đường dẫn đầy đủ nằm trong `installation.json`.

Gói ứng dụng và mã nguồn build 6 được kiểm tra CRC, byte nguồn, byte/quyền bundle và chữ ký sau khi bung gói. Bằng chứng tại `handoff-results.json`; SHA-256 nằm trong `build/ZipBrowser-1.1-build6-SHA256SUMS.txt` ngoài gói nguồn để tránh checksum tự tham chiếu.

## Phạm vi và giới hạn

Kết quả hiệu năng áp dụng cho các fixture, máy và điều kiện đã đo. RAR/7Z/TAR dùng cùng phần chuẩn bị model/cây/cache mới; phép so sánh số mili giây chỉ thực hiện trên ZIP. Nguồn ở ổ mạng/iCloud chưa tải, archive rất lớn hoặc phương pháp nén khác chưa có số đo tương ứng. Mở tài liệu bằng Word/PDF hoặc ứng dụng khác còn phụ thuộc thời gian giải nén payload và khởi động ứng dụng đó.

Cache nằm trong RAM và mất khi thoát ứng dụng; snapshot vượt ngân sách không được giữ. Mở lại sau khi thoát vẫn phải đọc danh mục. Bản dùng cục bộ trên arm64, ký ad-hoc; tình trạng Developer ID/notarization và giới hạn định dạng/mật khẩu không thay đổi so với các báo cáo trước.

## Chạy lại

```sh
./scripts/benchmark-open.sh after
./scripts/test-open-optimization.sh
./scripts/check.sh
DIRECT_OPEN_RESULTS="$PWD/docs/verification/PERFORMANCE-20261012/direct-open-results.json" ./scripts/test-direct-open.sh
UNICODE_EVIDENCE_DIR="$PWD/docs/verification/PERFORMANCE-20261012/unicode" ./scripts/test-unicode.sh
CASEWORK_EVIDENCE_DIR="$PWD/docs/verification/PERFORMANCE-20261012/casework" ./scripts/test-casework.sh
```

Không có metadata riêng tư thì bộ Unicode chạy 24 ca fixture; hai ca nguồn thực tế của lần kiểm tra này dùng metadata giữ ngoài dự án. Script benchmark sinh bốn ZIP tổng hợp và đo mã hiện tại; số trước tối ưu đã được ghi trước khi sửa, không phải dựng lại từ Git HEAD lịch sử.
