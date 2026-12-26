import CryptoKit
import Foundation

/// 「いま」。デモと画面テストでは時刻をずらして使うので、アプリの中では Date() を直接使わない。
enum AppClock {
    nonisolated(unsafe) static var offset: TimeInterval = 0
    static var now: Date { Date().addingTimeInterval(offset) }
    /// ロック画面など、本物の時計で動く所へ渡す時に使う。
    static func real(_ date: Date) -> Date { date.addingTimeInterval(-offset) }
}

enum Cal {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ja_JP")
        return calendar
    }

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }
    static func isSameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    static func adding(days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date)!
    }

    static func adding(months: Int, to date: Date) -> Date {
        calendar.date(byAdding: .month, value: months, to: date)!
    }

    static func time(_ minutes: Int, on day: Date) -> Date {
        calendar.date(byAdding: .minute, value: minutes, to: startOfDay(day))!
    }

    static func minutes(of date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }

    /// ふりかえりの週は月曜はじまり
    static func mondayWeekStart(_ date: Date) -> Date {
        let weekday = calendar.component(.weekday, from: date)
        return adding(days: -((weekday + 5) % 7), to: startOfDay(date))
    }

    /// 月曜が 0、日曜が 6
    static func mondayIndex(_ date: Date) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 }

    /// カレンダーの週は日曜はじまり
    static func sundayWeekStart(_ date: Date) -> Date {
        adding(days: 1 - calendar.component(.weekday, from: date), to: startOfDay(date))
    }

    static func monthStart(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))!
    }

    /// 2026-12-26 のような、日の書き方。サーバーやAIとのやりとりに使う。
    static func key(_ day: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func day(_ key: String) -> Date? {
        let numbers = key.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
    }

    static func daysInMonth(_ date: Date) -> Int {
        calendar.range(of: .day, in: .month, for: date)!.count
    }
}

extension Date {
    /// 1970年からのミリ秒。端末どうしで「どちらが新しいか」をくらべる時に使う。
    var milliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
    init(milliseconds: Int64) { self.init(timeIntervalSince1970: Double(milliseconds) / 1000) }
}

extension UUID {
    /// 同じ言葉からは、どの端末でも同じ番号ができる。iPhoneとiPadが別々に作った同じ予定を、1つとして扱うために使う。
    init(stable text: String) {
        let b = Array(SHA256.hash(data: Data(text.utf8)))
        self.init(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

enum Fmt {
    private static func make(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = format
        return formatter
    }

    private static let timeFormatter = make("H:mm")
    private static let dayFormatter = make("M月d日")
    private static let dayWeekFormatter = make("M月d日（E）")
    private static let weekdayFormatter = make("EEEE")
    private static let shortWeekdayFormatter = make("E")
    private static let yearFormatter = make("yyyy年")
    private static let monthFormatter = make("M月")

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func range(_ start: Date, _ end: Date) -> String { "\(time(start))〜\(time(end))" }
    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func dayWithWeekday(_ date: Date) -> String { dayWeekFormatter.string(from: date) }
    static func weekday(_ date: Date) -> String { weekdayFormatter.string(from: date) }
    static func shortWeekday(_ date: Date) -> String { shortWeekdayFormatter.string(from: date) }
    static func year(_ date: Date) -> String { yearFormatter.string(from: date) }
    static func month(_ date: Date) -> String { monthFormatter.string(from: date) }

    static func minutes(_ interval: TimeInterval) -> Int { Int((interval / 60).rounded()) }

    static func duration(_ interval: TimeInterval) -> String {
        duration(minutes: minutes(interval))
    }

    static func duration(minutes: Int) -> String {
        let total = max(0, minutes)
        let (hours, rest) = (total / 60, total % 60)
        if hours == 0 { return "\(rest)分" }
        return rest == 0 ? "\(hours)時間" : "\(hours)時間\(rest)分"
    }

    /// 1:17 のような短い長さ
    static func clockLength(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval) / 60)
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    /// 札に出す短い形（+25分）
    static func over(_ interval: TimeInterval) -> String { "+\(minutes(interval))分" }

    /// タイマーの数字。はじめてからの経過時間を数え上げる。
    static func elapsed(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval))
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}
