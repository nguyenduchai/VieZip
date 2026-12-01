# Phạm vi chốt cho ZipBrowser phục vụ công tác điều tra và xử lý hồ sơ

Ngày chốt: **10/10/2026**, theo yêu cầu thu gọn tính năng của người dùng.

## Mục đích và trạng thái

ZipBrowser tập trung vào một luồng công việc: **nhận tệp nén → duyệt nội dung → kiểm tra → giải nén ra thư mục làm việc → tạo ZIP bàn giao**.

Phạm vi này dựa trên bối cảnh công tác điều tra và xử lý hồ sơ người dùng từng trao đổi. Sau khi người dùng đồng ý triển khai, sáu nhóm đã được thực hiện ở **1.1 (build 3)**. Kết quả và giới hạn kiểm chứng nằm trong [báo cáo kiểm thử nghiệp vụ](bao-cao/BAO_CAO_KIEM_THU_NGHIEP_VU.md); tài liệu phạm vi không tự thay thế bằng chứng kiểm thử.

Tài liệu này thay thế thứ tự ưu tiên và các phần mở rộng trong [đề xuất ban đầu](DE_XUAT_CAU_TRUC_VA_GIAO_DIEN.md). Giữ đề xuất cũ làm tài liệu tham khảo, không dùng toàn bộ danh sách BetterZip làm danh sách phải triển khai.

## Sáu nhóm tính năng cần giữ hoặc hoàn thiện

| Nhóm | Phạm vi chốt | Tình trạng hiện tại |
|---|---|---|
| 1. Duyệt và tìm tài liệu | Mở ZIP/RAR/7Z/TAR trong phạm vi engine đã kiểm chứng; cây thư mục, nhiều tab, tìm tên có/không dấu, bộ lọc hiện có, xem trước bằng Quick Look khi loại tệp được macOS hỗ trợ. Hiển thị đường dẫn trong archive, dung lượng và ngày được archive ghi nhận. | Giữ nền tảng duyệt. 7Z/TAR liệt kê metadata trước; các biến thể kiểm chứng cụ thể ghi trong báo cáo. Nhiều phần và mọi biến thể mã hóa chưa được bảo đảm. |
| 2. Giữ nguyên nguồn nhận được | Archive mở để duyệt là chỉ đọc trong ứng dụng. Loại bỏ các lệnh thêm/xóa/đổi tên trực tiếp vào archive nhận được và tùy chọn tự chuyển nguồn vào Thùng rác. Muốn xử lý tài liệu thì giải nén sang thư mục làm việc; muốn đóng gói lại thì tạo archive mới. | **Đã thực hiện.** Loại bỏ cả lệnh giao diện và đường ghi trực tiếp trong model; giữ nguồn mọi kết quả, kể cả Finder. |
| 3. Giải nén rõ ràng và an toàn | Toàn bộ hoặc phần được chọn; chọn thư mục gồm mục con; giữ cây thư mục, tên và thư mục rỗng. Khi trùng tên: Hỏi/Giữ cả hai/Bỏ qua/Thay thế; mặc định Hỏi. Giữ nguồn trong mọi kết quả. Hiển thị đầy đủ hoàn tất, bỏ qua, lỗi hoặc hủy. | **Đã thực hiện.** Kiểm tra CRC trước khi thay tệp, giữ mục ẩn/AppleDouble khi giải nén đầy đủ; kết quả phân biệt hoàn tất, bỏ qua, lỗi và chưa xử lý. |
| 4. Kiểm tra và đối chiếu | Kiểm tra tính toàn vẹn của archive, ưu tiên ZIP trước; lỗi dữ liệu/sai mật khẩu phải được báo thật. Tính SHA-256 của archive nguồn, đối chiếu với hash người dùng có sẵn; tùy chọn tính hash các tệp kết quả khi cần bàn giao. Chỉ chạy khi người dùng yêu cầu. | **Đã thực hiện.** ZIP thường đọc toàn bộ và so CRC/dung lượng; định dạng khác kiểm tra bằng libarchive. SHA-256 stream và đối chiếu, phát hiện thay đổi nguồn trong lúc băm. |
| 5. Xuất danh mục và kết quả thao tác | TXT/CSV UTF-8 cho danh mục tài liệu và một lần thao tác: tên archive, đường dẫn mục trong archive, dung lượng, ngày lưu trong archive, thư mục đích, tên đích nếu đổi do trùng tên, kết quả và lỗi. Kèm thời gian thao tác có múi giờ, phiên bản ứng dụng và SHA-256 khi đã tính. | **Đã thực hiện.** Toàn bộ, lựa chọn hoặc lần giải nén gần nhất; tùy chọn hash nguồn/kết quả. Lưu tệp mới, không ghi đè tài liệu đã có. |
| 6. Tạo ZIP mới để bàn giao | Chọn tệp/thư mục, chọn tên và nơi lưu, tạo ZIP mới. Bổ sung tùy chọn mật khẩu với AES-256 sau khi engine được kiểm chứng; đồng thời hỗ trợ mở ZIP AES nhận được. Giữ các nguồn đầu vào. | **Đã thực hiện và kiểm chứng engine.** Tạo AES cần 7zz/7z; giới hạn mật khẩu tạo mới 1–99 ký tự ASCII in được. Đọc AES/ZipCrypto dùng libarchive hệ thống. |

