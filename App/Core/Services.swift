import ActivityKit
import AuthenticationServices
import EventKit
import Foundation
import Observation
import Security
import UserNotifications

// MARK: - 設定

@MainActor @Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var didPassLogin: Bool { didSet { defaults.set(didPassLogin, forKey: "didPassLogin") } }
    var didSeeGuide: Bool { didSet { defaults.set(didSeeGuide, forKey: "didSeeGuide") } }
    var didOnboard: Bool { didSet { defaults.set(didOnboard, forKey: "didOnboard") } }
    /// 1日を終えたい時刻（0時からの分）
    var goalMinutes: Int { didSet { defaults.set(goalMinutes, forKey: "goalMinutes") } }
    /// 1日に集中したい時間（分）。平日と土日で分ける。
    var weekdayFocusMinutes: Int { didSet { defaults.set(weekdayFocusMinutes, forKey: "weekdayFocusMinutes") } }
    var weekendFocusMinutes: Int { didSet { defaults.set(weekendFocusMinutes, forKey: "weekendFocusMinutes") } }
    /// 予定が始まる5分前の知らせ
    var remindBeforeOn: Bool { didSet { defaults.set(remindBeforeOn, forKey: "remindBeforeOn") } }
    var aiChoice: AIChoice? { didSet { defaults.set(aiChoice?.rawValue, forKey: "aiChoice") } }
    var calendarOn: Bool { didSet { defaults.set(calendarOn, forKey: "calendarOn") } }
    var notificationsOn: Bool { didSet { defaults.set(notificationsOn, forKey: "notificationsOn") } }
    var lockScreenTimerOn: Bool { didSet { defaults.set(lockScreenTimerOn, forKey: "lockScreenTimerOn") } }
    var focusHintOn: Bool { didSet { defaults.set(focusHintOn, forKey: "focusHintOn") } }
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    /// 朝のまとめを最後に確かめた日。空なら、この機能を入れた最初の日。
    var lastMorningDay: Date? { didSet { defaults.set(lastMorningDay, forKey: "lastMorningDay") } }
    /// 「おつかれさまでした」を最後に見た日。動きは1日に1回だけ。
    var lastWrapDay: Date? { didSet { defaults.set(lastWrapDay, forKey: "lastWrapDay") } }
    /// 計っている途中の予定。アプリが閉じられても続きから計れるように残す。
    var activeBlockID: UUID? { didSet { defaults.set(activeBlockID?.uuidString, forKey: "activeBlockID") } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        didPassLogin = defaults.bool(forKey: "didPassLogin")
        didOnboard = defaults.bool(forKey: "didOnboard")
        didSeeGuide = defaults.bool(forKey: "didSeeGuide")
        goalMinutes = defaults.object(forKey: "goalMinutes") as? Int ?? 23 * 60
        weekdayFocusMinutes = defaults.object(forKey: "weekdayFocusMinutes") as? Int ?? 4 * 60
        weekendFocusMinutes = defaults.object(forKey: "weekendFocusMinutes") as? Int ?? 8 * 60
        remindBeforeOn = defaults.bool(forKey: "remindBeforeOn")
        aiChoice = defaults.string(forKey: "aiChoice").flatMap(AIChoice.init)
        calendarOn = defaults.bool(forKey: "calendarOn")
        notificationsOn = defaults.bool(forKey: "notificationsOn")
        lockScreenTimerOn = defaults.object(forKey: "lockScreenTimerOn") as? Bool ?? true
        focusHintOn = defaults.bool(forKey: "focusHintOn")
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        lastMorningDay = defaults.object(forKey: "lastMorningDay") as? Date
        lastWrapDay = defaults.object(forKey: "lastWrapDay") as? Date
        activeBlockID = defaults.string(forKey: "activeBlockID").flatMap(UUID.init)
    }

    /// 夜中の 0:30 などは、次の日の時刻として数える（朝5時まで）
    func goal(on day: Date) -> Date {
        Cal.time(goalMinutes + (goalMinutes < 5 * 60 ? 24 * 60 : 0), on: day)
    }

    func focusGoal(on day: Date) -> TimeInterval {
        TimeInterval(Cal.calendar.isDateInWeekend(day) ? weekendFocusMinutes : weekdayFocusMinutes) * 60
    }

    func reset() {
        didPassLogin = false
        didOnboard = false
        didSeeGuide = false
        goalMinutes = 23 * 60
        weekdayFocusMinutes = 4 * 60
        weekendFocusMinutes = 8 * 60
        remindBeforeOn = false
        aiChoice = nil
        calendarOn = false
        notificationsOn = false
        lockScreenTimerOn = true
        focusHintOn = false
        appearance = .system
        lastMorningDay = nil
        lastWrapDay = nil
        activeBlockID = nil
    }
}

