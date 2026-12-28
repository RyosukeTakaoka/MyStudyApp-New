import ActivityKit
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
    var goalMinutes: Int { didSet { defaults.set(goalMinutes, forKey: "goalMinutes"); goalChanged(oldValue != goalMinutes) } }
    /// 1日に集中したい時間（分）。平日と土日で分ける。
    var weekdayFocusMinutes: Int {
        didSet { defaults.set(weekdayFocusMinutes, forKey: "weekdayFocusMinutes"); goalChanged(oldValue != weekdayFocusMinutes) }
    }
    var weekendFocusMinutes: Int {
        didSet { defaults.set(weekendFocusMinutes, forKey: "weekendFocusMinutes"); goalChanged(oldValue != weekendFocusMinutes) }
    }
    /// 上の3つの目標を最後に直した時刻（ミリ秒）と、まだサーバーに送っていないしるし
    private(set) var goalsUpdated: Int64 { didSet { defaults.set(goalsUpdated, forKey: "goalsUpdated") } }
    var goalsNeedSync: Bool { didSet { defaults.set(goalsNeedSync, forKey: "goalsNeedSync") } }
    /// 予定が始まる5分前の知らせ
    var remindBeforeOn: Bool { didSet { defaults.set(remindBeforeOn, forKey: "remindBeforeOn") } }
    /// 予定から10分ずれた時の知らせ
    var remindLateOn: Bool { didSet { defaults.set(remindLateOn, forKey: "remindLateOn") } }
    /// アプリからのひとこと（通知がオンの時だけ届く）。時刻は0時からの分。
    var voiceOn: Set<VoiceKind> { didSet { defaults.set(voiceOn.map(\.rawValue).sorted(), forKey: "voiceOn") } }
    var morningMinutes: Int { didSet { defaults.set(morningMinutes, forKey: "morningMinutes") } }
    var weekMinutes: Int { didSet { defaults.set(weekMinutes, forKey: "weekMinutes") } }
    var eveningMinutes: Int { didSet { defaults.set(eveningMinutes, forKey: "eveningMinutes") } }
    /// 週のタスクの知らせを予約した時刻。届いた日は、夜の知らせを休むために使う。
    var weekNotices: [Date] { didSet { defaults.set(weekNotices, forKey: "weekNotices") } }
    /// 日の画面の、1時間の高さ。2本の指で変える。
    var hourHeight: Double { didSet { defaults.set(hourHeight, forKey: "hourHeight") } }
    /// 画面の動きを少なくする
    var reducesMotion: Bool { didSet { defaults.set(reducesMotion, forKey: "reducesMotion") } }
    /// AIが、予定と実際の記録を読めるようにする
    var sharesWithAI: Bool { didSet { defaults.set(sharesWithAI, forKey: "sharesWithAI") } }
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
    /// この端末で始めたタイマー。知らせとロック画面の札は、始めた端末にだけ出す。
    var localTimers: Set<UUID> { didSet { defaults.set(localTimers.map(\.uuidString), forKey: "localTimers") } }
    /// 前の版が、計っている途中の予定を書いていた場所
    var oldActiveBlockID: UUID? { didSet { defaults.set(oldActiveBlockID?.uuidString, forKey: "activeBlockID") } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        didPassLogin = defaults.bool(forKey: "didPassLogin")
        didOnboard = defaults.bool(forKey: "didOnboard")
        didSeeGuide = defaults.bool(forKey: "didSeeGuide")
        goalMinutes = defaults.object(forKey: "goalMinutes") as? Int ?? 23 * 60
        weekdayFocusMinutes = defaults.object(forKey: "weekdayFocusMinutes") as? Int ?? 4 * 60
        weekendFocusMinutes = defaults.object(forKey: "weekendFocusMinutes") as? Int ?? 8 * 60
        remindBeforeOn = defaults.bool(forKey: "remindBeforeOn")
        remindLateOn = defaults.bool(forKey: "remindLateOn")
        voiceOn = defaults.stringArray(forKey: "voiceOn").map { Set($0.compactMap(VoiceKind.init)) } ?? Self.allVoices
        morningMinutes = defaults.object(forKey: "morningMinutes") == nil ? Self.morning : defaults.integer(forKey: "morningMinutes")
        weekMinutes = defaults.object(forKey: "weekMinutes") == nil ? Self.week : defaults.integer(forKey: "weekMinutes")
        eveningMinutes = defaults.object(forKey: "eveningMinutes") == nil ? Self.evening : defaults.integer(forKey: "eveningMinutes")
        weekNotices = defaults.array(forKey: "weekNotices") as? [Date] ?? []
        reducesMotion = defaults.bool(forKey: "reducesMotion")
        hourHeight = defaults.object(forKey: "hourHeight") as? Double ?? 120
        sharesWithAI = defaults.bool(forKey: "sharesWithAI")
        // 前の版で目標を変えていた人の分も、はじめてログインした時に送る
        goalsUpdated = defaults.object(forKey: "goalsUpdated") as? Int64 ?? (defaults.object(forKey: "goalMinutes") == nil ? 0 : 1)
        goalsNeedSync = defaults.object(forKey: "goalsNeedSync") as? Bool ?? true
        aiChoice = defaults.string(forKey: "aiChoice").flatMap(AIChoice.init)
        // 前の版で「ふりかえりに出す」だった人は、予定に入れていなかったので「入れない」にする
        if defaults.string(forKey: "calendarPlace") == "review" { defaults.set(false, forKey: "calendarOn") }
        defaults.removeObject(forKey: "calendarPlace")
        calendarOn = defaults.bool(forKey: "calendarOn")
        notificationsOn = defaults.bool(forKey: "notificationsOn")
        lockScreenTimerOn = defaults.object(forKey: "lockScreenTimerOn") as? Bool ?? true
        focusHintOn = defaults.bool(forKey: "focusHintOn")
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        lastMorningDay = defaults.object(forKey: "lastMorningDay") as? Date
        lastWrapDay = defaults.object(forKey: "lastWrapDay") as? Date
        localTimers = Set((defaults.stringArray(forKey: "localTimers") ?? []).compactMap(UUID.init))
        oldActiveBlockID = defaults.string(forKey: "activeBlockID").flatMap(UUID.init)
    }

    private static let allVoices = Set(VoiceKind.allCases)
    private static let morning = 8 * 60, week = 17 * 60, evening = 21 * 60 + 30

    /// ひとことの時刻
    subscript(voice: VoiceKind) -> Int {
        get {
            switch voice {
            case .morning: morningMinutes
            case .week: weekMinutes
            case .evening: eveningMinutes
            }
        }
        set {
            switch voice {
            case .morning: morningMinutes = newValue
            case .week: weekMinutes = newValue
            case .evening: eveningMinutes = newValue
            }
        }
    }

    /// 夜中の 0:30 などは、次の日の時刻として数える（朝5時まで）
    func goal(on day: Date) -> Date {
        Cal.time(goalMinutes + (goalMinutes < 5 * 60 ? 24 * 60 : 0), on: day)
    }

    func focusGoal(on day: Date) -> TimeInterval {
        TimeInterval(Cal.calendar.isDateInWeekend(day) ? weekendFocusMinutes : weekdayFocusMinutes) * 60
    }

    private func goalChanged(_ isNew: Bool) {
        guard isNew else { return }
        goalsUpdated = max(Date.now.milliseconds, goalsUpdated + 1)
        goalsNeedSync = true
    }

    /// ほかの端末で変えた目標を入れる
    func applyGoals(finish: Int, weekday: Int, weekend: Int, updated: Int64) -> Bool {
        guard goalsNeedSync ? updated > goalsUpdated : updated != goalsUpdated else { return false }
        goalMinutes = finish
        weekdayFocusMinutes = weekday
        weekendFocusMinutes = weekend
        goalsUpdated = updated
        goalsNeedSync = false
        return true
    }

    func reset() {
        didPassLogin = false
        didOnboard = false
        didSeeGuide = false
        goalMinutes = 23 * 60
        weekdayFocusMinutes = 4 * 60
        weekendFocusMinutes = 8 * 60
        remindBeforeOn = false
        remindLateOn = false
        voiceOn = Self.allVoices
        morningMinutes = Self.morning
        weekMinutes = Self.week
        eveningMinutes = Self.evening
        weekNotices = []
        reducesMotion = false
        hourHeight = 120
        sharesWithAI = false
        aiChoice = nil
        calendarOn = false
        notificationsOn = false
        lockScreenTimerOn = true
        focusHintOn = false
        appearance = .system
        lastMorningDay = nil
        lastWrapDay = nil
        localTimers = []
        goalsUpdated = 0
        goalsNeedSync = true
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

/// 読みこんだ予定を、どこに出すか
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
                  // iPhoneとiPadで同じになる方の番号
                  let identifier = event.calendarItemExternalIdentifier ?? event.eventIdentifier,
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
    private static let timerPrefix = "timer-end-"
    private static let planPrefix = "plan-"
    private static var center: UNUserNotificationCenter { .current() }

    static func requestAccess() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func scheduleTimerEnd(_ block: PlanBlock, after seconds: TimeInterval, next: PlanBlock?) {
        guard seconds > 1 else { return }
        add(timerPrefix + block.id.uuidString, after: seconds, title: "「\(block.title)」の予定時間になりました",
            body: next.map { "つぎは \($0.title)（\(Fmt.time($0.start))）です。" } ?? "今日の予定はこれで最後です。")
    }

    static func cancelTimerEnd(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [timerPrefix + id.uuidString])
    }

    static func cancelEverything() { center.removeAllPendingNotificationRequests() }

    /// 予定の知らせと、アプリからのひとことを、まとめて入れ直す
    static func replacePlanReminders(_ reminders: [Reminder]) async {
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(planPrefix) || $0.hasPrefix(VoiceNotice.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for reminder in reminders { add(reminder.id, after: reminder.date.timeIntervalSince(AppClock.now), title: reminder.title, body: reminder.body) }
    }

    private static func add(_ id: String, after seconds: TimeInterval, title: String, body: String) {
        guard seconds > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
    }
}

