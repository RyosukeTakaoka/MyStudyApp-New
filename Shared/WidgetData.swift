import Foundation

/// アプリがウィジェットに渡す中身。アプリとウィジェットの両方から読める置き場（App Group）に書く。
/// 時間がたつと変わる所（終わる時刻・残り時間）は、ウィジェットがこの中身から計算する。
struct WidgetData: Codable, Equatable {
    struct Plan: Codable, Equatable, Identifiable {
        var id: UUID
        var title: String
        var tint: LabelTint
        var start: Date
        var end: Date
        var isTimeless: Bool
        var isDone: Bool
        /// まだ始めていない
        var isPending: Bool
        /// 食事や移動などをのぞいた予定
        var isFocus: Bool
        /// 夜の睡眠
        var isNight: Bool
        /// 計り終わっている分の合計
        var counted: TimeInterval
        /// いま計っている分が始まった時刻
        var runningSince: Date?
        var isActive: Bool

        var planned: TimeInterval { end.timeIntervalSince(start) }
        var hasLength: Bool { planned >= 60 }
        var isPaused: Bool { isActive && runningSince == nil }
        func elapsed(at now: Date) -> TimeInterval { counted + max(0, runningSince.map { now.timeIntervalSince($0) } ?? 0) }
        func remaining(at now: Date) -> TimeInterval { hasLength ? planned - elapsed(at: now) : 0 }
    }

    struct Day: Codable, Equatable {
        var day: Date
        var planned: TimeInterval
        var actual: TimeInterval
        var over: TimeInterval
    }

    struct WeekTask: Codable, Equatable, Identifiable {
        var id: UUID
        var title: String
        var tint: LabelTint
        var count: Int
        var done: Int
    }

    /// 今日から1週間ぶんの予定（時刻順）
    var plans: [Plan]
    var goalMinutes: Int
    var week: [Day]
    var weekPercent: Int?
    var weekTasks: [WeekTask]

    // MARK: 計算

    /// 週が変わったのに、まだアプリが開かれていない時は、前の週の数字を「今週」として出さない。
    func fresh(at now: Date) -> WidgetData {
        let monday = Cal.mondayWeekStart(now)
        guard let first = week.first?.day, first != monday else { return self }
        var new = self
        new.week = (0..<7).map { Day(day: Cal.adding(days: $0, to: monday), planned: 0, actual: 0, over: 0) }
        new.weekPercent = nil
        new.weekTasks = []
        return new
    }

    func plans(on day: Date) -> [Plan] { plans.filter { Cal.isSameDay($0.start, day) } }
    func timed(on day: Date) -> [Plan] { plans(on: day).filter { !$0.isTimeless } }
    var active: [Plan] { plans.filter(\.isActive) }

    /// 今日が終わる時刻。アプリの「今日の終わり」と同じ計算。
    func dayEnd(at now: Date) -> Date? {
        let flow = timed(on: now).filter { !$0.isNight }
        return ScheduleEngine.dayEnd(flow.map { Slot(id: $0.id, start: $0.start, end: $0.end, isPending: $0.isPending) },
                                     remaining: active.map { $0.remaining(at: now) },
                                     canBeLate: Set(flow.filter(\.isFocus).map(\.id)), now: now)
    }

    /// いまの予定（時間内のもの）
    func current(at now: Date) -> Plan? { timed(on: now).last { !$0.isDone && $0.start <= now && now < $0.end } }
    func next(after now: Date) -> Plan? { timed(on: now).first { $0.isPending && $0.start > now } }

    // MARK: 置き場

    static let group = "group.com.ryosuketakaoka.MyStudyApp.v2"
    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "widgets.json")
    }

    static func read() -> WidgetData? {
        file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(WidgetData.self, from: $0) }
    }

    /// 前と同じ中身なら、何もせずに false を返す。
    func write() -> Bool {
        guard let file = Self.file, self != Self.read(), let data = try? JSONEncoder().encode(self) else { return false }
        // ロック中でもウィジェットが読めるように、最初にロックを解除したあとはいつでも読める形で置く
        return (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}
