import XCTest
@testable import PlanShift

@MainActor
final class SyncAndRepeatTests: XCTestCase {
    /// 月曜
    private let monday = Cal.mondayWeekStart(Date(timeIntervalSinceReferenceDate: 820_000_000))
    private func at(_ hour: Int, _ minute: Int = 0, day offset: Int = 0) -> Date { Cal.time(hour * 60 + minute, on: Cal.adding(days: offset, to: monday)) }

    // MARK: くり返し

    func testARepeatFillsTheChosenWeekdaysOnce() {
        let store = ScheduleStore(inMemory: true)
        let block = store.add(title: "ヨガ", start: at(7), end: at(8))
        store.changeRepeat(from: block, title: "ヨガ", start: at(7), end: at(8), isTimeless: false, note: "", goalID: nil, weekdays: [0, 2])
        XCTAssertEqual((0..<14).map { store.blocks(on: Cal.adding(days: $0, to: monday)).count }, [1, 0, 1, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0])
        store.extendRepeats(now: at(9))
        XCTAssertEqual(store.blocks(on: monday).count, 1)
        XCTAssertEqual(store.blocks(on: Cal.adding(days: 7, to: monday)).first?.start, at(7, day: 7))
    }

    func testEndingARepeatKeepsThePastAndDoesNotComeBack() throws {
        let store = ScheduleStore(inMemory: true)
        let block = store.add(title: "ヨガ", start: at(7), end: at(8))
        store.changeRepeat(from: block, title: "ヨガ", start: at(7), end: at(8), isTimeless: false, note: "", goalID: nil, weekdays: [0])
        let second = try XCTUnwrap(store.blocks(on: Cal.adding(days: 7, to: monday)).first)
        let rule = try XCTUnwrap(store.rule(for: second))
        store.endRepeat(rule, from: second.day)
        store.delete(second)
        store.extendRepeats(now: at(9, day: 7))
        XCTAssertEqual([0, 7, 14, 21].map { store.blocks(on: Cal.adding(days: $0, to: monday)).count }, [1, 0, 0, 0])
    }

    /// 1回分だけ消した日は、あとで勝手にもどらない
    func testDeletingOneDayOfARepeatStaysDeleted() throws {
        let store = ScheduleStore(inMemory: true)
        let block = store.add(title: "ヨガ", start: at(7), end: at(8))
        store.changeRepeat(from: block, title: "ヨガ", start: at(7), end: at(8), isTimeless: false, note: "", goalID: nil, weekdays: [0])
        store.delete(try XCTUnwrap(store.blocks(on: Cal.adding(days: 7, to: monday)).first))
        store.extendRepeats(now: at(9))
        XCTAssertEqual([0, 7, 14].map { store.blocks(on: Cal.adding(days: $0, to: monday)).count }, [1, 0, 1])
    }

    /// 決まりから作られた予定を直したあと、先の分を作り足しても、直した中身が元にもどらない
    func testChangingAMadePlanSurvivesTheNextExtension() throws {
        let store = ScheduleStore(inMemory: true)
        let block = store.add(title: "ヨガ", start: at(7), end: at(8))
        store.changeRepeat(from: block, title: "ヨガ", start: at(7), end: at(8), isTimeless: false, note: "", goalID: nil, weekdays: [0])
        let second = try XCTUnwrap(store.blocks(on: Cal.adding(days: 7, to: monday)).first)
        store.changeRepeat(from: second, title: "朝ヨガ", start: at(6, day: 7), end: at(7, day: 7), isTimeless: false, note: "", goalID: nil, weekdays: [0])
        store.extendRepeats(now: at(9))
        XCTAssertEqual([0, 7, 14].map { store.blocks(on: Cal.adding(days: $0, to: monday)).map(\.title) }, [["ヨガ"], ["朝ヨガ"], ["朝ヨガ"]])
        XCTAssertEqual(store.blocks(on: Cal.adding(days: 7, to: monday)).first?.start, at(6, day: 7))
    }

