import XCTest
@testable import PlanShift

@MainActor
final class ConnectorTests: XCTestCase {
    private let day = Cal.startOfDay(Date(timeIntervalSinceReferenceDate: 820_000_000))
    private func at(_ hour: Int) -> Date { Cal.time(hour * 60, on: day) }
    private func delivery(_ id: String, _ plans: [(String, Int)], replaces: Bool = false) -> PlanDelivery {
        PlanDelivery(id: id, plans: plans.map { .init(title: $0.0, start: at($0.1), end: at($0.1 + 1)) }, replacesDays: replaces)
    }
    private func titles(_ store: ScheduleStore) -> [String] { store.blocks(on: day).map(\.title) }

    func testTheSameDeliveryIsAddedOnlyOnce() {
        let store = ScheduleStore(inMemory: true)
        let first = delivery("a", [("企画書", 9), ("返信", 10)])
        XCTAssertEqual(store.receive([first], now: at(8)), 2)
        store.delete(store.blocks(on: day)[0])
        XCTAssertEqual(store.receive([first], now: at(8)), 0)
        XCTAssertEqual(titles(store), ["返信"])
        XCTAssertEqual(store.blocks(on: day)[0].sourceRaw, PlanSource.ai.rawValue)
    }

    func testReplanningKeepsWhatHappenedAndWhatTheUserMade() {
        let store = ScheduleStore(inMemory: true)
        store.add(title: "手入力", start: at(20), end: at(21))
        store.receive([delivery("a", [("過ぎた", 9), ("始めた", 14), ("ずらした", 15), ("まだ", 16)])], now: at(8))
        let blocks = store.blocks(on: day)
        store.startSession(on: blocks[1], at: at(14))
        store.move([blocks[2].id: at(17)], in: blocks)

        let again = [delivery("b", [("新しい", 18)], replaces: true)]
        XCTAssertEqual(store.receive(again, now: at(14)), 1)
        XCTAssertEqual(titles(store), ["過ぎた", "始めた", "ずらした", "新しい", "手入力"])
        // 受け取った知らせが届かず、もう一度来ても変わらない
        XCTAssertEqual(store.receive(again, now: at(14)), 0)
        XCTAssertEqual(titles(store), ["過ぎた", "始めた", "ずらした", "新しい", "手入力"])
    }

    /// 本物の受付を通す。TEST_RUNNER_LIVE_CONNECTOR=1 を付けた時だけ動く。
    func testLiveDeliveryFromAI() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_CONNECTOR"] == "1")
        let api = ConnectorAPI()
        let profile = ConnectorProfile(timeZone: "Asia/Tokyo", goalMinutes: 23 * 60)
        let account = try await api.create(profile)
        let start = Date.now.addingTimeInterval(3600).formatted(.iso8601)
        let end = Date.now.addingTimeInterval(7200).formatted(.iso8601)
        var request = URLRequest(url: URL(string: account.url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": "add_plans", "arguments": ["plans": [["title": "本物の道", "start": start, "end": end]]]],
        ])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)

        let deliveries = try await api.pull(profile, deviceKey: account.deviceKey)
        let store = ScheduleStore(inMemory: true)
        XCTAssertEqual(store.receive(deliveries, now: .now), 1)
        try await api.acknowledge(deliveries.map(\.id), deviceKey: account.deviceKey)
        let left = try await api.pull(profile, deviceKey: account.deviceKey)
        XCTAssertTrue(left.isEmpty)
        let newURL = try await api.rotate(deviceKey: account.deviceKey)
        XCTAssertNotEqual(newURL, account.url)
        try await api.delete(deviceKey: account.deviceKey)
        do {
            _ = try await api.pull(profile, deviceKey: account.deviceKey)
            XCTFail("消したあとも受け取れてしまう")
        } catch ConnectorAPI.Failure.unknownDevice {}
    }
}
