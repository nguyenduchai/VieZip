# Hướng dẫn sử dụng VieZip — bản Duyệt nội dung

Bản 1.1 (build 10), cập nhật ngày 21/10/2026. VieZip là ứng dụng macOS native dùng Swift/SwiftUI để duyệt, tìm kiếm, xem trước và giải nén tệp nén.

Tab và tìm kiếm nằm chung một hàng tiêu đề. Một tệp cũng có tab; ô tìm kiếm nằm cố định ở bên phải và chỉ tìm trong tab đang chọn. Các lệnh nằm trong menu macOS; màn hình chào vẫn có nút mở/tạo ZIP để bắt đầu nhanh và ẩn ô tìm kiếm khi chưa có tệp.

Chọn ngôn ngữ tại **VieZip → Cài đặt… → Chung**: Tiếng Việt, English hoặc Theo hệ thống. Bấm **Lưu & mở lại** khi đổi ngôn ngữ. Ứng dụng mở lại các tệp đang dùng, kể cả khi tắt Khôi phục các tab. Tên tệp, đường dẫn và nội dung tài liệu giữ nguyên.

Menu: **Tệp / File**, **Sửa / Edit**, **Xem / View**, **Điều hướng / Go**, **Tệp nén / Archive**, **Cửa sổ / Window**, **Trợ giúp / Help**. Nhóm Tệp nén chứa Giải nén, Kiểm tra và Báo cáo.

## Mở và duyệt tệp nén

Chọn **Tệp → Mở tệp nén…** hoặc `⌘O`, chọn một hoặc nhiều tệp. Mỗi tệp nén mở trong một tab. **Tệp → Mở tệp trong tab mới…** (`⌘T`) mở thêm tệp; `⌘W` đóng tab. Thanh tab và nút `+` hiện khi mở tệp đầu tiên; `×` đóng từng tab. Tab được chọn rộng hơn, tên dài rút gọn ở giữa để giữ phần đuôi tệp; rê chuột xem tên đầy đủ. Khi mở nhiều tệp, thanh chỉ hiện các tab vừa chỗ và luôn chứa tab đang chọn. Nút `⌄` kèm tổng số tab mở danh sách đầy đủ để chọn bất kỳ tab nào; cuối danh sách có lệnh **Đóng các tab khác**. Dòng điều hướng bên dưới ghi **Tất cả nội dung** và các thư mục, không lặp tên tệp nén. Đóng tệp cuối cùng trở về màn hình chào; `⌘W` lần nữa đóng cửa sổ. Chuyển tab giữ thư mục, kiểu xem, lựa chọn và tìm kiếm trong phiên hiện tại. Tùy chọn mở lại phiên chỉ khôi phục danh sách tệp nén sau khi chạy lại ứng dụng.

Trong Finder, chọn **Mở bằng → VieZip** để đọc trực tiếp tệp nén đó. Nếu đã đặt VieZip là ứng dụng mặc định cho định dạng tương ứng, bấm đúp tệp sẽ mở bằng VieZip. Mỗi tệp khác mở trong tab riêng ở cùng cửa sổ; tab vừa mở được chọn ngay. Mở lại tệp đang có tab sẽ chuyển về tab đó, giữ tìm kiếm, lựa chọn và kiểu xem. Có thể mở nhiều tệp cùng lúc hoặc mở tệp mới khi tab khác đang tải. Khi ứng dụng chưa chạy, tệp được mở trực tiếp có ưu tiên hơn danh sách của phiên trước; khi cửa sổ đã đóng nhưng ứng dụng còn chạy, mở tệp sẽ hiện lại cửa sổ.

Build 6 chuẩn bị danh mục và cây thư mục ở nền để giao diện vẫn phản hồi khi mở ZIP nhiều mục. Đóng tab rồi mở lại tệp chưa thay đổi trong cùng phiên sẽ dùng dữ liệu danh mục đã chuẩn bị, nếu còn trong cache. Tệp đã sửa/thay thế bên ngoài được đọc lại. Cache này chỉ tồn tại trong RAM, tự giới hạn dung lượng theo số mục và được xóa khi thoát ứng dụng; không cần bật thêm tùy chọn.

