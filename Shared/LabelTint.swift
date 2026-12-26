import SwiftUI

/// ラベルの色。ぬり（白い文字をのせる）と、点・線・文字に使う色の組。
enum LabelTint: String, Codable, CaseIterable, Identifiable {
    case blue, purple, pink, red, green, teal, navy, olive, brown, gray

    var id: String { rawValue }

    /// 予定と実際の箱のぬり。明るい画面でも暗い画面でも同じ。
    var solid: Color { Palette.pair(hex.light, hex.light) }
    /// 点・線・小さい文字
    var color: Color { Palette.pair(hex.light, hex.dark) }

    var name: String {
        switch self {
        case .blue: "青"
        case .purple: "むらさき"
        case .pink: "ピンク"
        case .red: "赤"
        case .green: "緑"
        case .teal: "青緑"
        case .navy: "こい水色"
        case .olive: "黄緑"
        case .brown: "茶色"
        case .gray: "グレー"
        }
    }

    private var hex: (light: UInt32, dark: UInt32) {
        switch self {
        case .blue: (0x2F5FE0, 0x7FA5FF)
        case .purple: (0x6650D8, 0xA99BFF)
        case .pink: (0xB82E68, 0xFF7EB0)
        case .red: (0xB3352F, 0xFF8A80)
        case .green: (0x157A4C, 0x3DDC97)
        case .teal: (0x0A6B7B, 0x3DC9DC)
        case .navy: (0x2F6A8C, 0x7DB4D4)
        case .olive: (0x5F7324, 0xB5C95A)
        case .brown: (0x7A6552, 0xC2AA96)
        case .gray: (0x66666B, 0xA0A0A6)
        }
    }
}
