import CryptoKit
import Foundation

/// サーバーにログインできている人。キーチェーンに入れておく。
struct ServerAccount: Codable, Equatable {
    enum Provider: String, Codable { case apple, google }
    let id: String
    let provider: Provider
    let label: String?
    var refreshToken: String
}

/// 使っている間だけ持つ鍵。1時間ほどで切れる。
struct AccessToken {
    let value: String
    let expires: Date
}

/// Supabase（サーバー）とのやりとり。ログインと、同期。
/// Googleは合言葉（PKCE）を使うので、戻り先のリンクだけを盗まれてもログインできない。
struct AccountAPI {
    /// Supabase の Redirect URLs に `redirect` を登録し、アプリに戻れることを確かめたら true にする。
    /// false の間は、押しても最後まで進めないボタンを出さない。
    static let isRedirectReady = false
    static let scheme = "mystudyapp-v2"
    static let redirect = "\(scheme)://login"

    enum Failure: Error {
        case server, badLink
        /// ログインの期限が切れたか、アカウントが消えている
        case signedOut
    }

    private static let base = URL(string: "https://nrsrzantnjzcspiiakdh.supabase.co")!
    /// アプリに入れてよい公開用の鍵。ほかの人の行は、サーバー側の決まり（RLS）で読めない。
    private static let publicKey = "sb_publishable_abyNPu0Lqz-RU9u1MiKYlg_PyEWeK0_"

    private struct Settings: Decodable { let external: [String: Bool] }
    private struct Session: Decodable {
        struct User: Decodable {
            struct Metadata: Decodable { let full_name: String? }
            let id: String
            let email: String?
            let user_metadata: Metadata?
        }
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let user: User

        func account(_ provider: ServerAccount.Provider, label: String? = nil) -> ServerAccount {
            ServerAccount(id: user.id, provider: provider, label: label ?? user.user_metadata?.full_name ?? user.email, refreshToken: refresh_token)
        }
        /// 切れる少し前に取り直す
        var access: AccessToken { AccessToken(value: access_token, expires: .now.addingTimeInterval(expires_in - 60)) }
    }

    /// サーバーでオンになっているログインの方法
    func providers() async -> Set<ServerAccount.Provider>? {
        guard let data = try? await send("auth/v1/settings", method: "GET"),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return nil }
        var ready: Set<ServerAccount.Provider> = []
        if settings.external["apple"] == true { ready.insert(.apple) }
        if settings.external["google"] == true, Self.isRedirectReady { ready.insert(.google) }
        return ready
    }

    /// Appleが渡した証明書を、サーバーのログインと引きかえる。`nonce` は、ほかで盗まれた証明書を使わせないための一度きりの文字。
    func signInWithApple(token: String, nonce: String, name: String?) async throws -> (ServerAccount, AccessToken) {
        let data = try await send("auth/v1/token", query: ["grant_type": "id_token"], body: ["provider": "apple", "id_token": token, "nonce": nonce])
        let session = try JSONDecoder().decode(Session.self, from: data)
        return (session.account(.apple, label: name), session.access)
    }

    func startURL(verifier: String) -> URL {
        url("auth/v1/authorize", query: ["provider": "google", "redirect_to": Self.redirect,
                                         "code_challenge": Self.challenge(verifier), "code_challenge_method": "s256"])
    }

    /// 戻ってきたリンクの中の番号を、ログインの情報と引きかえる。
    func finish(_ url: URL, verifier: String) async throws -> (ServerAccount, AccessToken) {
        guard let code = Self.code(in: url) else { throw Failure.badLink }
        let data = try await send("auth/v1/token", query: ["grant_type": "pkce"], body: ["auth_code": code, "code_verifier": verifier])
        let session = try JSONDecoder().decode(Session.self, from: data)
        return (session.account(.google), session.access)
    }

    /// 使うたびに新しい鍵に変わるので、受け取ったらすぐ保存する。
    func accessToken(for account: ServerAccount) async throws -> (access: AccessToken, refresh: String) {
        let data = try await send("auth/v1/token", query: ["grant_type": "refresh_token"], body: ["refresh_token": account.refreshToken])
        let session = try JSONDecoder().decode(Session.self, from: data)
        return (session.access, session.refresh_token)
    }

    func signOut(token: String) async throws { try await send("auth/v1/logout", query: ["scope": "local"], body: [:], token: token) }
    func deleteAccount(token: String) async throws { try await send("rest/v1/rpc/delete_my_account", body: [:], token: token) }

    /// 自分の変更を送り、`since` よりあとに変わったものを受け取る。
    func exchange(since: Int64, records: [[String: Any]], token: String) async throws -> [String: Any] {
        let data = try await send("rest/v1/rpc/sync_exchange", body: ["p_since": since, "p_records": records], token: token)
        guard let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.server }
        return reply
    }

    // MARK: 合言葉

    static func makeVerifier() -> String {
        base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }))
    }

    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    /// Appleに渡すのは、文字そのものではなく、こちらの形
    static func hashed(_ nonce: String) -> String { SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined() }

    static func code(in url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "code" }?.value
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    // MARK: 通信

    private func url(_ path: String, query: [String: String]) -> URL {
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let url = Self.base.appending(path: path)
        return items.isEmpty ? url : url.appending(queryItems: items)
    }

    @discardableResult
    private func send(_ path: String, method: String = "POST", query: [String: String] = [:], body: [String: Any]? = nil, token: String? = nil) async throws -> Data {
        var request = URLRequest(url: url(path, query: query), timeoutInterval: 15)
        request.httpMethod = method
        request.setValue(Self.publicKey, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        // 期限切れの鍵や、消えたアカウントには 400 か 401・403 が返る
        case 401, 403: throw Failure.signedOut
        case 400 where query["grant_type"] == "refresh_token": throw Failure.signedOut
        default: throw Failure.server
        }
    }
}