Chế độ mặc định **Danh sách** có cây thư mục bên trái, bảng nội dung ở giữa và vùng **Xem trước / Thông tin** bên phải. Bấm thư mục trên cây hoặc bấm đúp thư mục trong bảng để đi vào. Thanh đường dẫn có nút Lùi, Tiến và về gốc. Bấm tiêu đề bảng để sắp xếp theo Tên, Loại, Dung lượng hoặc Ngày sửa.

Menu **Xem** cho chọn **Danh sách**, **Cột** và **Lưới**. Cột giữ các thư mục cha để điều hướng; Lưới dùng thumbnail hoặc biểu tượng. Chuyển kiểu xem giữ thư mục và các mục đang chọn. Trong Lưới, `⌘`-bấm để thêm/bớt lựa chọn, `Shift`-bấm để chọn một đoạn.

Menu **Xem → Cây thư mục** và **Xem trước** (`⌥⌘P`) bật/tắt các vùng tương ứng. Ở chế độ Cột, cây thư mục chỉ có tác dụng khi tìm kiếm. Kéo đường phân cách để đổi chiều rộng; bấm đúp đường phân cách để về tự động. Ứng dụng nhớ chiều rộng. Chọn tệp hoặc bật xem trước không tự thay đổi kích thước cửa sổ.

Bản build 5 đọc đúng tên tiếng Việt trong ZIP lưu UTF-8 nhưng thiếu cờ báo mã chữ, gồm dấu tổ hợp thường gặp trên macOS. Tên được dùng thống nhất ở Cột, Danh sách, Lưới, thanh đường dẫn, xem trước, tìm kiếm, danh mục xuất và giải nén. Nếu đang xem bằng bản cũ, đóng ứng dụng rồi mở lại tệp với bản mới để đọc lại tên; không cần đổi font hoặc đổi tên tài liệu. Tệp ZIP nguồn được giữ nguyên.

## Xem trước và thông tin

Chọn tệp để xem nội dung bên phải. Văn bản hiển thị trực tiếp; ảnh, PDF và các tài liệu dùng các trình xem có sẵn của dự án. Tab **Thông tin** hiển thị đường dẫn, loại, dung lượng, kích thước nén, phương pháp nén, CRC32, ngày sửa và trạng thái mã hóa khi engine cung cấp. Giá trị chưa biết hiển thị dấu `—` hoặc “Không rõ”. Chọn nhiều mục hiển thị số lượng và tổng dung lượng, tính cả nội dung thư mục.

**Space** mở bảng xem nhanh; **Enter** mở tệp bằng ứng dụng mặc định hoặc đi vào thư mục trong Danh sách/Lưới. Bấm đúp tệp mở bằng ứng dụng mặc định nếu tùy chọn tương ứng đang bật. Tệp được giải nén vào vùng tạm trước khi mở.

## Tìm kiếm

Nhấn `⌘F` hoặc chọn **View → Tìm trong tệp nén…**, rồi gõ vào ô **Tìm trong tệp nén** ở bên phải thanh tab. Nút xóa trong ô tìm kiếm xóa từ khóa của tab hiện tại; mỗi tab giữ từ khóa riêng khi chuyển qua lại. Tìm tên hỗ trợ tiếng Việt không dấu, ví dụ `huong dan` khớp `Hướng dẫn.md`. Khi tìm kiếm, hàng bộ lọc cho chọn phạm vi **Toàn bộ tệp nén** hoặc **Thư mục hiện tại**, loại, dung lượng và ngày sửa. Bật **Trong nội dung** để tìm trong những tệp văn bản được engine hỗ trợ. Điều hướng sang thư mục khác sẽ xóa truy vấn.

## Giải nén

Chọn **Tệp → Giải nén toàn bộ…** (`⇧⌘E`) để mở hộp giải nén toàn bộ. Để giải nén một phần, chọn tệp/thư mục rồi bấm **Giải nén mục này…** trong vùng bên phải, hoặc dùng menu chuột phải. Chọn nhiều mục rồi dùng **Tệp → Giải nén các mục đã chọn…** (`⌘E`). Một thư mục được chọn bao gồm toàn bộ mục con; cấu trúc và thư mục rỗng được giữ.

Hộp giải nén cho chọn phạm vi, thư mục đích, tạo thư mục bao ngoài và cách xử lý trùng tên:

