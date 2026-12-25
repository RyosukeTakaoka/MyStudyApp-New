import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// 決定版デザインの色。実際 = 青、のびた分 = オレンジ、予定 = 点線のグレー。
enum Palette {
    static let background = Color.black
    static let timerBackground = Color(hex: 0x111114)
    static let card = Color(hex: 0x1C1C1E)
    static let track = Color(hex: 0x232327)
    static let line = Color(hex: 0x2C2C2E)
    static let pending = Color(hex: 0x3A3A3C)
    static let plan = Color(hex: 0x48484A)
    static let planDash = Color(hex: 0x636366)
    static let actual = Color(hex: 0x2F5FE0)
    static let actualBright = Color(hex: 0x5B8CFF)
    static let actualText = Color(hex: 0x8FB0FF)
    static let onActual = Color(hex: 0xE8EEFC)
    static let runningRow = Color(hex: 0x16213D)
    static let runningTrack = Color(hex: 0x2C3A60)
    static let over = Color(hex: 0xFF8A3D)
    static let secondary = Color(hex: 0xAEAEB2)
    static let tertiary = Color(hex: 0x8E8E93)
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
