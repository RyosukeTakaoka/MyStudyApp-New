import XCTest
@testable import PlanShift

final class ScheduleEngineTests: XCTestCase {
    private let day = Cal.startOfDay(Date(timeIntervalSince1970: 1_798_200_000))

    private func at(_ hour: Int, _ minute: Int = 0) -> Date { Cal.time(hour * 60 + minute, on: day) }
    private func slot(_ start: Date, _ end: Date, pending: Bool = true) -> Slot {
        Slot(id: UUID(), start: start, end: end, isPending: pending)
    }
    private func snap(_ minutes: Double, _ slot: Slot, _ slots: [Slot]) -> TimeInterval {
        ScheduleEngine.snappedDelta(minutes * 60, moving: slot.id, in: slots, dayStart: day, dayLimit: day.addingTimeInterval(27 * 3600))
    }

    @MainActor
    func testGoalAfterMidnightBelongsToTheNextDay() {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "goal-test")!)
        settings.goalMinutes = 30
        XCTAssertEqual(settings.goal(on: day), at(24, 30))
        settings.goalMinutes = 23 * 60
        XCTAssertEqual(settings.goal(on: day), at(23))
    }

    func testMovingLaterPushesEverythingBehindAndTheEndOfDay() {
        let done = slot(at(13), at(13, 45), pending: false)
        let document = slot(at(13, 45), at(14, 45))
        let gym = slot(at(16), at(17))
        let english = slot(at(21), at(22, 5))
        let slots = [english, gym, document, done]

        let delta = snap(13, document, slots)
        XCTAssertEqual(delta, 15 * 60)
        let moved = ScheduleEngine.shift(document.id, by: delta, in: slots)
        XCTAssertNil(moved[done.id])
        XCTAssertEqual(moved[document.id], at(14))
        XCTAssertEqual(moved[gym.id], at(16, 15))
        XCTAssertEqual(moved[english.id], at(21, 15))
    }

    func testMovingEarlierStopsAtThePreviousPlan() {
        let first = slot(at(9), at(10))
        let second = slot(at(10, 20), at(11))
        XCTAssertEqual(snap(-60, second, [first, second]), -15 * 60)
        XCTAssertEqual(snap(-5, second, [first, second]), 0)
    }

    func testMovingLaterStopsAtTheDayLimit() {
        let last = slot(at(22), at(23, 30))
        XCTAssertEqual(snap(10 * 60, last, [last]), 3.5 * 3600)
    }

    func testRunningOverIsAbsorbedByGapsAndOnlyPushesWhatItHits() {
        let running = slot(at(9), at(10), pending: false)
        let next = slot(at(10, 15), at(11))
        let later = slot(at(13), at(14))
        let slots = [running, next, later]
        XCTAssertEqual(ScheduleEngine.projectedEnd(slots, busyUntil: at(10, 10), now: at(9, 50)), at(14))
        XCTAssertEqual(ScheduleEngine.pushed(slots, busyUntil: at(10, 30), now: at(10, 30)), [next.id: at(10, 30)])
        XCTAssertEqual(ScheduleEngine.projectedEnd(slots, busyUntil: at(12, 30), now: at(10, 30)), at(14, 15))
    }

    func testProjectedEndWithNothingLeftIsTheLastPlan() {
        let slots = [slot(at(9), at(10), pending: false), slot(at(11), at(12))]
        XCTAssertEqual(ScheduleEngine.projectedEnd(slots, busyUntil: nil, now: at(20)), at(12))
        XCTAssertNil(ScheduleEngine.projectedEnd([], busyUntil: nil, now: at(20)))
    }

    /// 時間がすぎた予定と、もう終わった予定の長さは、終わる時刻に足されない
    func testPassedAndFinishedPlansDoNotDelayTheEnd() {
        let running = slot(at(9), at(10), pending: false)
        let passed = slot(at(10), at(11))
        let finished = slot(at(12), at(13), pending: false)
        let last = slot(at(14), at(15))
        let slots = [running, passed, finished, last]
        XCTAssertEqual(ScheduleEngine.projectedEnd(slots, busyUntil: at(12), now: at(11, 30)), at(15))
        XCTAssertEqual(ScheduleEngine.projectedEnd(slots, busyUntil: at(14, 20), now: at(11, 30)), at(15, 20))
    }

    func testRemarkIgnoresFiveMinutes() {
        func remark(_ late: Double, _ length: Double) -> String {
            ScheduleEngine.remark(plannedStart: at(9), plannedDuration: 3600,
                                  actualStart: at(9).addingTimeInterval(late * 60), actualDuration: length * 60)
        }
        XCTAssertEqual(remark(5, 55), "予定どおり")
        XCTAssertEqual(remark(15, 30), "15分おくれて開始・30分短かった")
        XCTAssertEqual(remark(-10, 60), "10分早く開始")
        XCTAssertEqual(remark(0, 130), "1時間10分長かった")
    }

    func testMorningSummaryComesOnceAfterFourInTheMorning() {
        let next = Cal.adding(days: 1, to: day)
        func show(_ last: Date?, _ now: Date, plans: Bool = true) -> Date? {
            MorningSummary.dayToShow(last: last, now: now) { _ in plans }
        }
        XCTAssertNil(show(nil, at(8)), "入れた日は出さない")
        XCTAssertNil(show(day, at(27, 59)), "朝4時までは前の日のつづき")
        XCTAssertEqual(show(day, at(28)), day)
        XCTAssertNil(show(day, at(32), plans: false))
        XCTAssertNil(show(next, at(32)), "2回目は出さない")
    }

    func testOpeningMotionPlaysAgainOnTheNextDay() {
        XCTAssertFalse(MorningSummary.isNewDay(since: at(8), now: at(23)))
        XCTAssertFalse(MorningSummary.isNewDay(since: at(23), now: at(27, 59)), "朝4時までは前の日のつづき")
        XCTAssertTrue(MorningSummary.isNewDay(since: at(23), now: at(28)))
        XCTAssertTrue(MorningSummary.isNewDay(since: at(27), now: at(32)), "夜中に使ったあとの朝")
    }

    func testOverlappingPlansGetTheirOwnLanes() {
        let a = slot(at(9), at(11)), b = slot(at(10), at(12)), c = slot(at(12), at(13))
        let lanes = ScheduleEngine.lanes([a, b, c])
        XCTAssertEqual(lanes[a.id]?.lane, 0)
        XCTAssertEqual(lanes[b.id]?.lane, 1)
        XCTAssertEqual(lanes[a.id]?.count, 2)
        XCTAssertEqual(lanes[c.id]?.count, 1)
    }
}

