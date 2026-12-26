import Foundation

/// 見本の予定。「見本でためす」と、開発中の確認（Demo.swift）で使う。保存も送信もしない。
@MainActor
enum SampleData {
    /// カレンダーを「ふりかえりに出す」にした時の見本
    @MainActor static var calendarEvents: [CalendarEvent] {
        let today = Cal.startOfDay(AppClock.now)
        return [
            CalendarEvent(id: "s1", title: "家族で買い物", start: Cal.time(10 * 60, on: today), end: Cal.time(11 * 60, on: today), isAllDay: false, calendar: "ファミリー"),
            CalendarEvent(id: "s2", title: "歯医者", start: Cal.time(14 * 60 + 40, on: today), end: Cal.time(15 * 60 + 25, on: today), isAllDay: false, calendar: "自分"),
        ]
    }

    /// `isFinished` は、今日の予定をぜんぶ終えた形にする。
    static func seed(_ store: ScheduleStore, today: Date, now: Date? = nil, isFinished: Bool = false) {
        func add(_ title: String, _ from: (Int, Int), _ to: (Int, Int), day: Date, actual: ((Int, Int), (Int, Int))? = nil) {
            let block = store.add(title: title, start: Cal.time(from.0 * 60 + from.1, on: day),
                                  end: Cal.time(to.0 * 60 + to.1, on: day))
            guard let actual else { return }
            let (start, end) = (Cal.time(actual.0.0 * 60 + actual.0.1, on: day), Cal.time(actual.1.0 * 60 + actual.1.1, on: day))
            // 本物の時計でためす時は、まだ来ていない時刻に「もう終わった」記録を作らない
            if let now, end > now { return }
            store.addSession(to: block, start: start, end: end)
            store.markDone(block)
        }
        add("朝の企画書", (9, 0), (10, 0), day: today, actual: ((9, 5), (10, 5)))
        add("定例ミーティング", (10, 15), (11, 0), day: today, actual: ((10, 15), (11, 10)))
        add("資料づくり", (13, 30), (14, 30), day: today, actual: isFinished ? ((13, 30), (14, 15)) : nil)
        add("休けい", (14, 45), (15, 0), day: today, actual: isFinished ? ((14, 45), (15, 0)) : nil)
        add("ジム", (16, 0), (17, 15), day: today, actual: isFinished ? ((16, 5), (17, 0)) : nil)
        add("英語の勉強", (21, 0), (22, 5), day: today, actual: isFinished ? ((21, 0), (22, 5)) : nil)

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
