import SwiftData
import XCTest
@testable import PlanShift

@MainActor
final class LabelTests: XCTestCase {
    func testNamesGetTheirLabelAutomatically() {
        let expected: [(String, String)] = [
            ("TAC:論点 Anki ① 約28枚", "勉強"), ("TAC:明日の演習応用答練①の準備", "勉強"), ("TAC→家:経済 Anki ① 約20枚", "勉強"),
            ("化学 セミナー 3章", "勉強"), ("電車で英単語", "勉強"), ("英語の勉強", "勉強"),
            ("定例ミーティング", "仕事"), ("ランチミーティング", "仕事"), ("朝の企画書", "仕事"), ("資料づくり", "仕事"),
            ("晩ごはん (TACの近く)", "食事"), ("昼ごはん", "食事"), ("ジム", "運動"), ("家→TAC", "移動"), ("通学", "移動"),
            ("休憩", "休み"), ("休けい", "休み"), ("シャワー・用意 (8:15まで)", "生活"), ("家を出る用意", "生活"),
            ("睡眠", "睡眠"), ("寝る準備", "生活"), ("寝る前の読書", "休み"), ("なにか", "その他"), ("ＡＮＫＩ", "勉強"),
        ]
        for (title, name) in expected { XCTAssertEqual(LabelWords.detect(title).name, name, title) }
    }

    func testChosenLabelWinsAndIsRemembered() {
        let suite = "labels-test"
        UserDefaults().removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite)!
        let book = LabelBook(defaults: defaults)
        book.put(PlanLabel(id: "law", name: "民法", tint: .red, words: ["債権"]))
        XCTAssertEqual(book.label(for: "TAC:まず民法 ミニテスト").id, "law")
        XCTAssertEqual(book.label(for: "債権の復習").id, "law")
        book.choose("rest", for: "債権の復習")
        XCTAssertEqual(book.label(for: "債権の復習").id, "rest")
        // アプリを開き直しても残る
        XCTAssertEqual(LabelBook(defaults: defaults).label(for: " 債権の復習 ").id, "rest")
        book.choose(nil, for: "債権の復習")
        XCTAssertEqual(book.label(for: "債権の復習").id, "law")
        book.choose("law", for: "ジム")
        book.remove(book.custom[0])
        XCTAssertEqual(book.label(for: "ジム").id, "exercise")
        XCTAssertEqual(book.label(for: "債権の復習").id, "study")
    }
}

@MainActor
final class ReviewMathTests: XCTestCase {
    private let day = Cal.startOfDay(Date(timeIntervalSince1970: 1_798_200_000))
    private func at(_ hour: Int, _ minute: Int = 0) -> Date { Cal.time(hour * 60 + minute, on: day) }

    func testRingTurnsAFingerIntoATime() {
        XCTAssertEqual(RingMath.minute(dx: 0, dy: -1), 0, accuracy: 0.01)
        XCTAssertEqual(RingMath.minute(dx: 1, dy: 0), 360, accuracy: 0.01)
        XCTAssertEqual(RingMath.minute(dx: 0, dy: 1), 720, accuracy: 0.01)
        XCTAssertEqual(RingMath.minute(dx: -1, dy: 0), 1080, accuracy: 0.01)
        XCTAssertEqual(RingMath.clock(975.6), "16:15")
    }

    func testRingCutsAtMidnight() {
        XCTAssertEqual(RingMath.clipped(at(23), at(25), to: day)?.end, 1440)
        XCTAssertEqual(RingMath.clipped(at(-1), at(1), to: day)?.start, 0)
        XCTAssertNil(RingMath.clipped(at(9), at(9).addingTimeInterval(20), to: day))
        XCTAssertNil(RingMath.clipped(at(24), at(25), to: day))
    }

    func testIdleCountsGapsOfThreeMinutesInsidePlans() {
        let idle = IdleMath.idle(plans: [(at(9), at(10)), (at(9, 30), at(11)), (at(15), at(16))],
                                 sessions: [(at(9, 10), at(9, 40)), (at(9, 42), at(10, 30))], until: at(12))
        // 9:00〜9:10 と 10:30〜11:00。2分のすき間と、これからの予定は数えない
        XCTAssertEqual(idle, 40 * 60)
    }

    func testMonthPaceStretchesTheRestOfTheMonth() {
        func pace(_ achieved: Double) -> MonthPace? {
            MonthPace.compute(firstDay: day, lastDay: Cal.adding(days: 29, to: day), today: Cal.adding(days: 19, to: day),
                              planned: 60 * 3600, due: 40 * 3600, achieved: achieved * 3600)
        }
        XCTAssertEqual(pace(20)?.lateDays, 30)
        XCTAssertEqual(pace(20)?.finishDay, Cal.adding(days: 59, to: day))
        XCTAssertEqual(pace(20)?.extraPerDay, 120)
        XCTAssertEqual(pace(40)?.lateDays, 0)
        XCTAssertEqual(pace(40)?.extraPerDay, 0)
        XCTAssertNil(pace(1)?.finishDay)
        XCTAssertNil(MonthPace.compute(firstDay: day, lastDay: day, today: day, planned: 1, due: 1, achieved: 1))
    }