@MainActor
final class ScheduleStoreTests: XCTestCase {
    private let day = Cal.startOfDay(Date(timeIntervalSince1970: 1_798_200_000))
    private func at(_ hour: Int, _ minute: Int = 0) -> Date { Cal.time(hour * 60 + minute, on: day) }

    func testOverrunNeverRaisesThePercentAboveWhatWasPlanned() {
        let store = ScheduleStore(inMemory: true)
        let long = store.add(title: "定例", start: at(9), end: at(10))
        store.startSession(on: long, at: at(9))
        store.closeSession(on: long, at: at(10, 30))
        store.markDone(long)
        store.add(title: "やらなかった", start: at(11), end: at(12))
        store.add(title: "これから", start: at(20), end: at(21))

        let stats = store.stats(store.blocks(on: day), now: at(13))
        XCTAssertEqual(stats.percent, 50)
        XCTAssertEqual(stats.over, 30 * 60)
    }

    func testCheckedPlanWithoutARecordCountsAsDoneButHasNoRemark() {
        let store = ScheduleStore(inMemory: true)
        let block = store.add(title: "メモ書き", start: at(9), end: at(10))
        store.markDone(block)
        let stats = store.stats([block], now: at(11))
        XCTAssertEqual(stats.percent, 100)
        XCTAssertEqual(stats.actual, 0)
        XCTAssertNil(block.remark)
        store.markNotDone(block)
        XCTAssertEqual(store.stats([block], now: at(11)).percent, 0)
    }

    func testCalendarSyncKeepsWhatTheUserChanged() {
        let store = ScheduleStore(inMemory: true)
        func plan(_ id: String, _ hour: Int) -> IncomingPlan {
            IncomingPlan(externalID: id, title: id, start: at(hour), end: at(hour + 1))
        }
        func sync(_ plans: [IncomingPlan]) {
            store.sync(plans, source: .calendar, from: day, to: Cal.adding(days: 1, to: day))
        }
        func start(_ id: String) -> Date? { store.blocks(on: day).first { $0.externalID == id }?.start }

        sync([plan("moved", 9), plan("deleted", 11), plan("same", 13), plan("gone", 15)])
        let blocks = store.blocks(on: day)
        store.move([blocks[0].id: at(9, 30)], in: blocks)
        store.delete(blocks[1])

        sync([plan("moved", 9), plan("deleted", 11), plan("same", 14)])
        XCTAssertEqual(start("moved"), at(9, 30))
        XCTAssertNil(start("deleted"))
        XCTAssertEqual(start("same"), at(14))
        XCTAssertNil(start("gone"))
    }
}