    /// iPhoneでやめたくり返しを、iPadが先に作り足していても、同期すると消える
    func testAnEndedRepeatDoesNotComeBackFromTheOtherDevice() throws {
        let phone = ScheduleStore(inMemory: true), pad = ScheduleStore(inMemory: true)
        let block = phone.add(title: "ヨガ", start: at(7), end: at(8))
        phone.changeRepeat(from: block, title: "ヨガ", start: at(7), end: at(8), isTimeless: false, note: "", goalID: nil, weekdays: [0])
        try send(phone, to: pad)
        let second = try XCTUnwrap(phone.blocks(on: Cal.adding(days: 7, to: monday)).first)
        phone.endRepeat(try XCTUnwrap(phone.rule(for: second)), from: second.day)
        let far = Cal.adding(days: 63, to: AppClock.now)
        pad.extendRepeats(now: far)
        try send(phone, to: pad)
        try send(pad, to: phone)
        for store in [phone, pad] {
            XCTAssertEqual(store.blocks(from: Cal.adding(days: 1, to: monday), to: Cal.adding(days: 200, to: far)).count, 0)
        }
    }

    /// くり返しをやめたあとに計り終えた記録を、閉じていた端末が消してしまわない
    func testEndingARepeatDoesNotEraseARecordMadeOnTheOtherDevice() throws {
        let phone = ScheduleStore(inMemory: true), pad = ScheduleStore(inMemory: true)
        let block = phone.add(title: "ヨガ", start: at(7), end: at(8))
        phone.changeRepeat(from: block, title: "ヨガ", start: at(7), end: at(8), isTimeless: false, note: "", goalID: nil, weekdays: [0])
        try send(phone, to: pad)
        let second = try XCTUnwrap(phone.blocks(on: Cal.adding(days: 7, to: monday)).first)
        phone.startSession(on: second, at: at(7, day: 7))
        phone.endRepeat(try XCTUnwrap(phone.rule(for: second)), from: second.day)
        phone.stopTimer(second, at: at(8, day: 7), marksDone: true)
        // やめたことが先に、記録があとで届く
        let records = try phone.pendingRecords()
        pad.apply(records.filter { $0.kind == .repeat })
        pad.apply(records.filter { $0.kind != .repeat })
        phone.markSent(records)
        try send(pad, to: phone)
        for store in [phone, pad] {
            let kept = try XCTUnwrap(store.blocks(on: Cal.adding(days: 7, to: monday)).first)
            XCTAssertTrue(kept.isDone)
            XCTAssertEqual(kept.actualDuration(at: at(12, day: 7)), 60 * 60)
        }
    }

    /// 時計が進んだ端末で直したラベルも、サーバーが選んだ方にそろう
    func testLabelsFollowTheServerOnceSent() {
        let book = LabelBook()
        let data = LabelsData(custom: [], chosen: ["ジム": "study"])
        XCTAssertTrue(book.apply(data, updated: 9_000))
        XCTAssertTrue(book.apply(LabelsData(custom: [], chosen: [:]), updated: 5_000))
        XCTAssertFalse(book.apply(data, updated: 5_000))
        book.needsSync = true
        XCTAssertFalse(book.apply(data, updated: 4_000))
    }

    // MARK: 同期

