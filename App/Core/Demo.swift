#if DEBUG
import Foundation
import UIKit

/// 開発中の確認用。起動時の引数に `-demo` を付けた時だけ動く（App Store に出す版には入らない）。
/// 例: -demo -screen day -now 14:12
@MainActor
struct DemoOptions {
    var screen: String
    var nowMinutes: Int
    var appearance: Appearance?

    static var current: DemoOptions? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-demo") else { return nil }
        func value(_ key: String) -> String? {
            arguments.firstIndex(of: key).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        let parts = (value("-now") ?? "11:40").split(separator: ":").compactMap { Int($0) }
        return DemoOptions(screen: value("-screen") ?? "today", nowMinutes: parts[0] * 60 + parts[1],
                           appearance: value("-appearance").flatMap(Appearance.init))
    }

    func apply(to app: AppModel) {
        let today = Cal.startOfDay(Date())
        AppClock.offset = Cal.time(nowMinutes, on: today).timeIntervalSince(Date())
        app.selectedDay = today
        app.reviewDay = today
        if let appearance { app.settings.appearance = appearance }
        guard screen != "login" else { return }
        app.settings.didPassLogin = true
        guard screen != "onboarding" else { return }
        app.settings.didOnboard = true
        app.settings.didSeeGuide = screen != "guide"
        SampleData.seed(app.store, today: today, isFinished: screen == "wrap")
        if screen == "short" { shortPlans(app.store, today: today) }
        switch screen {
        case "day", "short": app.tab = .calendar
        case "month": app.tab = .calendar; app.calendarMode = .month
        case "review": app.tab = .review
        case "week": app.tab = .review; app.reviewMode = .week
        case "task": app.tab = .review; app.reviewMode = .task
        case "settings": app.tab = .settings
        case "reviewMonth": app.tab = .review; app.reviewMode = .month
        case "morning": app.settings.lastMorningDay = Cal.adding(days: -1, to: today)
        case "nextday":
            // 裏に回すと、時計が次の日の朝になる
            app.settings.lastMorningDay = today
            NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                AppClock.offset += 24 * 3600
            }
        case "timer": app.timerBlock = app.nextBlock()
        case "wrap": app.isShowingWrap = true
        case "timers", "widgets": for title in ["資料づくり", "ジム", "レポートの参考書をさがす"] { app.store.blocks(on: today).first { $0.title == title }.map(app.startTimer) }
        default: break
        }
    }

    /// 短い予定が続く日
    private func shortPlans(_ store: ScheduleStore, today: Date) {
        for (title, start, length) in [("休憩", 750, 10), ("片づけ→TACを出る", 760, 5), ("TAC:論点 Anki ① 約28枚", 765, 30), ("水をのむ", 795, 5), ("メール", 800, 10)] {
            store.add(title: title, start: Cal.time(start, on: today), end: Cal.time(start + length, on: today))
        }
    }
}
#endif
