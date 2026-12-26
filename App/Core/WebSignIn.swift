import CryptoKit
import Foundation

/// Apple以外のログイン方法
enum WebMethod: String, Codable, CaseIterable {
    case google, email

    var label: String {
        switch self {
        case .google: "Google"
        case .email: "メール"
        }
    }
}

/// Google かメールでログインした人。キーチェーンに入れておく。
struct WebAccount: Codable, Equatable {
    let id: String
    let method: WebMethod
    let label: String?
    var refreshToken: String
}

/// Supabase のログインの窓口。合言葉（PKCE）を使うので、リンクだけを盗まれてもログインできない。
struct WebSignIn {
    /// Supabase の Redirect URLs に `redirect` を登録し、メールのリンクからアプリに戻れることを確かめたら true にする。
    /// false の間は、押しても最後まで進めないボタンを出さない。
    static let isRedirectReady = false
    static let scheme = "mystudyapp-v2"
    static let redirect = "\(scheme)://login"

    enum Failure: Error { case server, badLink }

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
        let user: User
    }

    /// サーバーでオンになっている方法だけを返す。
    func methods() async -> [WebMethod] {
        guard Self.isRedirectReady, let data = try? await send("auth/v1/settings", method: "GET"),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return [] }
        return WebMethod.allCases.filter { settings.external[$0.rawValue] == true }
    }

    func googleURL(verifier: String) -> URL {
        url("auth/v1/authorize", query: ["provider": "google", "redirect_to": Self.redirect,
                                         "code_challenge": Self.challenge(verifier), "code_challenge_method": "s256"])
    }

    func sendLink(to email: String, verifier: String) async throws {
        try await send("auth/v1/otp", query: ["redirect_to": Self.redirect],
                       body: ["email": email, "create_user": true,
                              "code_challenge": Self.challenge(verifier), "code_challenge_method": "s256"])
    }

    /// 戻ってきたリンクの中の番号を、ログインの情報と引きかえる。
    func finish(_ url: URL, verifier: String, method: WebMethod) async throws -> WebAccount {
        guard let code = Self.code(in: url) else { throw Failure.badLink }
        let data = try await send("auth/v1/token", query: ["grant_type": "pkce"], body: ["auth_code": code, "code_verifier": verifier])
        let session = try JSONDecoder().decode(Session.self, from: data)
        return WebAccount(id: session.user.id, method: method, label: session.user.user_metadata?.full_name ?? session.user.email,
                          refreshToken: session.refresh_token)
    }

    /// 使うたびに新しい鍵に変わるので、受け取ったらすぐ保存する。
    func accessToken(for account: WebAccount) async throws -> (access: String, refresh: String) {
        let data = try await send("auth/v1/token", query: ["grant_type": "refresh_token"], body: ["refresh_token": account.refreshToken])
        let session = try JSONDecoder().decode(Session.self, from: data)
        return (session.access_token, session.refresh_token)
    }

    func signOut(token: String) async throws { try await send("auth/v1/logout", query: ["scope": "local"], body: [:], token: token) }
    func deleteAccount(token: String) async throws { try await send("rest/v1/rpc/delete_my_account", body: [:], token: token) }

    // MARK: 合言葉

    static func makeVerifier() -> String {
        base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }))
    }

    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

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
        guard let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else { throw Failure.server }
        return data
    }
}
