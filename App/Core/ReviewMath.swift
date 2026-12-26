import Foundation

/// 24時間の円に描く、1つの区間。時刻は0時からの分。
struct RingSegment: Identifiable, Equatable {
    let id: UUID
    let title: String
    let tint: LabelTint
    let start: Double
    let end: Double
    /// 同じ時間に2つ動いていた時に、輪を分けるための番号
    var lane = 0

    var minutes: Int { max(1, Int((end - start).rounded())) }
}

enum RingMath {
    /// その日の0時から24時までに切りそろえる。30秒より短いものは描かない。
    static func clipped(_ start: Date, _ end: Date, to day: Date) -> (start: Double, end: Double)? {
        let from = max(0, start.timeIntervalSince(day) / 60)
        let to = min(1440, end.timeIntervalSince(day) / 60)
        return to - from >= 0.5 ? (from, to) : nil
    }

    /// 円の中心から見た向き（右が +x、下が +y）を、上が0時の時計回りの分に直す
    static func minute(dx: Double, dy: Double) -> Double {
        let degrees = atan2(dy, dx) * 180 / .pi + 90
        return (degrees + 360).truncatingRemainder(dividingBy: 360) / 360 * 1440
    }

    static func clock(_ minute: Double) -> String {
        let total = Int(minute)
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }
}

/// 予定の時間の中で、記録がなかった時間。3分より短いすき間は数えない。
enum IdleMath {
    typealias Span = (start: Date, end: Date)
    static let shortest: TimeInterval = 3 * 60

    static func idle(plans: [Span], sessions: [Span], until now: Date) -> TimeInterval {
        let windows = merged(plans.map { ($0.start, min($0.end, now)) })
        let busy = merged(sessions)
        return windows.reduce(0) { total, window in
            var cursor = window.start
            var sum: TimeInterval = 0
            for span in busy where span.end > window.start && span.start < window.end {
                let gap = span.start.timeIntervalSince(cursor)
                if gap >= shortest { sum += gap }
                cursor = max(cursor, min(span.end, window.end))
            }
            let rest = window.end.timeIntervalSince(cursor)
            return total + sum + (rest >= shortest ? rest : 0)
        }
    }

    private static func merged(_ spans: [Span]) -> [Span] {
        spans.filter { $0.end > $0.start }.sorted { $0.start < $1.start }.reduce(into: [Span]()) { result, span in
            if let last = result.last, span.start <= last.end {
                result[result.count - 1].end = max(last.end, span.end)
            } else {
                result.append(span)
            }
        }
    }
}

/// 「このペースなら、いつ終わるか」。月のふりかえりで使う。
struct MonthPace: Equatable {
    /// 予定が入っている最後の日
    let lastDay: Date
    /// 今の進み方で、全部が終わる日。進みがほとんど無い時は nil。
    let finishDay: Date?
    let lateDays: Int
    /// 間に合わせるために、1日にふやす分（5分きざみ）
    let extraPerDay: Int

    /// `planned` は月の予定の全部、`due` はここまでの予定、`achieved` はそのうちできた分
    static func compute(firstDay: Date, lastDay: Date, today: Date, planned: TimeInterval, due: TimeInterval, achieved: TimeInterval) -> MonthPace? {
        // これからの予定が無い月は、先のことを言えない
        guard due > 0, planned > due, lastDay > today else { return nil }
        let days = (Cal.calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0) + 1
        let rate = min(1, achieved / due)
        let restDays = max(1, Cal.calendar.dateComponents([.day], from: today, to: lastDay).day ?? 1)
        let extra = Int(((due - achieved) / 60 / Double(restDays) / 5).rounded(.up)) * 5
        guard rate >= 0.1 else { return MonthPace(lastDay: lastDay, finishDay: nil, lateDays: 0, extraPerDay: extra) }
        let late = Int((Double(days) / rate).rounded(.up)) - days
        return MonthPace(lastDay: lastDay, finishDay: Cal.adding(days: late, to: lastDay), lateDays: late, extraPerDay: late > 0 ? extra : 0)
    }
}
