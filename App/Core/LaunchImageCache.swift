import Foundation

/// iPhoneが覚えている古い起動画面を、版が変わった最初の起動で1回だけ消す。
enum LaunchImageCache {
    static func clearAfterUpdate(defaults: UserDefaults = .standard) {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] ?? "")-\(info?["CFBundleVersion"] ?? "")"
        guard defaults.string(forKey: "launchImageVersion") != version else { return }
        defaults.set(version, forKey: "launchImageVersion")
        let folder = URL.libraryDirectory.appending(path: "SplashBoard")
        // まだ作られていない時は、消すものがないだけなので何もしない
        try? FileManager.default.removeItem(at: folder)
    }
}
