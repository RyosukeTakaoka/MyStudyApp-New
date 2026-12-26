import Foundation
import Observation

/// ログインしている端末どうしで、同じ中身にする。送って、受け取って、しおり（`cursor`）を進める。
@MainActor @Observable
final class SyncEngine {
    enum Status: Equatable { case idle, working, failed }
    private(set) var status: Status = .idle
    private(set) var lastSuccess: Date?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var needsAnotherRound = false
    private static let chunk = 200

    init(defaults: UserDefaults) {
        self.defaults = defaults
        lastSuccess = defaults.object(forKey: "syncLast") as? Date
    }

    /// ここまで受け取った、というしおり
    private var cursor: Int64 {
        get { defaults.object(forKey: "syncCursor") as? Int64 ?? 0 }
        set { defaults.set(newValue, forKey: "syncCursor") }
    }

    /// ほかの端末の変更が入ったら true。ログインしていなければ何もしない。
    @discardableResult
    func run(store: ScheduleStore, settings: AppSettings, account: AccountStore) async -> Bool {
        guard let user = account.server?.id else { return false }
        guard status != .working else {
            needsAnotherRound = true
            return false
        }
        status = .working
        var didChange = false
        do {
            if defaults.string(forKey: "syncUser") != user {
                // はじめてこのアカウントに入った。端末にあるものと、サーバーにあるものを合わせる。
                store.markEverythingUnsent()
                settings.goalsNeedSync = true
                cursor = 0
                defaults.set(user, forKey: "syncUser")
            }
            var isMoreComing = true
            while isMoreComing || needsAnotherRound {
                needsAnotherRound = false
                let all = try store.pendingRecords() + Self.prefs(settings)
                let sending = Array(all.prefix(Self.chunk))
                let reply = try await account.exchange(since: cursor, records: sending.map(\.json))
                guard account.server?.id == user else { break }
                store.markSent(sending)
                if sending.contains(where: { $0.kind == .prefs && $0.updated == settings.goalsUpdated }) { settings.goalsNeedSync = false }
                let incoming = (reply["records"] as? [[String: Any]] ?? []).compactMap(SyncRecord.init(json:))
                if store.apply(incoming) { didChange = true }
                for record in incoming where record.kind == .prefs {
                    guard let data = record.value(PrefsData.self) else { continue }
                    if settings.applyGoals(finish: data.finish, weekday: data.weekday, weekend: data.weekend, updated: record.updated) { didChange = true }
                }
                cursor = (reply["cursor"] as? NSNumber)?.int64Value ?? cursor
                isMoreComing = reply["more"] as? Bool == true || all.count > sending.count
            }
            lastSuccess = .now
            defaults.set(lastSuccess, forKey: "syncLast")
            status = .idle
        } catch {
            status = .failed
        }
        return didChange
    }

    /// いま動いている同期が終わるまで待つ（長くても20秒）
    func waitUntilIdle() async {
        for _ in 0..<100 where status == .working { try? await Task.sleep(for: .seconds(0.2)) }
    }

    /// このアプリでログインして、同期したことがある。ログアウトしても、サーバーには残っている。
    var hasServerData: Bool { defaults.string(forKey: "syncUser") != nil }

    func reset() {
        for key in ["syncCursor", "syncUser", "syncLast"] { defaults.removeObject(forKey: key) }
        lastSuccess = nil
        status = .idle
    }

    private static func prefs(_ settings: AppSettings) throws -> [SyncRecord] {
        guard settings.goalsNeedSync, settings.goalsUpdated > 0 else { return [] }
        return [try SyncRecord(kind: .prefs, id: "goals", updated: settings.goalsUpdated,
                               value: PrefsData(finish: settings.goalMinutes, weekday: settings.weekdayFocusMinutes, weekend: settings.weekendFocusMinutes))]
    }
}
