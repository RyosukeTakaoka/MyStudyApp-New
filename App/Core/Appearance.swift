import UIKit

/// 画面の明るさ
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "iPhoneに合わせる"
        case .light: "ライト"
        case .dark: "ダーク"
        }
    }

    /// ウインドウごと変えるので、開いている設定の画面もその場で変わる。
    @MainActor
    func apply() {
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}