    func testMealsAndSleepStayOutOfThePercent() {
        let store = ScheduleStore(inMemory: true)
        store.add(title: "昼ごはん", start: at(12), end: at(13))
        let study = store.add(title: "数学", start: at(13), end: at(14))
        store.markDone(study)
        let night = store.add(title: "睡眠", start: at(23), end: at(31))
        XCTAssertEqual(store.stats(store.blocks(on: day), now: at(22)).percent, 100)
        XCTAssertTrue(store.isNightSleep(night))
        XCTAssertFalse(store.isNightSleep(store.add(title: "昼寝", start: at(14), end: at(14, 30))))
    }

    func testTaskWithoutATimeWaitsUntilTheDayIsOver() {
        let store = ScheduleStore(inMemory: true)
        let task = store.add(title: "数学のプリント", start: day, end: day.addingTimeInterval(1800), isTimeless: true)
        XCTAssertTrue(store.blocks(on: day).timed.isEmpty)
        XCTAssertNil(store.stats([task], now: at(20)).percent)
        XCTAssertEqual(store.stats([task], now: at(24)).percent, 0)
        store.addSession(to: task, start: at(20), end: at(20, 40))
        store.markDone(task)
        XCTAssertEqual(store.stats([task], now: at(21)).percent, 100)
        XCTAssertEqual(task.over(at: at(21)), 600)
        let free = store.add(title: "数学", start: day, end: day, isTimeless: true)
        store.addSession(to: free, start: at(9), end: at(10))
        XCTAssertEqual(free.over(at: at(21)), 0)
        store.moveToNextDay(free)
        XCTAssertEqual(free.day, Cal.adding(days: 1, to: day))
    }

    func testBoxesFillFromPlansAndTaps() {
        let store = ScheduleStore(inMemory: true)
        let week = Cal.mondayWeekStart(day)
        store.addGoal(title: "英単語", week: week, count: 3)
        let goal = store.goals(in: week)[0]
        let plan = store.add(title: "英単語", start: at(9), end: at(10), goalID: goal.id)
        XCTAssertEqual(store.filled(goal), 0)
        store.markDone(plan)
        XCTAssertEqual(store.filled(goal), 1)
        store.tapBox(1, of: goal)
        XCTAssertEqual(store.filled(goal), 2)
        store.tapBox(1, of: goal)
        XCTAssertEqual(store.filled(goal), 1)
        store.delete(goal)
        XCTAssertNil(plan.goalID)
    }

    func testDayNoteIsKeptPerDay() {
        let store = ScheduleStore(inMemory: true)
        store.setNote("よく進んだ", on: day)
        store.setNote("とてもよく進んだ", on: day)
        XCTAssertEqual(store.note(on: day), "とてもよく進んだ")
        XCTAssertEqual(store.note(on: Cal.adding(days: 1, to: day)), "")
    }

    /// 前の版で保存したデータが、新しい版でもそのまま読める
    func testDataFromTheFirstVersionStillOpens() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "old.store")
        try autoreleasepool {
            let schema = Schema([FirstVersion.PlanBlock.self, FirstVersion.ActualSession.self])
            let context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url)))
            let block = FirstVersion.PlanBlock(title: "数学", start: at(9), end: at(10), day: day)
            context.insert(block)
            let session = FirstVersion.ActualSession(start: at(9), end: at(9, 50))
            context.insert(session)
            session.block = block
            try context.save()
        }
        let store = ScheduleStore(inMemory: false, url: url)
        let block = try XCTUnwrap(store.blocks(on: day).first)
        XCTAssertEqual(block.title, "数学")
        XCTAssertFalse(block.isTimeless)
        XCTAssertEqual(block.note, "")
        XCTAssertEqual(block.actualDuration(at: at(12)), 50 * 60)
        store.addGoal(title: "英単語", week: Cal.mondayWeekStart(day), count: 2)
        XCTAssertEqual(store.goals(in: Cal.mondayWeekStart(day)).count, 1)
    }
}

/// 2026年12月26日の最初の版の保存の形
private enum FirstVersion {
    @Model final class PlanBlock {
        @Attribute(.unique) var id: UUID
        var title: String
        var day: Date
        var start: Date
        var end: Date
        var sourceRaw: String
        var externalID: String?
        var isEdited: Bool
        var isDone: Bool
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        @Relationship(deleteRule: .cascade, inverse: \ActualSession.block) var sessions: [ActualSession]

        init(title: String, start: Date, end: Date, day: Date) {
            id = UUID()
            self.title = title
            self.day = day
            self.start = start
            self.end = end
            sourceRaw = "manual"
            isEdited = false
            isDone = false
            createdAt = .now
            updatedAt = .now
            sessions = []
        }
    }

    @Model final class ActualSession {
        @Attribute(.unique) var id: UUID
        var start: Date
        var end: Date?
        var block: PlanBlock?

        init(start: Date, end: Date?) {
            id = UUID()
            self.start = start
            self.end = end
        }
    }
}
