import Foundation
import SwiftData

/// 予定がどこから来たか。`ai` は、専用URLを通してAIから届いた予定。
enum PlanSource: String {
    case manual, calendar, ai
}

/// 予定1つ。`updatedAt` と `deletedAt` は、あとでサーバーと同期する時に使う。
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
    var isPending: Bool { !isDone && sessions.isEmpty }
    var slot: Slot { Slot(id: id, start: start, end: end, isPending: isPending) }

    func actualDuration(at now: Date) -> TimeInterval {
        sessions.reduce(0) { $0 + max(0, ($1.end ?? now).timeIntervalSince($1.start)) }
    }

    /// 終わった予定の一言。記録が無ければ出さない。
    var remark: String? {
        guard isDone, let first = sessions.map(\.start).min(), sessions.allSatisfy({ $0.end != nil }) else { return nil }
        return ScheduleEngine.remark(plannedStart: start, plannedDuration: plannedDuration,
                                     actualStart: first, actualDuration: actualDuration(at: first))
    }

    func over(at now: Date) -> TimeInterval {
        max(0, actualDuration(at: now) - plannedDuration)
    }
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
