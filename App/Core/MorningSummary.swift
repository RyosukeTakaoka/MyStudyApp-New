import Foundation

/// まとめの画面を開く相手
struct SummaryTarget: Identifiable, Equatable {
    let day: Date
    /// 朝に自動で出した「きのうのまとめ」
    var isMorning = false
    var id: Date { day }
}

/// その日はじめて開いた時に、前の日のまとめを1回だけ出すきまり。
enum MorningSummary {
    /// 1日の区切りは朝4時
    static func logicalDay(_ now: Date) -> Date {
        Cal.startOfDay(now.addingTimeInterval(-4 * 3600))
    }

    /// 裏に残していたアプリを、次の日（朝4時から）にはじめて開いたかどうか。その時は、開いた時の動きをもう一度見せる。
    static func isNewDay(since opened: Date, now: Date) -> Bool { logicalDay(opened) < logicalDay(now) }

    /// 前の日のまとめを出すなら、その日を返す。`last` が空なら入れた最初の日なので出さない。
    static func dayToShow(last: Date?, now: Date, hasPlans: (Date) -> Bool) -> Date? {
        let today = logicalDay(now)
        guard let last, last < today else { return nil }
        let yesterday = Cal.adding(days: -1, to: today)
        return hasPlans(yesterday) ? yesterday : nil
    }
}