## Quy tắc bảo toàn nguồn và diễn giải kết quả

- Chế độ chỉ đọc của ứng dụng ngăn sửa nội dung archive qua các lệnh ZipBrowser. Không mô tả nó như thiết bị chặn ghi, bản sao pháp chứng hoặc cơ chế khóa tệp trước mọi ứng dụng khác. Không hứa giữ nguyên mọi metadata của hệ thống tệp chỉ từ việc giữ nguyên byte nội dung.
- Giải nén đầy đủ mặc định giữ tất cả mục được hỗ trợ, kể cả mục ẩn và metadata macOS. Không tự lọc bỏ hoặc “làm sạch” tài liệu nhận được. Tìm kiếm/lọc chỉ thay đổi nội dung hiển thị; giải nén riêng kết quả lọc phải ghi rõ phạm vi.
- Ngày giờ của một mục trong archive là metadata do archive cung cấp, không phải thời điểm tiếp nhận hoặc bằng chứng về thời điểm tài liệu được tạo thật.
- SHA-256 phục vụ đối chiếu nội dung byte. Nó không tự xác nhận nguồn gốc, thời điểm hình thành tài liệu hoặc việc dữ liệu chưa bị thay đổi trước lần tính hash đầu tiên. Kiểm tra cấu trúc/CRC của archive và so sánh SHA-256 là hai kết quả khác nhau.
- Chỉ ghi hash đã tính thành công; ghi rõ đối tượng được băm là archive nguồn hay tệp đã giải nén. Không suy ra hash từng tệp từ hash toàn bộ archive.
- Danh mục và kết quả thao tác hỗ trợ theo dõi, không được gọi là biên bản pháp lý hay hệ thống quản lý chuỗi bảo quản chứng cứ đã được chứng nhận.
- Mật khẩu dùng trong phiên thao tác; không lưu vào báo cáo, lịch sử hoặc cơ sở dữ liệu mật khẩu. Không đưa nội dung hồ sơ lên dịch vụ đám mây để xử lý.

## Những phần không đưa vào phạm vi này

1. Trình chỉnh sửa archive đầy đủ với Lưu/Hủy/Hoàn tác, `ArchiveEditSession`, ghi trực tiếp và tự theo dõi Word/Excel để cập nhật lại ZIP.
2. Trình tạo presets, bộ quy tắc tự động, Drop Bar và hàng đợi công việc lưu lâu dài. Giữ mô hình một thao tác đang chạy của bản hiện tại.
3. Kho mật khẩu, thử mật khẩu tự động, đồng bộ đám mây, tài khoản người dùng hoặc AI đọc hồ sơ.
4. Tạo RAR/7Z/DMG/ISO, chia archive thành nhiều phần và sửa chữa archive hỏng. Nếu archive nhận được cần volume/tool chưa có, thông báo giới hạn rõ ràng; không báo thành công giả.
5. OCR, sửa ảnh, chú thích, che thông tin, phân tích video, đo ảnh hoặc quản lý hồ sơ vụ việc.
6. Quick Look extension mới cho Finder, Spotlight indexer, Shortcuts/CLI và hệ thống plugin. Giữ tích hợp Finder đang có nếu dùng cùng quy tắc giữ nguồn và giải nén.

Các phần này chỉ được mở lại khi có nhu cầu cụ thể, lặp lại trong công việc và có yêu cầu bổ sung rõ ràng. Không thêm chỉ để đạt số lượng tính năng của BetterZip.

## Giao diện và cấu trúc gọn

Giữ bố cục **Duyệt nội dung** đã chọn: cây thư mục, danh sách tài liệu và vùng Xem trước/Thông tin. Giữ Cột/Lưới, tab, phím Space và bộ lọc đang hoạt động; không viết lại giao diện đã kiểm chứng.

Thanh công cụ chính có bốn lệnh: **Mở**, **Giải nén**, **Kiểm tra**, **Tạo ZIP**. Đặt **SHA-256/Đối chiếu hash** và **Xuất danh mục** trong Thông tin hoặc menu thao tác. Nút Thêm và các lệnh đổi tên/xóa mục trong archive nhận được được loại khỏi luồng này khi triển khai bước 1.

Tái sử dụng `ExtractionService`, các reader và thành phần giao diện hiện tại. Chỉ tách trách nhiệm cho kiểm tra/hash và xuất báo cáo khi bổ sung chúng; không tạo framework mới, hệ thống plugin, cơ sở dữ liệu hoặc `JobManager` nhiều tầng.