| Cách xử lý | Hành vi |
|---|---|
| Hỏi trước khi thay thế | Kiểm tra trước khi ghi; khi có trùng tên sẽ hỏi cách xử lý |
| Giữ cả hai | Thêm số vào tên mới; giữ nguyên cây con nếu phải đổi tên thư mục |
| Bỏ qua | Giữ mục đích đã có; báo số mục bị bỏ qua |
| Thay thế tệp | Chỉ thay tệp sau khi giải nén vào vùng tạm thành công; không xóa đệ quy thư mục đích |

**Tệp nén nguồn luôn được giữ nguyên trong mọi kết quả.** Bản này không có tùy chọn tự đưa nguồn vào Thùng rác. Hủy hoặc lỗi giữ các mục đã hoàn tất ở thư mục đích; kết quả cho biết mục hoàn tất, bỏ qua, lỗi và chưa xử lý. Nút Hủy truyền yêu cầu tới reader stream hoặc tiến trình công cụ; độ trễ phụ thuộc engine và mục đang đọc. Tiến trình tính theo số mục thực tế. Giải nén đầy đủ giữ cả mục ẩn và AppleDouble/metadata macOS, dù chúng đang bị ẩn khỏi danh sách. Đường dẫn không an toàn, liên kết và tệp đặc biệt sẽ bị từ chối.
Nếu bật vị trí cạnh tệp trong Cài đặt, hộp giải nén điền sẵn thư mục đích; vẫn có thể đổi trong từng lần. Thư mục bao ngoài tự thêm số khi đã tồn tại.

## Kiểm tra, SHA-256 và báo cáo

Lệnh **Tệp nén → Kiểm tra toàn vẹn…** đọc dữ liệu thật: ZIP thường đối chiếu CRC32 và dung lượng từng mục; định dạng khác dùng libarchive hệ thống. Kết quả hiển thị số tệp đã kiểm tra và phương pháp. TAR có kiểm tra cấu trúc/header nhưng không có checksum nội dung từng tệp như ZIP; không hiểu PASS là chứng minh nguồn gốc tài liệu.

**Tệp nén → SHA-256 / Đối chiếu hash…** tính hash archive nguồn khi được mở. Nhập hash tham chiếu 64 ký tự hexadecimal rồi bấm **Đối chiếu** để nhận KHỚP/KHÔNG KHỚP hoặc lỗi định dạng. Có nút sao chép, tính lại và hủy tính. Nếu nguồn bị thay đổi trong lúc đọc, ứng dụng yêu cầu tính lại trên bản ổn định.

**Tệp nén → Xuất danh mục…** hoặc **Xuất kết quả giải nén…** cho chọn toàn bộ danh mục, các mục đã chọn hoặc lần giải nén gần nhất; chọn CSV/TXT UTF-8. Danh mục giữ cả mục ẩn. Có thể tính SHA-256 nguồn và, với kết quả giải nén, hash các tệp đã hoàn tất. Ngày trong archive là metadata do archive cung cấp, không phải thời điểm tiếp nhận. Báo cáo ghi đường dẫn gốc, đích thực tế sau xử lý trùng tên, trạng thái, phiên bản và thời gian có múi giờ. Luôn chọn tên báo cáo mới; ứng dụng từ chối ghi đè tài liệu đã có.

Lệnh **Xuất kết quả giải nén…** chỉ bật sau khi tab hiện tại có báo cáo thao tác; hộp xuất tự chọn kết quả gần nhất. Các lệnh xử lý archive chỉ bật khi cửa sổ duyệt đang được chọn và không có tác vụ/hộp thoại đang chờ.

## Tạo ZIP mới để bàn giao

**Tệp → Tạo ZIP mới…** (`⇧⌘N`) chọn các tệp/thư mục nguồn, sau đó **Chọn nơi lưu và tạo…**. Kéo thả tệp/thư mục thường cũng mở luồng tạo ZIP mới; kéo tệp nén mở tab. Archive đang mở chỉ đọc: không có Thêm/Xóa/Đổi tên trực tiếp.