    private func send(_ from: ScheduleStore, to other: ScheduleStore) throws {
        let records = try from.pendingRecords()
        // 本物と同じように、文字にしてから読み直す
        let body = try JSONSerialization.data(withJSONObject: records.map(\.json))
        let arrived = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [[String: Any]]).compactMap(SyncRecord.init(json:))
        from.markSent(records)
        other.apply(arrived)
    }

    func testPlansAndRunningTimersTravelToTheOtherDevice() throws {
        let phone = ScheduleStore(inMemory: true), pad = ScheduleStore(inMemory: true)
        let one = phone.add(title: "企画書", start: at(9), end: at(10), note: "メモ")
        let two = phone.add(title: "音楽", start: at(9), end: at(11))
        phone.startSession(on: one, at: at(9, 5))
        phone.startSession(on: two, at: at(9, 10))
        phone.addGoal(title: "英単語", week: monday, count: 7)
        phone.setNote("よくできた", on: monday)
        try send(phone, to: pad)
        XCTAssertTrue(try phone.pendingRecords().isEmpty)
        XCTAssertTrue(try pad.pendingRecords().isEmpty, "受け取ったものを送り返さない")

        let copies = pad.blocks(on: monday)
        XCTAssertEqual(Set(copies.map(\.title)), ["企画書", "音楽"])
        XCTAssertTrue(copies.allSatisfy(\.isActive))
        XCTAssertEqual(copies.first { $0.id == one.id }?.actualDuration(at: at(9, 35)), 30 * 60)
        XCTAssertEqual(pad.note(on: monday), "よくできた")
        XCTAssertEqual(pad.goals(in: monday).map(\.title), ["英単語"])

        // iPadで終わらせると、iPhoneでも終わる
        pad.stopTimer(try XCTUnwrap(copies.first { $0.id == one.id }), at: at(9, 45), marksDone: true)
        try send(pad, to: phone)
        XCTAssertTrue(one.isDone)
        XCTAssertFalse(one.isActive)
        XCTAssertTrue(two.isActive)
        XCTAssertEqual(one.actualDuration(at: at(12)), 40 * 60)
    }

    func testTheNewerChangeWinsAndDeletingTravels() throws {
        let phone = ScheduleStore(inMemory: true), pad = ScheduleStore(inMemory: true)
        let block = phone.add(title: "A", start: at(9), end: at(10))
        try send(phone, to: pad)
        let copy = try XCTUnwrap(pad.block(id: block.id))
        phone.edit(block, title: "古い", start: at(9), end: at(10))
        let old = try phone.pendingRecords()
        Thread.sleep(forTimeInterval: 0.01)
        pad.edit(copy, title: "新しい", start: at(9), end: at(10))
        XCTAssertFalse(pad.apply(old))
        try send(pad, to: phone)
        XCTAssertEqual(block.title, "新しい")
        Thread.sleep(forTimeInterval: 0.01)
        phone.delete(block)
        XCTAssertEqual((try phone.pendingRecords().first?.data["title"]) as? String, "", "消した予定の名前は送らない")
        try send(phone, to: pad)
        XCTAssertTrue(pad.blocks(on: monday).isEmpty)
    }

    /// カレンダーの予定は端末ごとに読む。片方で計った記録は、もう片方があとから読みこんでも消えない。
    func testCalendarPlansKeepTheRecordFromTheOtherDevice() throws {
        let phone = ScheduleStore(inMemory: true), pad = ScheduleStore(inMemory: true)
        let event = [IncomingPlan(externalID: "e1", title: "会議", start: at(9), end: at(10))]
        phone.sync(event, source: .calendar, from: monday, to: at(0, day: 1))
        XCTAssertTrue(try phone.pendingRecords().isEmpty)
        let block = try XCTUnwrap(phone.blocks(on: monday).first)
        phone.startSession(on: block, at: at(9))
        phone.stopTimer(block, at: at(9, 50), marksDone: true)
        pad.sync(event, source: .calendar, from: monday, to: at(0, day: 1))
        try send(phone, to: pad)
        let copy = try XCTUnwrap(pad.blocks(on: monday).first)
        XCTAssertEqual(pad.blocks(on: monday).count, 1)
        XCTAssertTrue(copy.isDone)
        XCTAssertEqual(copy.actualDuration(at: at(12)), 50 * 60)
        // 「完了」を取り消したことも伝わる
        pad.markNotDone(copy)
        try send(pad, to: phone)
        XCTAssertFalse(block.isDone)
    }

    /// カレンダーから消えた予定は外れて、もどってきたらまた出る
    func testACalendarPlanCanLeaveAndComeBack() {
        let store = ScheduleStore(inMemory: true)
        let event = [IncomingPlan(externalID: "e1", title: "会議", start: at(9), end: at(10))]
        func read(_ plans: [IncomingPlan]) { store.sync(plans, source: .calendar, from: monday, to: at(0, day: 1)) }
        read(event); read([])
        XCTAssertTrue(store.blocks(on: monday).isEmpty)
        read(event)
        XCTAssertEqual(store.blocks(on: monday).count, 1)
        read([])
        store.purgeGoneImports()
        read(event)
        XCTAssertEqual(store.blocks(on: monday).count, 1)
        // 自分で消した予定は、もどってこない
        store.delete(store.blocks(on: monday)[0])
        store.purgeGoneImports()
        read(event)
        XCTAssertTrue(store.blocks(on: monday).isEmpty)
    }

    // MARK: 知らせ

    func testRemindersBeforeAndTenMinutesLate() {
        let store = ScheduleStore(inMemory: true)
        let study = store.add(title: "英語の勉強", start: at(9), end: at(10))
        let lunch = store.add(title: "ランチ", start: at(12), end: at(13))
        let all = [study, lunch]
        let made = ReminderPlan.make(all, focus: [study.id], options: .init(), now: at(8))
        XCTAssertEqual(made.map(\.date), [at(8, 55), at(9, 10), at(11, 55)])
        XCTAssertEqual(ReminderPlan.make(all, focus: [study.id], options: .init(before: false, late: true), now: at(8)).count, 1)
        store.startSession(on: study, at: at(9))
        XCTAssertFalse(ReminderPlan.make(all, focus: [study.id], options: .init(), now: at(9)).contains { $0.id.hasPrefix("plan-late") })
    }

    // MARK: 時刻なしの予定・ウィジェット・AIに見せる写し

    func testAIPlansWithoutATimeBecomeTasks() {
        let store = ScheduleStore(inMemory: true)
        let plan = PlanDelivery.Plan(title: "本を返す", start: monday, end: monday.addingTimeInterval(900), timeless: true)
        XCTAssertEqual(store.receive([PlanDelivery(id: "t", plans: [plan], replacesDays: false)], now: at(8)), 1)
        let block = store.blocks(on: monday).first
        XCTAssertEqual(block?.isTimeless, true)
        XCTAssertEqual(block?.plannedDuration, 900)
    }

    func testTheWidgetShowsTheSameEndAsTheApp() {
        let app = AppModel(mode: .sample)
        let day = Cal.startOfDay(AppClock.now)
        for hour in [8, 11, 14, 17, 22] {
            let now = Cal.time(hour * 60 + 20, on: day)
            XCTAssertEqual(WidgetBridge.data(app, now: now).dayEnd(at: now), app.projectedEnd(now: now), "\(hour)時")
        }
    }

    func testTheWidgetDropsLastWeeksNumbers() {
        let data = WidgetBridge.data(AppModel(mode: .sample))
        XCTAssertEqual(data.fresh(at: AppClock.now), data)
        let later = data.fresh(at: Cal.adding(days: 7, to: AppClock.now))
        XCTAssertNil(later.weekPercent)
        XCTAssertTrue(later.weekTasks.isEmpty)
        XCTAssertEqual(later.week.reduce(0) { $0 + $1.actual }, 0)
    }

    func testTheAISnapshotHasPlansAndActuals() throws {
        let app = AppModel(mode: .sample)
        let snapshot = AISnapshot.make(app)
        XCTAssertLessThan(try JSONSerialization.data(withJSONObject: snapshot).count, 600_000)
        let days = try XCTUnwrap(snapshot["days"] as? [String: [String: Any]])
        let yesterday = try XCTUnwrap(days[Cal.key(Cal.adding(days: -1, to: Cal.startOfDay(AppClock.now)))]?["plans"] as? [[String: Any]])
        XCTAssertEqual(yesterday.first?["planned_minutes"] as? Int, 120)
        XCTAssertEqual(yesterday.first?["actual_minutes"] as? Int, 97)
    }

    /// 「ふりかえりに出す」にすると、今日の予定からは外れて、見るだけになる
    func testCalendarCanBeShownOnlyInTheReview() throws {
        let app = AppModel(mode: .sample)
        let today = Cal.startOfDay(AppClock.now), tomorrow = Cal.adding(days: 1, to: today)
        app.settings.calendarOn = true
        XCTAssertTrue(app.calendarEvents(from: today, to: tomorrow).isEmpty)
        app.setCalendarPlace(.review)
        XCTAssertEqual(app.calendarEvents(from: today, to: tomorrow).map(\.title), ["家族で買い物", "歯医者"])
        let days = try XCTUnwrap(AISnapshot.make(app)["days"] as? [String: [String: Any]])
        let events = try XCTUnwrap(days[Cal.key(today)]?["calendar_events"] as? [[String: Any]])
        XCTAssertEqual(events.last?["start"] as? String, "14:40")
        app.settings.calendarOn = false
        XCTAssertTrue(app.calendarEvents(from: today, to: tomorrow).isEmpty)
    }

    /// 日をまたぐ予定は、その日にかかっている分だけになる
    func testCalendarEventIsCutToTheDay() throws {
        let day = Cal.startOfDay(AppClock.now), next = Cal.adding(days: 1, to: day), after = Cal.adding(days: 2, to: day)
        let trip = CalendarEvent(id: "t", title: "旅行", start: Cal.time(600, on: day), end: Cal.time(1020, on: after), isAllDay: false, calendar: "")
        XCTAssertEqual(trip.part(on: day)?.end, next)
        XCTAssertEqual(trip.part(on: day)?.isAllDay, false)
        XCTAssertEqual(trip.part(on: next)?.isAllDay, true)
        XCTAssertEqual(trip.part(on: after)?.start, after)
        XCTAssertNil(trip.part(on: Cal.adding(days: 3, to: day)))
        XCTAssertNil(trip.part(on: Cal.adding(days: -1, to: day)))
    }

    // MARK: 本物のサーバー

    /// TEST_RUNNER_SYNC_TOKEN に、テスト用アカウントの鍵を入れた時だけ動く。
    func testLiveSyncBetweenTwoDevices() async throws {
        let token = ProcessInfo.processInfo.environment["SYNC_TOKEN"] ?? ""
        try XCTSkipIf(token.isEmpty)
        let account = AccountStore(isDemo: false)
        try await account.enterForTesting(refreshToken: token)
        defer { account.forget() }
        func device(_ name: String) -> (ScheduleStore, AppSettings, SyncEngine) {
            let defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            return (ScheduleStore(inMemory: true), AppSettings(defaults: defaults), SyncEngine(defaults: defaults))
        }
        let (phone, phoneSettings, phoneSync) = device("syncPhone"), (pad, padSettings, padSync) = device("syncPad")
        let block = phone.add(title: "本物の同期", start: at(9), end: at(10))
        phone.startSession(on: block, at: at(9))
        phoneSettings.goalMinutes = 21 * 60
        await phoneSync.run(store: phone, settings: phoneSettings, account: account)
        XCTAssertEqual(phoneSync.status, .idle)
        let changed = await padSync.run(store: pad, settings: padSettings, account: account)
        XCTAssertTrue(changed)
        XCTAssertEqual(padSettings.goalMinutes, 21 * 60)
        let copy = try XCTUnwrap(pad.block(id: block.id))
        XCTAssertTrue(copy.isActive)
        pad.stopTimer(copy, at: at(9, 30), marksDone: true)
        await padSync.run(store: pad, settings: padSettings, account: account)
        await phoneSync.run(store: phone, settings: phoneSettings, account: account)
        XCTAssertTrue(block.isDone)
        XCTAssertEqual(block.actualDuration(at: at(12)), 30 * 60)
        try await account.deleteFromServer()
    }
}
