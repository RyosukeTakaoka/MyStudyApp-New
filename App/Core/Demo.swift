#if DEBUG
import Foundation

/// 確認用の見本データ。起動時の引数に `-demo` を付けた時だけ動く（App Store に出す版には入らない）。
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
        seed(app.store, today: today)
        switch screen {
        case "day": app.tab = .calendar
        case "month": app.tab = .calendar; app.calendarMode = .month
        case "review": app.tab = .review
        case "week": app.tab = .review; app.reviewMode = .week
        case "box": app.tab = .review; app.reviewMode = .box
        case "reviewMonth": app.tab = .review; app.reviewMode = .month
        case "morning": app.settings.lastMorningDay = Cal.adding(days: -1, to: today)
        case "timer": app.timerBlock = app.nextBlock()
        case "wrap": app.isShowingWrap = true
        default: break
        }
    }

    private func seed(_ store: ScheduleStore, today: Date) {
        func add(_ title: String, _ from: (Int, Int), _ to: (Int, Int), day: Date, actual: ((Int, Int), (Int, Int))? = nil) {
            let block = store.add(title: title, start: Cal.time(from.0 * 60 + from.1, on: day),
                                  end: Cal.time(to.0 * 60 + to.1, on: day))
            guard let actual else { return }
            let session = ActualSession(start: Cal.time(actual.0.0 * 60 + actual.0.1, on: day),
                                        end: Cal.time(actual.1.0 * 60 + actual.1.1, on: day))
            store.context.insert(session)
            session.block = block
            store.markDone(block)
        }
        let finished = screen == "wrap"
        add("朝の企画書", (9, 0), (10, 0), day: today, actual: ((9, 5), (10, 5)))
        add("定例ミーティング", (10, 15), (11, 0), day: today, actual: ((10, 15), (11, 10)))
        add("資料づくり", (13, 30), (14, 30), day: today, actual: finished ? ((13, 30), (14, 15)) : nil)
        add("休けい", (14, 45), (15, 0), day: today, actual: finished ? ((14, 45), (15, 0)) : nil)
        add("ジム", (16, 0), (17, 15), day: today, actual: finished ? ((16, 5), (17, 0)) : nil)
        add("英語の勉強", (21, 0), (22, 5), day: today, actual: finished ? ((21, 0), (22, 5)) : nil)

        for back in 1...40 {
            let day = Cal.adding(days: -back, to: today)
            let long = back % 6 == 3
            add("企画書", (9, 0), (11, 0), day: day, actual: ((9, 0), (10, 30 + (back * 7) % 30)))
            add("ミーティング", (13, 0), (14, 0), day: day, actual: ((13, 0), (long ? 14 : 13, long ? 25 : 55)))
            if back % 3 != 0 {
                add("英語の勉強", (20, 0), (21, 30), day: day, actual: ((20, 0), (21, (back * 5) % 30)))
            }
        }
        store.add(title: "レポートの参考書をさがす", start: today, end: today, isTimeless: true)
        store.add(title: "歯医者に電話", start: today, end: today.addingTimeInterval(600), isTimeless: true, note: "予約を来週にうつす")
        let week = Cal.mondayWeekStart(today)
        store.addGoal(title: "英単語", week: week, count: 7)
        store.addGoal(title: "ジム", week: week, count: 3)
        for (goal, done) in zip(store.goals(in: week), [4, 1]) { for index in 0..<done { store.tapBox(index, of: goal) } }
        for block in store.blocks(on: today) where block.title == "ジム" { block.goalID = store.goals(in: week).last?.id }
        add("企画書の見直し", (9, 0), (10, 30), day: Cal.adding(days: 1, to: today))
        add("ランチ", (12, 0), (13, 0), day: Cal.adding(days: 1, to: today))
        for ahead in 2...5 {
            add("企画書", (9, 0), (11, 0), day: Cal.adding(days: ahead, to: today))
            add("英語の勉強", (20, 0), (21, 30), day: Cal.adding(days: ahead, to: today))
        }
    }
}
#endif