enum AIChoice: String, CaseIterable, Identifiable {
    case claude, chatgpt, other, later
    var id: String { rawValue }
    var label: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .other: "ほかのAI"
        case .later: "あとでつなぐ"
        }
    }
}

// MARK: - iPhoneのカレンダー（読むだけ）

@MainActor
final class CalendarReader {
    private let store = EKEventStore()

    var isAuthorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func plans(from: Date, to: Date) -> [IncomingPlan] {
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard !event.isAllDay, event.status != .canceled, event.startDate >= from,
                  let identifier = event.eventIdentifier,
                  event.endDate > event.startDate,
                  event.endDate.timeIntervalSince(event.startDate) < 24 * 3600,
                  !Self.isDeclined(event) else { return nil }
            // くり返しの予定は、同じIDが毎回出てくるので日時を足して区別する
            let id = event.hasRecurrenceRules
                ? "\(identifier)|\(Int(event.occurrenceDate.timeIntervalSince1970))" : identifier
            return IncomingPlan(externalID: id, title: event.title ?? "予定", start: event.startDate, end: event.endDate)
        }
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }
}

// MARK: - 通知

enum NotificationService {
    private static let timerID = "timer-end"

    static func requestAccess() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func scheduleTimerEnd(title: String, after seconds: TimeInterval, next: PlanBlock?) {
        guard seconds > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "「\(title)」の予定時間になりました"
        content.body = next.map { "つぎは \($0.title)（\(Fmt.time($0.start))）です。" } ?? "今日の予定はこれで最後です。"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: timerID, content: content, trigger: trigger))
    }

    static func cancelTimerEnd() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [timerID])
    }

    private static let planPrefix = "plan-"

    /// 始まる5分前の知らせを、まとめて入れ直す
    static func replacePlanReminders(_ plans: [(id: UUID, title: String, start: Date)]) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix(planPrefix) })
            for plan in plans {
                let seconds = plan.start.addingTimeInterval(-5 * 60).timeIntervalSinceNow
                guard seconds > 1 else { continue }
                let content = UNMutableNotificationContent()
                content.title = "5分後に「\(plan.title)」"
                content.body = "\(Fmt.time(plan.start)) に始まります。"
                content.sound = .default
                center.add(UNNotificationRequest(identifier: planPrefix + plan.id.uuidString, content: content,
                                                 trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
            }
        }
    }
}

// MARK: - ロック画面とダイナミックアイランド

@MainActor
enum LiveActivityService {
    typealias State = TimerActivityAttributes.ContentState

    static func show(_ state: State) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // 予定の終わりを staleDate にすると、アプリが閉じていても、その時刻に「つぎの予定」の表示へ入れかわる
        let content = ActivityContent(state: state, staleDate: state.pausedRemaining == nil ? state.endsAt : nil)
        let current = Activity<TimerActivityAttributes>.activities
        if current.isEmpty {
            _ = try? Activity.request(attributes: TimerActivityAttributes(), content: content)
        } else {
            Task { for activity in current { await activity.update(content) } }
        }
    }

    /// 終わったあと少しの間だけ「つぎは…」を残して消える。
    static func finish(_ state: State) {
        let content = ActivityContent(state: state, staleDate: nil)
        let current = Activity<TimerActivityAttributes>.activities
        Task {
            for activity in current {
                await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(10 * 60)))
            }
        }
    }

    static func removeAll() {
        let current = Activity<TimerActivityAttributes>.activities
        Task { for activity in current { await activity.end(nil, dismissalPolicy: .immediate) } }
    }
}

