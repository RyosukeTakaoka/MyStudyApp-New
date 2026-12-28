import Foundation
import UserNotifications

/// アプリからのひとこと（朝・週のタスク・夜）。どれも、アプリの中の数字だけで文を作る。
enum VoiceKind: String, CaseIterable, Identifiable {
    case morning, week, evening
    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: "朝のひとこと"
        case .week: "週のタスク"
        case .evening: "夜のふりかえり"
        }
    }

    /// 設定に出す、届く文の例
    var example: String {
        switch self {
        case .morning: "「今日は22:05に終わります」"
        case .week: "「英単語、今週あと2回です」\n今日やらないと間に合わない日だけ"
        case .evening: "「今日は4つのうち3つできました」"
        }
    }
}

/// いつ・何と話しかけるかの計算。1日に2回までにする。
enum VoiceNotice {
    /// 1日ぶんの材料
    struct Day {
        let day: Date
        /// 時刻のある予定（夜の睡眠をのぞく）
        let flow: [PlanBlock]
        /// 時刻なしもふくめた、食事や移動などをのぞいた予定
        let focus: [PlanBlock]
        let goals: [Goal]
    }

    struct Goal {
        let title: String
        let count: Int
        let filled: Int
    }

    static let prefix = "voice-"
    /// 開かない日が続いても、話しかけるのは1週間先まで。予定のない朝は、3日目まで。
    static let days = 7
    private static let emptyDays = 3

    static func kind(of id: String) -> VoiceKind? {
        guard id.hasPrefix(prefix) else { return nil }
        return id.split(separator: "-").dropFirst().first.flatMap { VoiceKind(rawValue: String($0)) }
    }

    /// `days` は今日から順に。`weekSentToday` は、週のタスクの知らせが今日もう届いているかどうか。
    static func make(_ days: [Day], times: [VoiceKind: Int], weekSentToday: Bool, now: Date) -> [Reminder] {
        days.enumerated().flatMap { index, day -> [Reminder] in
            func reminder(_ kind: VoiceKind, _ text: (Date) -> (String, String)?) -> Reminder? {
                guard let minutes = times[kind] else { return nil }
                let date = Cal.time(minutes, on: day.day)
                guard date > now.addingTimeInterval(1), let (title, body) = text(date) else { return nil }
                return Reminder(id: "\(prefix)\(kind.rawValue)-\(Cal.key(day.day))", date: date, title: title, body: body)
            }
            let morning = reminder(.morning) { self.morning(day, at: $0, saysEmpty: index <= emptyDays) }
            let week = index == 0 && weekSentToday ? nil : reminder(.week) { _ in self.week(day) }
            // 3つ重なる日は、夜を休む
            let isFull = times[.morning] != nil && (week != nil || index == 0 && weekSentToday)
            let evening = isFull ? nil : reminder(.evening) { self.evening(day, at: $0) }
            return [morning, week, evening].compactMap { $0 }
        }
    }

    private static func morning(_ day: Day, at date: Date, saysEmpty: Bool) -> (String, String)? {
        if let end = ScheduleEngine.dayEnd(day.flow.map(\.slot), remaining: [], canBeLate: Set(day.focus.map(\.id)), now: date) {
            let first = day.flow.filter { $0.isPending && $0.start >= date }.min { $0.start < $1.start }
            return ("今日は\(Fmt.time(end))に終わります",
                    first.map { "最初は\(Fmt.time($0.start))の「\($0.title)」です。" } ?? "ひらくと、いまの予定が見られます。")
        }
        let tasks = day.focus.filter { $0.isTimeless && !$0.isDone }
        if let task = tasks.first { return ("今日やることは\(tasks.count)つです", "まずは「\(task.title)」からどうですか？") }
        guard saysEmpty, day.flow.isEmpty, day.focus.isEmpty else { return nil }
        return ("今日の予定がまだありません", "1つ入れると、何時に終わるかが分かります。")
    }

    /// 今日やらないと、今週の回数に間に合わなくなる日だけ
    private static func week(_ day: Day) -> (String, String)? {
        let left = 7 - Cal.mondayIndex(day.day)
        let tight = day.goals.filter { $0.count - $0.filled >= left }
        guard let goal = tight.max(by: { $0.count - $0.filled < $1.count - $1.filled }) else { return nil }
        let rest = goal.count - goal.filled
        let body = rest > left ? "今日、1回だけやっておきませんか？" : left == 1 ? "今日やると、今週の\(goal.count)回がそろいます。" : "今日やると間に合います。"
        return ("\(goal.title)、今週あと\(rest)回です", tight.count > 1 ? "\(body)ほかに\(tight.count - 1)つあります。" : body)
    }

    private static func evening(_ day: Day, at date: Date) -> (String, String)? {
        guard !day.focus.isEmpty else { return nil }
        let done = day.focus.filter(\.isDone).count
        let rest = day.focus.filter { !$0.isDone }.sorted { $0.start < $1.start }
        guard let first = rest.first else { return ("今日の予定は、ぜんぶできました", "おつかれさまでした。1日のまとめが見られます。") }
        // まだこれからの予定だけが残っている時
        if rest.allSatisfy({ !$0.isTimeless && $0.end > date }) {
            return ("今日の予定は、あと\(rest.count)つです", "「\(first.title)」は\(Fmt.time(first.end))までです。")
        }
        guard done > 0 else { return ("今日はどうでしたか？", "予定が\(rest.count)つありました。できたものに、しるしを付けましょう。") }
        return ("今日は\(day.focus.count)つのうち\(done)つできました",
                rest.count == 1 ? "残りの「\(first.title)」は、次の日にまわせます。" : "残りの\(rest.count)つは、次の日にまわせます。")
    }
}

/// 通知を押して開いた時に、その話の画面へつなぐ。
final class NoticeTap: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeTap()

    /// async の書き方だと、終わりの合図が画面の外の場所から送られて、押した時に落ちる。合図は必ずメインで送る。
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let kind = response.actionIdentifier == UNNotificationDefaultActionIdentifier ? VoiceNotice.kind(of: response.notification.request.identifier) : nil
        DispatchQueue.main.async {
            if let kind { MainActor.assumeIsolated { AppModel.main.open(kind) } }
            completionHandler()
        }
    }
}
