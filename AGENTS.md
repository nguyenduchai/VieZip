# VieZip — quy ước làm việc

## Chỉ giữ một bản chính thức

Người dùng chốt quy ước này ngày 06/11/2026, áp dụng cho các lần build VieZip sau này:

- Bản chạy chính thức duy nhất là `/Applications/VieZip.app`.
- Ứng dụng đổi tên từ ZipBrowser thành VieZip ở build 29 (12/11/2026). `/Applications/ZipBrowser.app`, gói `ZipBrowser-*` và dữ liệu biên dịch của tên cũ là bản cũ của cùng ứng dụng, được `scripts/release_maintenance.py` dọn như các bản cũ khác. Miền cài đặt `com.example.ZipBrowser` là dữ liệu người dùng, giữ lại.
- Chỉ giữ bộ bàn giao của phiên bản chính thức mới nhất: ZIP ứng dụng, ZIP mã nguồn và SHA-256. Hai ZIP này thuộc cùng một phiên bản, không phải hai bản cài khác nhau.
- Build và kiểm tra bản mới trước khi thay bản đang dùng. Kiểm tra phù hợp với thay đổi, Release của app và extension, chữ ký, mã nguồn tương ứng và các gói bàn giao. Không dọn bản đang dùng trước khi bản thay thế đạt kiểm tra.
- Sau khi cập nhật và kiểm tra thành công, dọn các bản app cũ/bản thử, gói bàn giao cũ, bản sao nguồn sinh tạm và dữ liệu biên dịch riêng của VieZip. Không giữ bản rollback lâu dài. Quy tắc này thay cho quy ước cũ giữ build 8/9 để quay lại.
- Dùng `python3 scripts/package-handoff.py` để tạo gói mới; script lấy số phiên bản/build từ bản cài, kiểm tra gói rồi tự dọn bản cũ. Có thể xem kế hoạch riêng bằng `python3 scripts/release_maintenance.py`; chỉ dùng `--apply` khi gói hiện tại đã được xác minh.
- Các bản bị dọn được chuyển vào Thùng rác, có danh sách nguồn/đích để khôi phục. Không tự làm trống Thùng rác.
- Mã nguồn hiện hành, Git, tài liệu, bằng chứng kiểm thử, fixture, archive người dùng và cài đặt ứng dụng phải được giữ. Không dùng quy tắc xóa rộng theo đuôi `.zip` hoặc tên chứa `old` trên thư mục người dùng.
- Không đóng cưỡng bức ứng dụng hay tác vụ build đang chạy. Commit/push theo mục “Tự động đẩy lên GitHub” bên dưới.

Người dùng nhắc lại ngày 19/11/2026: **mỗi lần build xong là dọn sạch bản cũ**, kể cả các bản build thử, app thử dựng tạm để khoanh lỗi và bản biên dịch kiểm thử. Không để lại bản build nào ngoài bản chính thức và bộ bàn giao mới nhất:

- Sau khi cài và kiểm tra bản mới, chạy `python3 scripts/package-handoff.py` (tự dọn), hoặc `python3 scripts/release_maintenance.py --apply` nếu gói hiện tại đã được xác minh. Script dọn cả `build/DerivedData`, DerivedData mặc định của Xcode (`~/Library/Developer/Xcode/DerivedData/VieZip-*`, `ZipBrowser-*`) và các bản cũ khác.
- Nếu build xong nhưng không cài (bản thử, khoanh lỗi), cũng dọn `build/DerivedData` và mọi app thử trong scratchpad trước khi kết thúc, sau khi đóng các phiên chạy thử do mình mở.
- `scripts/check.sh` và mọi `scripts/test-*.sh` tự xóa bản biên dịch kiểm thử khi chạy xong (thư mục `viezip-*-build` trong TMPDIR, `build/open-checks`).

Dùng `build/DerivedData` cho các build mới để tránh phát sinh thêm nhiều thư mục biên dịch ngoài dự án. Các script sinh tạm trong `build/` có thể thuộc phiên bản cũ; ưu tiên công cụ được quản lý trong `scripts/` và quy tắc này.

## Phát hành DMG trên GitHub

Người dùng chốt ngày 02/12/2026: phát hành công khai tại `https://github.com/nguyenduchai/VieZip`, **ký ad-hoc, không notarize** (không dùng Apple Developer Program trả phí), giữ bundle ID `com.example.VieZip`, build và phát hành bằng script trên máy (không dùng GitHub Actions).

- Sau khi `package-handoff.py` đạt, chạy `python3 scripts/release-dmg.py` để tạo DMG từ `/Applications/VieZip.app` vào `build/release/`; thêm `--publish` để gắn tag `v<phiên bản>-build<số>` và tạo GitHub Release. Script tự chuyển DMG cũ vào Thùng rác.
- Chỉ phát hành khi mã nguồn đã commit và đẩy lên `origin`; tag phải trỏ đúng commit chứa mã của bản cài.
- Ghi chú phát hành phải giữ hướng dẫn mở lần đầu (Quyền riêng tư & Bảo mật → Vẫn mở, hoặc `xattr -dr com.apple.quarantine`), vì Gatekeeper từ chối app ad-hoc.

## Tự động đẩy lên GitHub và chốt build

Người dùng chốt ngày 02/12/2026, thay cho quy tắc cũ “không commit/push nếu chưa được yêu cầu”:

- **Mỗi chỉnh sửa hoàn chỉnh đều được commit và đẩy lên GitHub ngay**, không cần hỏi lại: `python3 scripts/push-github.py -m "Tiêu đề" [-m "Thân"]`. Script commit mọi thay đổi, đẩy nhánh làm việc và đưa `main` tới cùng commit (chỉ fast-forward, không force-push); dừng lại nếu origin có commit mới chưa kéo về, nếu có tệp trông như bí mật hoặc tệp lớn hơn 50 MB.
- Chỉ đẩy khi thay đổi đã xong và qua kiểm tra phù hợp (ví dụ `scripts/check.sh` khi sửa mã); không đẩy trạng thái dở dang hoặc build hỏng.
- **Chốt build** (sau khi build mới đạt kiểm tra và đã ghi `release-validation.json`, `automated-summary.json`, `final-source-sha256.json` vào `docs/verification/<THƯ-MỤC>/`, rồi đẩy lên): chạy `python3 scripts/finalize-build.py`. Script làm trọn chuỗi: cổng kiểm tra → build Release, ký ad-hoc trong TMPDIR → thay `/Applications/VieZip.app` (bản cũ vào Thùng rác kèm `restore-map.json`) → `package-handoff.py` (gói bàn giao mới nhất, dọn mọi bản cũ, DerivedData) → `push-github.py` → `release-dmg.py --publish` (DMG mới nhất lên GitHub Releases, DMG cũ vào Thùng rác). Chạy lại được nếu một bước sau lỗi: bước cài được bỏ qua khi bản cài đã đúng build.
- `python3 scripts/finalize-build.py --dry-run` chỉ build, ký và kiểm tra trong TMPDIR rồi tự xóa `build/DerivedData`; không cài, không đẩy.
- Nếu VieZip đang mở, `finalize-build.py` dừng lại và nhờ người dùng thoát app; không đóng cưỡng bức.
- Thay đổi chỉ là tài liệu/README không cần chốt build; chỉ đẩy lên bằng `push-github.py`.
