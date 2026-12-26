import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// 色はここだけで決める。実際 = 青、いま・のびた分 = オレンジ、予定 = 点線のグレー。
enum Palette {
    static let background = pair(0xF2F2F7, 0x000000)
    static let timerBackground = pair(0xF2F2F7, 0x111114)
    static let card = pair(0xFFFFFF, 0x1C1C1E)
    /// 灰色のボタンと箱
    static let fill = pair(0xE5E5EA, 0x2C2C2E)
    static let line = pair(0xD5D5DB, 0x3A3A3C)
    /// 説明の文字
    static let secondary = pair(0x68686E, 0x8E8E93)
    static let plan = pair(0xC7C7CC, 0x48484A)
    static let planDash = pair(0x8E8E93, 0x636366)
    /// ボタンや棒の青（ぬり）と、その上の説明の文字
    static let actual = pair(0x2F5FE0, 0x2F5FE0)
    static let onActual = pair(0xE8EEFC, 0xE8EEFC)
    /// 細い線や輪に使う青
    static let actualBright = pair(0x2F5FE0, 0x5B8CFF)
    /// 青い文字
    static let actualText = pair(0x2450C8, 0x8FB0FF)
    static let over = pair(0xC24E08, 0xFF8A3D)
    /// オレンジのぬりの上の文字
    static let onOver = pair(0xFFFFFF, 0x000000)
    /// タイマーが動いている行のぬり。ほかの意味では使わない。
    static let runningRow = pair(0xDFE8FF, 0x16213D)

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .light ? light : dark) })
    }
}

/// ロゴ。点線の輪（予定）・青い線（実際）・オレンジの点（いま）だけで描く。
/// 120×120 の座標で考えて、置かれた大きさに合わせて拡大する。
struct LogoMark: View {
    var arc: CGFloat = 1
    var dot: CGFloat = 1
    /// 小さく出す時は点線をやめる（ロゴの決まり）
    var isSmall = false

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 120
            ZStack {
                Circle()
                    .stroke(
                        Palette.plan,
                        style: StrokeStyle(
                            lineWidth: (isSmall ? 4 : 6) * s,
                            lineCap: .round,
                            dash: isSmall ? [] : [6 * s, 8 * s]
                        )
                    )
                    .frame(width: 88 * s, height: 88 * s)
                Circle()
                    .trim(from: 0, to: arc * 300 / 360)
                    .stroke(Palette.actual, style: StrokeStyle(lineWidth: 12 * s, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 88 * s, height: 88 * s)
                Circle()
                    .fill(Palette.over)
                    .frame(width: 18 * s, height: 18 * s)
                    .scaleEffect(dot)
                    .offset(x: -38.1 * s, y: -22 * s)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