Đọc và hiển thị metadata trước nếu engine cho phép; chỉ tạo preview, tính hash và ghi báo cáo khi có yêu cầu. Nhánh 7Z/TAR đã chuyển sang đọc metadata trước và stream mục cần thiết, không tạo bản giải nén toàn bộ khi mở. Archive solid có thể vẫn cần đọc nhiều dữ liệu; đo với dữ liệu thật trước khi đặt cam kết tốc độ hoặc dung lượng. Quản lý cache tạm tách khỏi thư mục làm việc do người dùng chọn.

## Thứ tự triển khai đã chốt

| Đợt | Kết quả cần đạt |
|---|---|
| 1. Bảo toàn và kiểm tra | Áp dụng archive nhận được chỉ đọc, giữ nguồn vô điều kiện; thêm kiểm tra ZIP và SHA-256/đối chiếu. Đây là ưu tiên tiếp theo, thay cho `ArchiveEditSession`. |
| 2. Theo dõi và hiệu năng | Xuất TXT/CSV danh mục và kết quả; giảm giải nén cache không cần thiết ở 7Z/TAR nếu engine cho phép. |
| 3. Bàn giao có mật khẩu | Mở ZIP AES và tạo ZIP AES-256 mới; kiểm chứng bằng công cụ độc lập và dữ liệu thật trước khi công bố hỗ trợ. |

Không mở rộng định dạng tạo, hàng đợi hoặc hệ thống tự động hóa trong ba đợt này. Phần phụ thuộc engine chỉ được đánh dấu hoàn tất sau kiểm chứng; tên nút và build thành công chưa đủ.

## Tiêu chí nghiệm thu trọng tâm

- Các đường vào từ cửa sổ, kéo thả và Finder tuân thủ cùng chính sách nguồn. Hash nội dung archive nhận được trước/sau duyệt, xem trước, giải nén, hủy và lỗi phải khớp; không có lệnh sửa hoặc tự đưa nguồn vào Thùng rác trong phạm vi này.
- Kiểm tra toàn vẹn nhận diện ZIP bị hỏng bằng fixture có lỗi thật. Đối chiếu SHA-256 phân biệt khớp/không khớp/hash không hợp lệ/lỗi đọc, không dùng CRC32 thay SHA-256.
- Giải nén thư mục giữ mục con và thư mục rỗng. Trùng tên phải theo chính sách đã chọn; lỗi/hủy không biến thành “hoàn tất toàn bộ”. Kiểm thử đường dẫn và symlink tiếp tục ngăn ghi ngoài đích.
- TXT/CSV giữ tên tiếng Việt, dấu phẩy, dấu ngoặc kép và xuống dòng đúng; phân biệt đường dẫn gốc với tên đích sau xử lý trùng tên. Báo cáo không chứa mật khẩu và không gán thời điểm archive thành thời điểm tiếp nhận.
- ZIP AES được kiểm tra với mật khẩu đúng/sai, lỗi giữa thao tác, đọc lại bằng công cụ độc lập và đối chiếu nội dung giải nén. Chỉ quảng bá biến thể mã hóa thực sự đã kiểm chứng; không tự hạ xuống mã hóa ZIP yếu khi người dùng chọn AES.
- Kết quả xuất báo cáo hoặc tạo ZIP mới không ghi đè archive nhận được. Luồng lỗi, hủy và hết dung lượng giữ nguồn và ghi đúng phạm vi đã hoàn thành.

## Căn cứ đối chiếu

- [BetterZip: How BetterZip Works](https://macitbetter.com/library/betterzip/docs/) — mô hình chỉnh sửa, Undo, hàng đợi và tự động hóa cho thấy các phần có thể chọn lọc thay vì sao chép toàn bộ sản phẩm.
- [BetterZip: Test Archives](https://macitbetter.com/library/betterzip/docs/test/) — kiểm tra toàn vẹn là chức năng hữu ích cho archive nhận được.
- [BetterZip: Save Settings](https://macitbetter.com/library/betterzip/docs/save-settings/) — mã hóa và chia phần phụ thuộc định dạng; ZipBrowser chỉ chọn ZIP AES trong phạm vi tạo archive mới.
- [NIST IR 8387: Digital Evidence Preservation](https://nvlpubs.nist.gov/nistpubs/ir/2022/NIST.IR.8387.pdf) — căn cứ tham khảo cho bảo toàn bản nguồn, đối chiếu hash và giới hạn diễn giải tính toàn vẹn. Việc tham khảo tài liệu này không phải chứng nhận ZipBrowser đạt chuẩn pháp chứng.

Các liên kết là nguồn tham khảo thiết kế. Phạm vi chốt là lựa chọn sản phẩm theo công việc của người dùng, không phải yêu cầu phải triển khai mọi chức năng trong tài liệu bên ngoài.