ZIP thường không cần công cụ ngoài. Bật **Mật khẩu AES-256**, nhập và xác nhận mật khẩu khi cần bàn giao có mã hóa. Tạo AES cần `7zz`/`7z`; nếu thiếu, tùy chọn bị vô hiệu và có hướng dẫn trong Cài đặt. Engine hiện giới hạn mật khẩu tạo mới ở **1–99 ký tự ASCII in được**, gồm chữ không dấu, số và ký hiệu. Mật khẩu tiếng Việt có dấu/emoji khi tạo mới được báo lỗi rõ ràng; ứng dụng không tự đổi sang ZipCrypto. ZIP AES mã hóa nội dung, tên tệp vẫn có thể nhìn thấy. Mật khẩu không ghi vào báo cáo và không lưu vào kho mật khẩu.

Chọn tên ZIP mới, bên ngoài thư mục nguồn được đóng gói. ZIP tạm được tạo và kiểm tra trước khi công bố tệp hoàn tất. Hủy hoặc lỗi không công bố ZIP chưa hoàn tất. Các nguồn đầu vào được giữ; liên kết/tệp đặc biệt và hai nguồn cùng tên gốc bị từ chối để tránh bỏ sót âm thầm.

## Định dạng và công cụ

| Định dạng | Khả năng đã kiểm chứng trong bộ fixture |
|---|---|
| ZIP thường | Stored/Deflate, ZIP64, mở/duyệt/kiểm tra/giải nén và tạo ZIP mới |
| ZIP AES-256 và ZipCrypto nhận được | Đọc/giải nén/kiểm tra bằng libarchive hệ thống; mật khẩu đúng/sai được kiểm thử |
| RAR | RAR4, RAR5 thường và RAR5 solid; đọc/giải nén cần `lsar`/`unar` |
| 7Z | Mở/giải nén fixture solid bằng libarchive; không giải nén cả archive vào cache khi mở |
| TAR, TAR.GZ/BZ2/XZ | Liệt kê metadata, đọc/giải nén bằng libarchive hệ thống |
| ZIP AES-256 tạo mới | Cần `7zz`/`7z`, đã đọc lại và đối chiếu byte bằng reader độc lập |

Kiểm tra **Cài đặt → Lưu trữ & công cụ**. Không cài công cụ tự động. Không suy rộng các fixture thành bảo đảm cho mọi phương pháp nén, RAR mã hóa, 7Z mã hóa header, archive nhiều phần, archive rất lớn hoặc tệp lạ. Những ca chưa kiểm chứng được liệt kê trong báo cáo.

## Cài đặt và phím tắt

| Phím | Lệnh |
|---|---|
| `⌘O` | Mở tệp nén |
| `⌘T` | Mở tệp khác trong tab mới |
| `⌘F` | Đưa con trỏ vào ô tìm kiếm của tab hiện tại |
| `⇧⌘N` | Tạo ZIP mới |
| `⇧⌘E` | Giải nén toàn bộ |
| `⌘E` | Giải nén các mục đã chọn |
| `⌥⌘P` | Bật/tắt xem trước |
| `⌥⌘I` | Thông tin tệp nén |
| `⌘[` / `⌘]` | Quay lại / Tiến tới |
| `⌥⌘↑` | Về thư mục gốc |
| `⌘W` | Đóng tab; đóng cửa sổ nếu đang ở màn hình chào |
| `⇧⌘W` | Đóng cửa sổ |

`⌘,` mở Cài đặt **Thanh bên tinh gọn**, gồm 7 nhóm và 44 lựa chọn. Dùng ô **Tìm trong cài đặt…** để tìm tên chức năng bằng Việt/Anh, có hoặc không dấu; chọn kết quả để đi đến đúng nhóm và tự mở phần Nâng cao nếu cần. Các thay đổi nằm trên bản nháp; **Lưu thay đổi** để áp dụng, **Hủy** để bỏ, **Khôi phục nhóm…** để đặt lại nhóm hiện tại hoặc toàn bộ bản nháp.

Sáu lựa chọn mới:

- **Chung → Ghi lịch sử mở tệp:** tắt để ngừng ghi thêm và sắp lại lịch sử; danh sách cũ vẫn được giữ. Khôi phục phiên là lựa chọn riêng.
- **Chung → Nâng cao → Số tab khôi phục tối đa:** 5/10/20, chỉ áp dụng khi khởi động thường và bật Khôi phục các tab. Mở trực tiếp từ Finder và mở lại để đổi ngôn ngữ giữ đủ các tệp được yêu cầu.
- **Duyệt tệp & tab → Hỏi khi đóng nhiều tab:** xác nhận khi đóng từ 3 tab cùng lúc hoặc thoát ứng dụng có từ 3 archive đang mở; Hủy giữ nguyên các tab.
- **Duyệt tệp & tab → Hỏi trước khi mở tệp chạy:** xác nhận với phần mở rộng ứng dụng/script phổ biến và chữ ký tệp thực thi thường gặp. Áp dụng khi mở bằng ứng dụng mặc định hoặc Mở bằng; đây không phải bộ quét mã độc. Xem trước văn bản và duyệt thư mục không chạy mã.
- **Giải nén → Nâng cao → Cảnh báo giải nén lớn:** Trên 1/5/10 GB hoặc Tắt. Hộp giải nén so tổng dung lượng khai báo của đúng phạm vi đã chọn trước khi ghi dữ liệu; đây là ước tính metadata, không phải giới hạn cứng cho engine.
- **Giải nén → Nâng cao → Báo khi giải nén xong:** chỉ thông báo khi ứng dụng khác đang ở trước tại thời điểm hoàn tất. Bấm **Cho phép thông báo…** để cấp quyền macOS nếu cần; thông báo không chứa tên hồ sơ hay đường dẫn. Không có banner khi tắt lựa chọn, chưa có quyền hoặc VieZip đang ở trước.

| Nhóm | Lựa chọn |
|---|---|
| Chung | Ngôn ngữ, khôi phục tab, màn hình khởi động, số tệp gần đây; đặt ứng dụng mặc định theo định dạng khi chủ động bấm nút |
| Duyệt tệp & tab | Chuyển sang tab mới, nhớ thư mục/vị trí cuộn, vị trí chèn tab; bấm đúp và Return luôn mở mục chọn |
| Giao diện | Theo hệ thống/Sáng/Tối, kiểu xem ban đầu, mật độ hàng, cỡ chữ, tệp ẩn, metadata macOS, tệp tạm Office |
| Tìm kiếm & xem trước | Tìm có/không phân biệt dấu, phạm vi, nội dung, bật vùng xem trước, xuống dòng, giới hạn văn bản; nâng cao: cỡ chữ, thumbnail, nền ảnh |
| Giải nén | Hỏi nơi lưu/cạnh tệp/thư mục gần nhất, bao ngoài, xung đột, mở Finder và giữ ngày sửa đổi |
| Báo cáo | CSV/TXT, toàn bộ/mục chọn, SHA-256 nguồn/kết quả, ngày ISO/ngôn ngữ ứng dụng và nhớ lần xuất trước |
| Lưu trữ & công cụ | Thời hạn và ngân sách tệp tạm, ngân sách thumbnail, dọn cache, trạng thái công cụ; nâng cao: tự tìm/thư mục tùy chọn |

Ẩn metadata và tệp tạm chỉ ảnh hưởng lúc duyệt; giải nén toàn bộ và xuất danh mục toàn bộ vẫn giữ các mục đó. Tài liệu mở bằng ứng dụng khác dùng bản sao tạm; thay đổi bản sao không được ghi ngược vào tệp nén. Dọn tệp tạm giữ các thư mục còn được tiến trình sử dụng; có thể giữ lâu hơn đến khi ứng dụng nhận tệp kết thúc. Không đổi ngôn ngữ bằng cách đóng cưỡng bức tác vụ đang chạy.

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

Finder Service và Finder Sync được giữ. Giải nén nhanh tạo thư mục cùng tên cạnh tệp gốc và thêm số nếu trùng. Finder Sync cần được bật trong cài đặt Extensions của macOS. Service nằm trong menu **Services**; Finder Sync cung cấp lệnh riêng khi được hệ thống nạp. QuickExtractor dùng cùng ExtractionService như ứng dụng chính; fixture xác nhận giữ mục ẩn, metadata và nguồn. Việc extension hiện menu còn phụ thuộc trạng thái nạp/bật của macOS; xem trạng thái kiểm thử giao diện Finder trong báo cáo 1.1.
