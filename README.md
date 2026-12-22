<div align="center">

<img src="docs/images/app-icon.png" width="128" alt="Biểu tượng VieZip">

# VieZip

**Trình duyệt tệp nén native cho macOS — xem, tìm, kiểm tra và giải nén an toàn, không bao giờ sửa tệp gốc.**

![Phiên bản](https://img.shields.io/badge/phi%C3%AAn%20b%E1%BA%A3n-1.1%20(build%2034)-blue)
![macOS](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift)
![Kiểm thử](https://img.shields.io/badge/ki%E1%BB%83m%20th%E1%BB%AD-470%20PASS-brightgreen)
![Ngôn ngữ](https://img.shields.io/badge/giao%20di%E1%BB%87n-Ti%E1%BA%BFng%20Vi%E1%BB%87t%20%7C%20English-lightgrey)

[**⬇️ Tải VieZip cho macOS**](https://github.com/nguyenduchai/VieZip/releases/latest)

<img src="docs/images/start-screen.png" width="820" alt="Màn hình bắt đầu của VieZip">

</div>

---

## Tải về và cài đặt

1. Tải tệp `VieZip-<phiên bản>.dmg` tại [Releases](https://github.com/nguyenduchai/VieZip/releases/latest).
2. Mở DMG, kéo **VieZip** vào thư mục **Applications**.
3. Mở VieZip lần đầu. Vì ứng dụng được ký ad-hoc và chưa notarize với Apple, macOS sẽ báo không xác minh được nhà phát triển. Bấm **Xong**, rồi vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, cuộn xuống và bấm **Vẫn mở** cạnh dòng VieZip. Từ lần sau ứng dụng mở bình thường.

   Hoặc gỡ cờ cách ly bằng Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/VieZip.app
   ```

4. Bật menu Finder (tùy chọn): **Cài đặt hệ thống → Chung → Mục đăng nhập & Tiện ích mở rộng → Finder**, bật **Giải nén nhanh**. Chuột phải vào tệp nén trong Finder sẽ có lệnh “Giải nén nhanh với VieZip”.

> [!NOTE]
> Bản phát hành chạy trên **macOS 26 trở lên, máy Mac Apple Silicon**. Mỗi bản phát hành có kèm tệp `.sha256` để đối chiếu.

## Giới thiệu

VieZip mở tệp nén như mở một thư mục: duyệt cây thư mục, xem trước tài liệu, tìm theo tên hoặc nội dung, rồi chỉ giải nén đúng phần cần dùng. Ứng dụng phục vụ công việc tiếp nhận và đối chiếu hồ sơ, nên **tệp nén nhận được luôn chỉ đọc và luôn được giữ nguyên**.

<p align="center"><img src="docs/images/browse.png" width="820" alt="Duyệt tệp nén: cây thư mục, danh sách và vùng xem trước"></p>

Phạm vi chức năng đã chốt: duyệt, kiểm tra, giải nén, đối chiếu hash, xuất danh mục và tạo ZIP mới. Không chỉnh sửa trực tiếp archive, không lưu mật khẩu, không có hàng đợi hay cơ sở dữ liệu hồ sơ. Chi tiết tại [Phạm vi nghiệp vụ](docs/PHAM_VI_CHOT_NGHIEP_VU.md).

## Tính năng chính

| | Tính năng | Mô tả |
|---|---|---|
| 🗂️ | **Duyệt như Finder** | Ba kiểu xem Danh sách, Cột, Lưới; cây thư mục; vùng Xem trước / Thông tin kéo giãn được; Xem nhanh bằng Space; giao diện Liquid Glass của macOS 26 |
| 📑 | **Nhiều tab** | Mỗi tệp nén một tab trên hàng riêng dưới thanh công cụ, có menu danh sách khi nhiều tab; mở từ Finder vào tab riêng, chống mở trùng |
| 🖱️ | **Kéo ra ngoài** | Kéo một tệp trong tệp nén thả thẳng vào Finder hay ứng dụng khác; tệp lớn được giải nén khi thả |
| ↩️ | **Mở lại đúng chỗ** | Mỗi archive nhớ thư mục và tệp đang xem; màn hình bắt đầu có lưới thẻ “Tiếp tục duyệt” kèm ảnh thu nhỏ |
| 🔎 | **Tìm kiếm tiếng Việt** | Ô tìm trên thanh công cụ, có hoặc không dấu (`huong dan` khớp `Hướng dẫn.md`); lọc theo phạm vi, loại, dung lượng, ngày; tìm trong nội dung văn bản |
| 📦 | **Giải nén an toàn** | Giải nén toàn bộ hoặc từng mục qua vùng tạm; 4 cách xử lý trùng tên; từ chối đường dẫn không an toàn, liên kết và tệp đặc biệt |
| ✅ | **Kiểm tra & đối chiếu** | Kiểm tra toàn vẹn CRC32/cấu trúc; SHA-256 và đối chiếu hash tham chiếu |
| 🧾 | **Xuất báo cáo** | Danh mục hoặc kết quả giải nén ra CSV/TXT UTF-8, kèm hash, đích thực tế, trạng thái và thời gian có múi giờ |
| 🔐 | **Tạo ZIP mới** | ZIP thường hoặc ZIP AES-256 từ tệp đã chọn, không đụng tới nguồn |
| 🔤 | **Tên Unicode chuẩn** | Đọc đúng tên UTF-8 NFC/NFD thiếu cờ mã chữ, CP437 và trường Unicode Path |
| ⚡ | **Mở tệp lớn nhanh** | Liệt kê từ central directory, dựng chỉ mục nền, cache snapshot trong RAM; giao diện không treo với archive hàng trăm nghìn mục |
| 🌐 | **Song ngữ** | Tiếng Việt / English / Theo hệ thống cho giao diện, menu và hộp thoại |
| 🧩 | **Tích hợp Finder** | Menu chuột phải “Giải nén nhanh với VieZip”; đặt VieZip làm ứng dụng mặc định cho từng định dạng ngay trong Cài đặt |

## Định dạng hỗ trợ

| Định dạng | Duyệt, xem trước, giải nén | Kiểm tra toàn vẹn |
|---|---|---|
| ZIP (kể cả ZIP64) | ZIPFoundation tích hợp | Đọc toàn bộ dữ liệu, đối chiếu CRC32 và dung lượng từng mục |
| ZIP mã hóa (ZipCrypto / AES) | libarchive của hệ thống | libarchive của hệ thống |
| 7Z, CB7 | libarchive của hệ thống | libarchive của hệ thống |
| TAR, TGZ/GZ, TBZ2/BZ2, TXZ/XZ | libarchive của hệ thống | Cấu trúc/header (TAR không có checksum từng tệp) |
| RAR, CBR | Cần `lsar` / `unar` | libarchive của hệ thống |

> [!NOTE]
> Tạo ZIP AES-256 cần `7zz` hoặc `7z` cài bên ngoài. Mật khẩu khi tạo mới giới hạn ở 1–99 ký tự ASCII in được; ứng dụng báo rõ và không tự hạ xuống ZipCrypto.

## Build từ mã nguồn

### Yêu cầu

- macOS 26 trở lên
- Xcode bản hỗ trợ macOS 26 SDK
- Tùy chọn: `unar` (RAR), `7zip` (tạo ZIP AES-256) — ví dụ qua Homebrew:

```bash
brew install unar sevenzip
```

### Build

Mở `VieZip.xcodeproj` và chọn scheme **VieZip**, hoặc build Release bằng dòng lệnh:

```bash
xcodebuild -project VieZip.xcodeproj -scheme VieZip -configuration Release -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Để chạy bản build trên máy, ký cục bộ extension trước rồi tới ứng dụng bằng `codesign --sign -`. Khi build ở máy khác, chọn signing team phù hợp cho cả ứng dụng và extension. Bản phát hành dùng chữ ký ad-hoc; dự án chưa dùng Developer ID/notarization.

## Kiểm thử

Bản build 34 đạt **470/470 ca tự động** và **65/65 kiểm tra cấu trúc giao diện**:

| Bộ kiểm thử | Số ca | Lệnh |
|---|---:|---|
| Hồi quy lõi | 12 | `./scripts/check.sh` |
| Cài đặt | 190 | `zsh ./scripts/test-settings.sh` |
| Nghiệp vụ & lỗi | 115 | `./scripts/test-casework.sh` |
| Hàng tab gọn | 47 | `zsh ./scripts/test-compact-tabs.sh` |
| Tối ưu mở tệp, giải nén, tìm kiếm | 35 | `./scripts/test-open-optimization.sh` |
| Menu | 27 | `zsh ./scripts/test-menu.sh` |
| Unicode | 24 | `./scripts/test-unicode.sh` |
| Mở trực tiếp | 20 | `./scripts/test-direct-open.sh` |
| Bản địa hóa | — | `python3 ./scripts/validate-localization.py` |
| Cấu trúc giao diện | 65 | `python3 ./scripts/check-ui-structure.py` |

Các script compile lõi Swift cùng ZIPFoundation, tự tạo fixture riêng (không dùng hồ sơ thật) và tự xóa bản biên dịch kiểm thử khi chạy xong. Bộ nghiệp vụ cần Python 3, `7zz`/`7z` và `lsar`/`unar`. Đo hiệu năng mở tệp bằng `./scripts/benchmark-open.sh`.

Bằng chứng kiểm thử của từng đợt nằm trong [`docs/verification/`](docs/verification/), mới nhất là [`PARALLEL-20261222`](docs/verification/PARALLEL-20261222/).

## Cấu trúc dự án

```text
VieZip/
├── VieZip/                      Mã nguồn ứng dụng (Swift/SwiftUI)
│   ├── VieZipApp.swift          Điểm vào, menu, phím tắt, nhận tệp từ Finder
│   ├── ContentView.swift        Cửa sổ, tab, màn hình bắt đầu, điều phối hộp thoại
│   ├── Workspace.swift          Trạng thái tab, điều hướng, vị trí mở lại
│   ├── ArchiveModel.swift       Nội dung, chỉ mục, lựa chọn, tìm kiếm
│   ├── ArchiveReader.swift      Đọc ZIP native, ZIP mã hóa, RAR qua công cụ ngoài
│   ├── LibArchiveReader.swift   7Z/TAR qua libarchive hệ thống (stream, không cache cả tệp)
│   ├── ExtractionService.swift  Kế hoạch giải nén, xung đột, staging, hủy, kết quả
│   ├── CaseworkServices.swift   Kiểm tra toàn vẹn, SHA-256, xuất CSV/TXT, tạo ZIP
│   ├── BrowserPanels.swift      Cây thư mục, Xem trước/Thông tin, hộp giải nén
│   ├── SettingsView.swift       Cài đặt dạng thanh bên, Lưu/Hủy
│   ├── BrowserPreferences.swift Lựa chọn, tìm cài đặt, chuyển dữ liệu từ tên cũ
│   ├── DesignTokens.swift       Quy chuẩn cỡ chữ, khoảng cách, màu
│   ├── ZipFoundation/           Thư viện ZIP vendored
│   └── en.lproj, vi.lproj       Chuỗi giao diện song ngữ
├── FinderSync/                  Extension menu Finder (giải nén nhanh)
├── Tests/                       Mã kiểm thử Swift cho từng bộ
├── scripts/                     Script kiểm thử, tạo fixture, đóng gói và dọn bản cũ
├── docs/
│   ├── HuongDanSuDung.md        Hướng dẫn sử dụng
│   ├── PHAM_VI_CHOT_NGHIEP_VU.md Phạm vi nghiệp vụ đã chốt
│   ├── bao-cao/                 Báo cáo triển khai và đánh giá qua các build
│   ├── verification/            Bằng chứng kiểm thử theo từng đợt
│   └── images/                  Hình minh họa
├── AGENTS.md                    Quy ước build, phát hành và dọn dẹp
└── VieZip.xcodeproj             Target VieZip + FinderSyncExtension
```

## Phát hành và dọn dẹp

Quy ước chốt ngày 06/11/2026, nhắc lại ngày 19/11/2026 (chi tiết trong [AGENTS.md](AGENTS.md)):

1. Chỉ có **một bản chính thức** tại `/Applications/VieZip.app`, cùng bộ bàn giao của phiên bản đó: ZIP ứng dụng, ZIP mã nguồn và SHA-256.
2. Build và kiểm tra bản mới trước khi thay bản đang dùng.
3. Sau khi cài và kiểm tra, tạo gói bàn giao và tự dọn bản cũ:

```bash
python3 scripts/package-handoff.py
```

Xem trước kế hoạch dọn mà không thay đổi gì:

```bash
python3 scripts/release_maintenance.py
```

Bản cũ được chuyển vào Thùng rác kèm danh sách để khôi phục; không giữ bản rollback lâu dài. Mã nguồn, Git, tài liệu, bằng chứng kiểm thử, fixture và cài đặt người dùng luôn được giữ.

4. Đóng gói DMG từ bản chính thức và phát hành lên GitHub. Script kiểm tra mã nguồn khớp bản đã xác minh, so từng byte app trong DMG với bản cài, kiểm tra chữ ký, rồi gắn tag `v<phiên bản>-build<số>` và tạo Release kèm DMG, SHA-256 và hướng dẫn mở lần đầu:

```bash
python3 scripts/release-dmg.py --publish
```

Bỏ `--publish` để chỉ tạo và kiểm tra DMG trong `build/release/`. Cần commit và đẩy mã nguồn trước khi phát hành.

## Tài liệu

- 📘 [Hướng dẫn sử dụng](docs/HuongDanSuDung.md) (viết cho build 10; phần chức năng vẫn đúng, một số mô tả vị trí nút và tab đã cũ)
- 📌 [Phạm vi nghiệp vụ đã chốt](docs/PHAM_VI_CHOT_NGHIEP_VU.md)
- 📊 [Đánh giá tổng thể giao diện và thuật toán (build 25–28, 34)](docs/bao-cao/BAO_CAO_DANH_GIA_TONG_THE.md)
- 🗃️ Báo cáo theo build:
  [Thanh bên tinh gọn (10)](docs/bao-cao/BAO_CAO_SETTING_TINH_GON.md) ·
  [Cài đặt & ngôn ngữ (9)](docs/bao-cao/BAO_CAO_CAI_DAT_VA_NGON_NGU.md) ·
  [Tab gọn (8)](docs/bao-cao/BAO_CAO_TRIEN_KHAI_TAB_GON.md) ·
  [Menu (7)](docs/bao-cao/BAO_CAO_TRIEN_KHAI_MENU.md) ·
  [Tối ưu mở tệp (6)](docs/bao-cao/BAO_CAO_TOI_UU_MO_TEP.md) ·
  [Sửa Unicode (5)](docs/bao-cao/BAO_CAO_SUA_UNICODE.md) ·
  [Mở tệp trực tiếp (4)](docs/bao-cao/BAO_CAO_MO_TEP_TRUC_TIEP.md) ·
  [Kiểm thử nghiệp vụ (3)](docs/bao-cao/BAO_CAO_KIEM_THU_NGHIEP_VU.md) ·
  [Bản 1.0](docs/bao-cao/BAO_CAO_DIEU_CHINH.md)
- 🧭 [Đề xuất cấu trúc và giao diện ban đầu](docs/DE_XUAT_CAU_TRUC_VA_GIAO_DIEN.md)

## Lịch sử phiên bản

| Build | Ngày | Nội dung chính |
|---|---|---|
| **34** | 22/12/2026 | Giải nén và kiểm tra ZIP song song, tìm kiếm và lập chỉ mục nhanh hơn; cây thư mục xếp đúng thứ tự số, dung lượng thư mục đang chọn, nút “Hiện trong Finder” |
| 33 | 01/12/2026 | Mở lại đúng thư mục/tệp đã xem; màn hình bắt đầu mới với lưới thẻ “Tiếp tục duyệt” |
| 30–32 | 19/11/2026 | Kéo giãn lại vùng xem trước, sửa thanh công cụ, màn hình bắt đầu mới |
| 29 | 12/11/2026 | Đổi tên **ZipBrowser → VieZip**; tự chép cài đặt từ `com.example.ZipBrowser` |
| 25–28 | 12/11/2026 | Tối ưu hiệu suất mở/xem trước/tìm kiếm, chuẩn hóa giao diện, dọn mã |
| 17–24 | 12/11/2026 | Kéo mục ra Finder, hàng tab riêng dưới thanh công cụ, vùng Thông tin, chuẩn hóa ba kiểu xem |
| 11–16 | 11/11/2026 | Tối ưu mở tệp lớn, giao diện Liquid Glass (từ đây yêu cầu macOS 26) |
| 10 | 21/10/2026 | Cài đặt dạng thanh bên tinh gọn |
| 3–9 | 10–19/10/2026 | Nghiệp vụ, mở trực tiếp, Unicode, tối ưu mở tệp, menu, tab gọn, song ngữ |
| 1.0 | 08/10/2026 | Bản duyệt nội dung đầu tiên |

> Báo cáo và bằng chứng trước build 29 giữ tên ZipBrowser như lịch sử.
