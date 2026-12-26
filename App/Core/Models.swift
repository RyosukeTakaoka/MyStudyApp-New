import Foundation
import SwiftData

/// 予定がどこから来たか。`ai` は、専用URLを通してAIから届いた予定。
enum PlanSource: String {
    case manual, calendar, ai
}

/// 予定1つ。`updatedAt`・`deletedAt`・`needsSync` は、ログインした端末どうしで同じ中身にするために使う。
@Model
final class PlanBlock {
    @Attribute(.unique) var id: UUID
    var title: String
    /// どの日の予定か（その日の0時）。日付をまたいで終わる予定も、始まった日に入れる。
    var day: Date
    var start: Date
    var end: Date
    var sourceRaw: String
    var externalID: String?
    /// アプリの中で時刻や名前を変えた予定。カレンダーを読み直しても上書きしない。
    var isEdited: Bool
    var isDone: Bool
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    /// 時刻を決めていない「やること」。`start` はその日の0時、`end` は 0時＋めやすの長さ（決めなければ同じ）。
    var isTimeless: Bool = false
    var note: String = ""
    /// この予定を終えると1つ進む、今週のタスク
    var goalID: UUID?
    /// タイマーを始めた時刻。完了か終了を押すまで入っている（一時停止中も）。いくつの予定に同時に入っていてもよい。
    var activeSince: Date?
    /// くり返しから作った予定の、もとの決まり
    var repeatID: UUID?
    /// まだサーバーに送っていない変更がある
    var needsSync: Bool = true
    @Relationship(deleteRule: .cascade, inverse: \ActualSession.block)
    var sessions: [ActualSession]

    init(title: String, start: Date, end: Date, day: Date, source: PlanSource = .manual, externalID: String? = nil) {
        id = UUID()
        self.title = title
        self.day = day
        self.start = start
        self.end = end
        sourceRaw = source.rawValue
        self.externalID = externalID
        isEdited = false
        isDone = false
        createdAt = .now
        updatedAt = .now
        sessions = []
    }

    var plannedDuration: TimeInterval { end.timeIntervalSince(start) }
    /// 長さを決めていない「やること」は、のびた・残りを数えない
    var hasLength: Bool { plannedDuration >= 60 }
    var isPending: Bool { !isDone && sessions.isEmpty }
    /// タイマーが動いているか、一時停止中
    var isActive: Bool { activeSince != nil }
    var isPaused: Bool { isActive && !sessions.contains { $0.end == nil } }
    var slot: Slot { Slot(id: id, start: start, end: end, isPending: isPending) }

    func actualDuration(at now: Date) -> TimeInterval {
        sessions.reduce(0) { $0 + max(0, ($1.end ?? now).timeIntervalSince($1.start)) }
    }

    /// 終わった予定の一言。記録が無ければ出さない。
    var remark: String? {
        guard isDone, let first = sessions.map(\.start).min(), sessions.allSatisfy({ $0.end != nil }) else { return nil }
        if isTimeless { return "\(Fmt.duration(actualDuration(at: first))) かかった" }
        return ScheduleEngine.remark(plannedStart: start, plannedDuration: plannedDuration,
                                     actualStart: first, actualDuration: actualDuration(at: first))
    }

    /// 予定の長さの残り。のびるとマイナスになる。長さを決めていない時は 0。
    func remaining(at now: Date) -> TimeInterval {
        hasLength ? plannedDuration - actualDuration(at: now) : 0
    }

    func over(at now: Date) -> TimeInterval {
        hasLength ? max(0, actualDuration(at: now) - plannedDuration) : 0
    }

    /// 予定の時間がもう過ぎたか。時刻のない「やること」は、その日が終わるまで待つ。
    func isDue(at now: Date) -> Bool {
        isTimeless ? Cal.adding(days: 1, to: day) <= now : end <= now
    }
}

extension PlanBlock {
    /// カレンダーから読んだだけで、まだこのアプリでは何もしていない
    var isOnlyImported: Bool { sourceRaw == PlanSource.calendar.rawValue && updatedAt.timeIntervalSince1970 <= 0 }

    /// カレンダーから無くなったので、画面から外してある。このアプリで消した予定（`updatedAt` も新しくなる）とは分ける。
    var isGoneFromCalendar: Bool { deletedAt.map { $0 > updatedAt } ?? false }

    func markAsImported() {
        updatedAt = Date(timeIntervalSince1970: 0)
        needsSync = false
    }
}

extension [PlanBlock] {
    /// 時刻のある予定
    var timed: [PlanBlock] { filter { !$0.isTimeless } }
    /// 時刻のない「やること」
    var tasks: [PlanBlock] { filter(\.isTimeless).sorted { $0.createdAt < $1.createdAt } }
}

/// 実際に使った時間。一時停止すると1つ閉じ、再開すると新しく1つ増える。
@Model
final class ActualSession {
    @Attribute(.unique) var id: UUID
    var start: Date
    /// いま計っている間は nil
    var end: Date?
    var block: PlanBlock?

    init(start: Date, end: Date? = nil) {
        id = UUID()
        self.start = start
        self.end = end
    }
}

/// 今週のタスク。1回できるたびに、しるしが1つ付く。
@Model
final class WeekGoal {
    @Attribute(.unique) var id: UUID
    var title: String
    /// 月曜日の0時
    var week: Date
    var count: Int
    /// 直接押して付けた数。予定とつないだ分は、予定の「できた」から数える。
    var checked: Int
    var createdAt: Date
    var updatedAt: Date = Date.distantPast
    var deletedAt: Date?
    var needsSync: Bool = true

    init(title: String, week: Date, count: Int) {
        id = UUID()
        self.title = title
        self.week = week
        self.count = count
        checked = 0
        createdAt = .now
        updatedAt = .now
    }
}

/// その日のひとことメモ
@Model
final class DayNote {
    @Attribute(.unique) var day: Date
    var text: String
    var updatedAt: Date = Date.distantPast
    var needsSync: Bool = true

    init(day: Date, text: String) {
        self.day = day
        self.text = text
        updatedAt = .now
    }
}

/// くり返す予定の決まり。ここから、8週間先までの予定を作っておく。
@Model
final class RepeatRule {
    @Attribute(.unique) var id: UUID
    var title: String
    /// 月曜 = 1、火曜 = 2、水曜 = 4 … と足した数
    var weekdayBits: Int
    /// 0時からの分。時刻なしなら 0。
    var startMinutes: Int
    var lengthMinutes: Int
    var isTimeless: Bool
    var note: String
    var firstDay: Date
    /// この日からは作らない
    var endDay: Date?
    var updatedAt: Date
    var needsSync: Bool = true

    init(id: UUID = UUID(), title: String, weekdays: Set<Int>, startMinutes: Int, lengthMinutes: Int, isTimeless: Bool, note: String, firstDay: Date) {
        self.id = id
        self.title = title
        weekdayBits = Self.bits(weekdays)
        self.startMinutes = startMinutes
        self.lengthMinutes = lengthMinutes
        self.isTimeless = isTimeless
        self.note = note
        self.firstDay = firstDay
        updatedAt = .now
    }

    /// 0 が月曜、6 が日曜
    var weekdays: Set<Int> { Set((0..<7).filter { weekdayBits & (1 << $0) != 0 }) }
    static func bits(_ weekdays: Set<Int>) -> Int { weekdays.reduce(0) { $0 | (1 << $1) } }
}