// MARK: - ロック画面とダイナミックアイランド

/// タイマー1つにつき、札を1枚出す。
@MainActor
enum LiveActivityService {
    typealias State = TimerActivityAttributes.ContentState

    private static func cards(_ id: UUID) -> [Activity<TimerActivityAttributes>] {
        Activity<TimerActivityAttributes>.activities.filter { $0.attributes.blockID == id.uuidString }
    }

    static func show(_ state: State, for id: UUID) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // 予定の終わりを staleDate にすると、アプリが閉じていても、その時刻に「つぎの予定」の表示へ入れかわる
        let content = ActivityContent(state: state, staleDate: state.pausedRemaining == nil ? state.endsAt : nil)
        let current = cards(id).filter { $0.activityState == .active || $0.activityState == .stale }
        if current.isEmpty {
            _ = try? Activity.request(attributes: TimerActivityAttributes(blockID: id.uuidString), content: content)
        } else {
            Task { for card in current { await card.update(content) } }
        }
    }

    /// 終わったあと少しの間だけ「つぎは…」を残して消える。
    static func finish(_ state: State, for id: UUID) {
        let content = ActivityContent(state: state, staleDate: nil)
        let current = cards(id)
        Task {
            for card in current { await card.end(content, dismissalPolicy: .after(Date().addingTimeInterval(10 * 60))) }
        }
    }

    static func remove(_ id: UUID) {
        let current = cards(id)
        Task { for card in current { await card.end(nil, dismissalPolicy: .immediate) } }
    }

    /// `keeping` にない札を消す。前の版が出した札や、ほかの端末で終わったタイマーの札も片づく。
    static func removeAll(keeping: Set<UUID> = []) {
        let kept = Set(keeping.map(\.uuidString))
        let current = Activity<TimerActivityAttributes>.activities.filter { card in
            (card.activityState == .active || card.activityState == .stale) && !kept.contains(card.attributes.blockID ?? "")
        }
        Task { for card in current { await card.end(nil, dismissalPolicy: .immediate) } }
    }
}

// MARK: - 端末の中の、かぎのかかる場所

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