// MARK: - アカウント

@MainActor @Observable
final class AccountStore {
    private var appleUserID: String?
    private var appleName: String?
    private var google: GoogleAccount?
    /// Googleのボタンを出せるか
    private(set) var canUseGoogle = false
    @ObservationIgnored private let service = GoogleSignIn()
    @ObservationIgnored private let isDemo: Bool

    init(isDemo: Bool) {
        self.isDemo = isDemo
        guard !isDemo else {
            canUseGoogle = true
            return
        }
        appleUserID = Keychain.read("appleUserID")
        appleName = Keychain.read("appleUserName")
        google = Keychain.read("googleAccount").flatMap { try? JSONDecoder().decode(GoogleAccount.self, from: Data($0.utf8)) }
    }

    var isSignedIn: Bool { appleUserID != nil || google != nil }
    var name: String? { google?.label ?? appleName }
    var isGoogle: Bool { google != nil }
    var methodLabel: String { isGoogle ? "Google" : "Apple" }

    // MARK: Google

    func checkGoogle() async {
        guard !isDemo else { return }
        canUseGoogle = await service.isAvailable()
    }

    /// `openBrowser` は、ログインの画面を開いて、戻ってきたリンクを返す。
    func signInWithGoogle(openBrowser: (URL) async throws -> URL) async throws {
        let verifier = GoogleSignIn.makeVerifier()
        let back = try await openBrowser(service.startURL(verifier: verifier))
        let account = try await service.finish(back, verifier: verifier)
        signOut()
        save(account)
    }

    private func save(_ account: GoogleAccount) {
        google = account
        if let data = try? JSONEncoder().encode(account) { Keychain.write("googleAccount", String(decoding: data, as: UTF8.self)) }
    }

    /// サーバーにあるアカウントを消す。Appleでログインした人の情報は端末の中だけなので、何もしない。
    func deleteFromServer() async throws {
        guard var account = google else { return }
        let tokens = try await service.accessToken(for: account)
        account.refreshToken = tokens.refresh
        save(account)
        try await service.deleteAccount(token: tokens.access)
    }

    // MARK: Apple

    func signIn(_ credential: ASAuthorizationAppleIDCredential) {
        signOut()
        appleUserID = credential.user
        Keychain.write("appleUserID", credential.user)
        // 名前は、はじめてログインした時の1回しか渡されない
        if let parts = credential.fullName {
            let formatted = PersonNameComponentsFormatter().string(from: parts)
            if !formatted.isEmpty {
                appleName = formatted
                Keychain.write("appleUserName", formatted)
            }
        }
    }

    func signOut() {
        let old = google
        appleUserID = nil
        appleName = nil
        google = nil
        guard !isDemo else { return }
        Keychain.delete("appleUserID")
        Keychain.delete("appleUserName")
        Keychain.delete("googleAccount")
        // サーバーに残るログインの記録も消す。通信できなくても、この端末からはもうログアウトしている。
        if let old {
            Task { [service] in
                guard let token = try? await service.accessToken(for: old).access else { return }
                try? await service.signOut(token: token)
            }
        }
    }

    /// 設定アプリで「Appleでサインイン」をやめていたら、こちらもログアウトする。
    func checkStillValid() async {
        guard let appleUserID, !isDemo else { return }
        let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: appleUserID)
        if state == .revoked { signOut() }
    }
}

enum Keychain {
    private static func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "MyStudyApp.account", kSecAttrAccount: key]
    }

    static func read(_ key: String) -> String? {
        var query = query(key)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ key: String, _ value: String) {
        delete(key)
        var query = query(key)
        query[kSecValueData] = Data(value.utf8)
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
