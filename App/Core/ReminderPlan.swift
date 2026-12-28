import Foundation

/// 予約する通知1つ
struct Reminder: Equatable {
    let id: String
    let date: Date
    let title: String
    let body: String
}

/// 予定についての知らせを、いつ・何と出すかの計算
enum ReminderPlan {
    struct Options {
        /// 始まる5分前
        var before = true
        /// 予定から10分ずれた時
        var late = true
    }

    static let lead: TimeInterval = 5 * 60
    static let lateness: TimeInterval = 10 * 60

    /// `focus` は、食事や移動などをのぞいた予定の番号。ずれた時の知らせは、これにだけ出す。
    /// iPhoneが1つのアプリに許す予約は64件まで。ひとこと（1週間で14件まで）とタイマーの分を残して、早い順に `limit` 件にする。
    static func make(_ blocks: [PlanBlock], focus: Set<UUID>, options: Options, now: Date, limit: Int = 40) -> [Reminder] {
        var reminders: [Reminder] = []
        for block in blocks where !block.isTimeless && !block.isDone && block.deletedAt == nil {
            if options.before, block.isPending {
                reminders.append(Reminder(id: "plan-\(block.id)", date: block.start.addingTimeInterval(-lead),
                                          title: "5分後に「\(block.title)」", body: "\(Fmt.time(block.start)) に始まります。"))
            }
            // 動いている間は、ずれがふえないので知らせない
            if options.late, focus.contains(block.id), block.isPending || block.isPaused {
                // のこりをいま始めると、ちょうど10分おくれて終わる時刻
                let date = block.start.addingTimeInterval(block.actualDuration(at: now) + lateness)
                guard date < block.end else { continue }
                reminders.append(Reminder(id: "plan-late-\(block.id)", date: date, title: "予定から10分ずれています",
                                          body: block.isPaused ? "「\(block.title)」は一時停止中です。いま再開すると、10分うしろで終わります。"
                                              : "「\(block.title)」をいま始めると、10分うしろで終わります。"))
            }
        }
        return Array(reminders.filter { $0.date > now.addingTimeInterval(1) }.sorted { $0.date < $1.date }.prefix(limit))
    }
}
