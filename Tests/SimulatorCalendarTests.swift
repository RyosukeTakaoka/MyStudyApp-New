#if targetEnvironment(simulator)
import EventKit
import XCTest
@testable import PlanShift

/// シミュレータのカレンダーに見本の予定を2つ入れて、読みこめるか確かめる。実機では動かない。
/// 先に許可が必要: xcrun simctl privacy <ID> grant calendar com.ryosuketakaoka.MyStudyApp.v2
@MainActor
final class SimulatorCalendarTests: XCTestCase {
    func testReadsTodaysEventsFromTheRealCalendar() throws {
        let reader = CalendarReader()
        try XCTSkipUnless(reader.isAuthorized, "カレンダーの許可がない")
        let store = EKEventStore()
        let today = Cal.startOfDay(Date())
        let tomorrow = Cal.adding(days: 1, to: today)
        let titles = ["見本：打ち合わせ", "見本：英語の勉強"]
        for old in store.events(matching: store.predicateForEvents(withStart: today, end: tomorrow, calendars: nil))
        where titles.contains(old.title) {
            try store.remove(old, span: .thisEvent)
        }
        for (title, start, end) in [(titles[0], 10 * 60, 11 * 60), (titles[1], 21 * 60, 22 * 60 + 5)] {
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = Cal.time(start, on: today)
            event.endDate = Cal.time(end, on: today)
            event.calendar = store.defaultCalendarForNewEvents
            try store.save(event, span: .thisEvent)
        }
        let plans = reader.plans(from: today, to: tomorrow).filter { titles.contains($0.title) }
        XCTAssertEqual(plans.count, 2)
        XCTAssertEqual(plans.map(\.end).max(), Cal.time(22 * 60 + 5, on: today))
    }
}
#endif
