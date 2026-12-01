import AppKit
import SwiftUI

/// Quy chuẩn giao diện dùng chung: mọi cỡ chữ cố định, khoảng cách, bo góc, độ cao hàng và cỡ hộp thoại
/// đặt ở đây. `scripts/check-ui-structure.py` (quy tắc D1) cấm `.system(size:)` ở các tệp khác,
/// để cửa sổ chính, bảng, cột, lưới và Cài đặt không trôi dần về những giá trị lẻ.
enum UI {
    /// Thang khoảng cách 4 điểm.
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        /// Lề trong các vùng của cửa sổ (cây, inspector, thanh đáy).
        static let pane: CGFloat = 12
        /// Lề của hộp thoại.
        static let sheet: CGFloat = 20
    }

    enum Radius {
        static let card: CGFloat = 10
        static let badge: CGFloat = 6
    }

    /// Độ cao hàng của bảng/cột theo mật độ trong Cài đặt.
    enum Row {
        static let compact: CGFloat = 24
        static let comfortable: CGFloat = 30
        static func height(compact isCompact: Bool) -> CGFloat { isCompact ? compact : comfortable }
    }

    /// Hàng tab: viên nang 32 điểm trong hàng 40; số đo nằm ở `TabStripMetrics` (kiểm thử được).
    enum Tabs {
        static let rowHeight: CGFloat = 40
        static let capsuleHeight = CGFloat(TabStripMetrics.capsuleHeight)
        static let itemHeight = CGFloat(TabStripMetrics.itemHeight)
        static let buttonSize = CGFloat(TabStripMetrics.buttonSize)
        static let overflowWidth = CGFloat(TabStripMetrics.overflowWidth)
    }

    /// Thanh đáy dạng viên nang.
    enum Bar {
        static let height: CGFloat = 32
    }

    /// Cỡ hộp thoại: biểu mẫu và xem nhanh.
    enum Sheet {
        static let formWidth: CGFloat = 560
        static let quickLook = CGSize(width: 720, height: 560)
        static let password: CGFloat = 340
    }

    enum Typeface {
        /// Tiêu đề tab (cỡ chữ thân của macOS).
        static func tabTitle(selected: Bool) -> Font { .body.weight(selected ? .semibold : .regular) }
        /// Tiêu đề cột/nhóm nhỏ (cột trong chế độ Cột, nhóm Cài đặt).
        static let columnHeader = Font.subheadline.weight(.semibold)
        static let columnCount = Font.subheadline
        /// Đường dẫn ở thanh đáy.
        static func crumb(current: Bool) -> Font { .callout.weight(current ? .semibold : .regular) }
        static let crumbSeparator = Font.caption.weight(.semibold)
        static let smallControl = Font.caption.weight(.medium)
        /// Danh sách/cột theo "Cỡ chữ danh sách" trong Cài đặt.
        static func browser(_ size: Double) -> Font { .system(size: size) }
        /// Biểu tượng lớn của trạng thái trống và hộp thoại.
        static let dialogIcon = Font.system(size: 22)
        static let previewPromptIcon = Font.system(size: 36)
        static let directoryIcon = Font.system(size: 48)
        static let selectionIcon = Font.system(size: 32)
    }

    /// Màn hình bắt đầu theo bố cục mở đầu của ViePDF (01/12/2026): đầu trang + lưới thẻ "Tiếp tục duyệt".
    enum Start {
        static let sectionGap: CGFloat = 32
        static let titleGap: CGFloat = 20
        static let padding = EdgeInsets(top: 24, leading: 40, bottom: 32, trailing: 40)
        static let appIcon: CGFloat = 44
        static let cardRadius: CGFloat = 14
        static let tile: CGFloat = 40
        static let cardMinWidth: CGFloat = 210
        static let thumbHeight: CGFloat = 200
        static let gridSpacing: CGFloat = 28
        static let gridRowSpacing: CGFloat = 32
        static let dropMinHeight: CGFloat = 170
        static let dropIcon: CGFloat = 44
        static let dropTextWidth: CGFloat = 340
        static let removeButton: CGFloat = 24
        static let stepBadge: CGFloat = 28
        static let singleColumnMaxWidth: CGFloat = 620
        static let backgroundTint: Double = 0.035

        static let title = Font.system(size: 20, weight: .semibold)
        static let subtitle = Font.system(size: 13)
        static let pageTitle = Font.system(size: 24, weight: .bold)
        static let cardTitle = Font.system(size: 15, weight: .semibold)
        static let cardDetail = Font.system(size: 13)
        static let cardIcon = Font.system(size: 44, weight: .light)
        static let detail = Font.system(size: 12)
        static let stepTitle = Font.system(size: 14, weight: .semibold)
        static let badgeText = Font.system(size: 10, weight: .bold)
        static let tileIcon = Font.system(size: 19, weight: .regular)
        static let stepNumber = Font.system(size: 13, weight: .bold)

        /// Nhãn định dạng trong danh sách gần đây: nền nhạt + chữ đậm màu, đủ tương phản ở cả hai chế độ.
        static func badgeColors(_ kind: String) -> (background: Color, foreground: Color) {
            switch kind {
            case "RAR": return (dynamic(0xF0E9FF, 0x3A2F52), dynamic(0x6B3FD1, 0xC9AEFF))
            case "7Z": return (dynamic(0xFFF0E3, 0x4A3423), dynamic(0xB4520A, 0xFFC089))
            case "TAR", "GZ": return (dynamic(0xE2F6F0, 0x1F3F37), dynamic(0x0B7A5C, 0x7FE0C4))
            default: return (dynamic(0xE6F0FF, 0x243A57), dynamic(0x0A5AD6, 0x8CC0FF))
            }
        }

        private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                               blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
        }
    }

    /// Cài đặt giữ đúng cỡ chữ đã được duyệt (đặt tên ở đây, không đổi giá trị).
    enum SettingsType {
        static let badge = Font.system(size: 10)
        static let detail = Font.system(size: 11)
        static let note = Font.system(size: 12)
        static let group = Font.system(size: 12, weight: .medium)
        static let title = Font.system(size: 13, weight: .medium)
        static let languageIcon = Font.system(size: 23)
    }
}
