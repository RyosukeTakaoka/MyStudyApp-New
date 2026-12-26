import Foundation
import Observation

/// AIとつなぐための控え。`url` はAIに貼るもの、`deviceKey` はこの端末だけが持つ、予定を受け取るための鍵。
struct ConnectorAccount: Codable, Equatable {
    var url: String
    let deviceKey: String
}

/// AIから1回に届く予定のまとまり
struct PlanDelivery: Decodable {
    struct Plan: Decodable {
        let title: String
        let start: Date
        let end: Date
        /// 時刻を決めない「やること」。`start` はその日の0時。
        var timeless: Bool?
    }
    let id: String
    let plans: [Plan]
    /// 立て直しの時は true。同じ日の、まだ始めていないAIの予定と入れかえる。
    let replacesDays: Bool
}

/// AIが予定を立てる時に使う、この人の場所と、1日を終えたい時刻
struct ConnectorProfile {
    var timeZone = TimeZone.current.identifier
    var goalMinutes: Int
}

/// 受付（supabase/functions/connector）とのやりとり
struct ConnectorAPI {
    enum Failure: Error { case unknownDevice, server }

    private static let endpoint = URL(string: "https://nrsrzantnjzcspiiakdh.supabase.co/functions/v1/connector")!

    func create(_ profile: ConnectorProfile) async throws -> ConnectorAccount {
        try await decode(send("create", profile: profile))
    }

    func rotate(deviceKey: String) async throws -> String {
        struct Reply: Decodable { let url: String }
        let reply: Reply = try await decode(send("rotate", deviceKey: deviceKey))
        return reply.url
    }

    func pull(_ profile: ConnectorProfile, deviceKey: String) async throws -> [PlanDelivery] {
        struct Reply: Decodable { let batches: [PlanDelivery] }
        let reply: Reply = try await decode(send("pull", profile: profile, extra: ["version": 2], deviceKey: deviceKey))
        return reply.batches
    }

    /// 端末に保存できたことを知らせる。サーバーはこれを受けて予定を消す。
    func acknowledge(_ ids: [String], deviceKey: String) async throws {
        _ = try await send("ack", extra: ["ids": ids], deviceKey: deviceKey)
    }

    /// AIに見せる写しを置く。`json` が nil なら、置いてある写しを消す。
    func share(_ json: Any?, deviceKey: String) async throws {
        _ = try await send("share", extra: ["data": json ?? NSNull()], deviceKey: deviceKey)
    }

    func delete(deviceKey: String) async throws {
        _ = try await send("delete", deviceKey: deviceKey)
    }

    private func send(_ action: String, profile: ConnectorProfile? = nil, extra: [String: Any] = [:], deviceKey: String? = nil) async throws -> Data {
        var body = extra
        body["action"] = action
        if let profile {
            body["timeZone"] = profile.timeZone
            body["goalMinutes"] = profile.goalMinutes
        }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let deviceKey { request.setValue(deviceKey, forHTTPHeaderField: "x-device-key") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 401: throw Failure.unknownDevice
        default: throw Failure.server
        }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        return try decoder.decode(T.self, from: data)
    }
}

/// AIとつながっているかどうかと、専用URLの出し入れ
@MainActor @Observable
final class ConnectorStore {
    private(set) var account: ConnectorAccount?
    /// 長く使わなかったなどで、サーバーから消えていた
    private(set) var didExpire = false
    @ObservationIgnored private let api = ConnectorAPI()
    @ObservationIgnored private let isDemo: Bool
    /// 最後に置いた写し。同じ中身を何度も送らないために覚えておく。
    @ObservationIgnored private var lastShared: Data?
    @ObservationIgnored private var isSharing = false
    private static let sharedKey = "hasSharedWithAI"

    init(isDemo: Bool) {
        self.isDemo = isDemo
        guard !isDemo else { return }
        account = Keychain.read("connector").flatMap { try? JSONDecoder().decode(ConnectorAccount.self, from: Data($0.utf8)) }
    }

    func create(_ profile: ConnectorProfile) async throws {
        guard account == nil else { return }
        lastShared = nil
        save(isDemo ? ConnectorAccount(url: "https://example.com/mcp/mihon-1", deviceKey: "demo") : try await api.create(profile))
    }

    /// 前のURLは、その場で使えなくなる。
    func replaceURL() async throws {
        guard var current = account else { return }
        do {
            current.url = isDemo ? "https://example.com/mcp/mihon-2" : try await api.rotate(deviceKey: current.deviceKey)
        } catch ConnectorAPI.Failure.unknownDevice {
            expire()
            return
        }
        save(current)
    }

    func disconnect() async throws {
        if let account, !isDemo {
            // サーバーにもう無いなら、消えているのと同じ
            do { try await api.delete(deviceKey: account.deviceKey) } catch ConnectorAPI.Failure.unknownDevice {}
        }
        forget()
        didExpire = false
    }

    /// 届いている予定。通信できない時は空で返し、次に開いた時にまた取りに行く。
    func fetch(_ profile: ConnectorProfile) async -> [PlanDelivery] {
        guard let account, !isDemo else { return [] }
        do {
            let deliveries = try await api.pull(profile, deviceKey: account.deviceKey)
            // 待っている間につなぐのをやめていたら、入れない
            return self.account?.deviceKey == account.deviceKey ? deliveries : []
        } catch ConnectorAPI.Failure.unknownDevice {
            if self.account?.deviceKey == account.deviceKey { expire() }
            return []
        } catch {
            return []
        }
    }

    /// 失敗しても、次に同じ予定が届くだけ。二重には入らない（`ScheduleStore.receive`）。
    func acknowledge(_ deliveries: [PlanDelivery]) async {
        guard let account else { return }
        try? await api.acknowledge(deliveries.map(\.id), deviceKey: account.deviceKey)
    }

    /// 予定と記録の写しを置く。nil なら消す。失敗したら、次に変わった時か、開き直した時にまた送る。
    func share(_ snapshot: [String: Any]?) async {
        guard let account, !isDemo, !isSharing else { return }
        let defaults = UserDefaults.standard
        let data = snapshot.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
        if let data { guard data != lastShared else { return } } else { guard defaults.bool(forKey: Self.sharedKey) else { return } }
        isSharing = true
        defer { isSharing = false }
        // 途中で切れても「消し忘れ」にならないように、送る前にしるしを付ける
        if data != nil { defaults.set(true, forKey: Self.sharedKey) }
        do {
            try await api.share(snapshot, deviceKey: account.deviceKey)
            lastShared = data
            if data == nil { defaults.removeObject(forKey: Self.sharedKey) }
        } catch {}
    }

    private func save(_ new: ConnectorAccount) {
        account = new
        didExpire = false
        guard !isDemo, let data = try? JSONEncoder().encode(new) else { return }
        Keychain.write("connector", String(decoding: data, as: UTF8.self))
    }

    private func expire() {
        forget()
        didExpire = true
    }

    private func forget() {
        account = nil
        lastShared = nil
        guard !isDemo else { return }
        Keychain.delete("connector")
        // 受付といっしょに、写しもサーバーから消えている
        UserDefaults.standard.removeObject(forKey: Self.sharedKey)
    }
}
