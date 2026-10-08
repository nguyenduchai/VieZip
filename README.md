# ZipBrowser

Ứng dụng macOS native Swift/SwiftUI. Bản **Duyệt nội dung**, 1.0 (build 2), được điều chỉnh theo bố cục người dùng chọn ngày 08/10/2026.

## Cấu trúc dự án

- `ZipBrowser.xcodeproj`: target ZipBrowser và FinderSyncExtension.
- `ZipBrowser/ContentView.swift`: cửa sổ, thanh công cụ, tab và điều phối thao tác.
- `ZipBrowser/BrowserPanels.swift`: cây thư mục, Xem trước/Thông tin và hộp giải nén.
- `ZipBrowser/Workspace.swift`: trạng thái tab, điều hướng và kích thước vùng.
- `ZipBrowser/ArchiveModel.swift`: nội dung, lựa chọn và tìm kiếm.
- `ZipBrowser/ExtractionService.swift`: kế hoạch giải nén, xung đột, staging, hủy và kết quả.
- `ZipBrowser/ArchiveReader.swift`: engine ZIP, unar và bsdtar hiện có.
- `ZipBrowser/ZipFoundation`: thư viện ZIP vendored giữ từ dự án gốc.
- `FinderSync`: extension menu Finder.
- `Tests/RegressionChecks.swift`, `scripts/check.sh`: kiểm tra hồi quy độc lập, không cần framework kiểm thử bên ngoài.

Bản nguồn gốc dùng để đánh giá nằm tại `source-review` ở workspace, được loại khỏi Git và gói nguồn bàn giao. Không chỉnh sửa bản này.

## Build

Yêu cầu macOS 14 trở lên và Xcode. Mở `ZipBrowser.xcodeproj`, chọn scheme `ZipBrowser`. Khi build ở máy khác, chọn signing team phù hợp cho ứng dụng và extension.

Build Release tại máy phát triển, không dùng chứng chỉ phát hành:

```sh
xcodebuild -project ZipBrowser.xcodeproj -scheme ZipBrowser   -configuration Release -derivedDataPath "$HOME/Library/Developer/ZipBrowserBuilds"   CODE_SIGNING_ALLOWED=NO build
```

Để chạy bản build tại máy cần ký cục bộ extension rồi ứng dụng bằng `codesign --sign -`. Đây là bản dùng cục bộ; dự án chưa có quy trình Developer ID/notarization để phân phối công khai.

## Kiểm tra

```sh
./scripts/check.sh
```

Script compile Swift core cùng ZIPFoundation và chạy 12 kiểm tra có dữ liệu thực: giải nén một phần/toàn bộ, thư mục rỗng, trùng tên, hủy, đường dẫn không an toàn, symlink, Unicode, trạng thái tab và phạm vi tìm kiếm. Không sửa tệp người dùng; dữ liệu tạo trong thư mục tạm riêng và được dọn khi xong.

Xem [hướng dẫn sử dụng](HuongDanSuDung.md) và [báo cáo kiểm chứng](BAO_CAO_DIEU_CHINH.md). [Đề xuất ban đầu](DE_XUAT_CAU_TRUC_VA_GIAO_DIEN.md) giữ các hướng phát triển tiếp theo; không phải mọi tính năng trong đề xuất đã được triển khai.
