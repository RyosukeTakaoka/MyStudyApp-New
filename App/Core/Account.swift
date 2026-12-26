import AuthenticationServices
import Foundation
import Observation

/// ログインしている人。サーバーにもログインできていれば（`server`）、ほかの端末と同期できる。
@MainActor @Observable
final class AccountStore {
    private var appleUserID: String?
    private var appleName: String?
    private(set) var server: ServerAccount?
    /// サーバーで使えるログインの方法。まだ確かめていない時は nil。
    private(set) var ready: Set<ServerAccount.Provider>?
    /// 期限切れなどで、サーバーのログインだけが外れた
    private(set) var needsLoginAgain = false
    @ObservationIgnored private let api = AccountAPI()
    @ObservationIgnored private let isDemo: Bool
    @ObservationIgnored private var access: AccessToken?
    @ObservationIgnored private var renewing: Task<String, Error>?

    init(isDemo: Bool) {
        self.isDemo = isDemo
        guard !isDemo else {
            ready = [.apple, .google]
            return
        }
        appleUserID = Keychain.read("appleUserID")
        appleName = Keychain.read("appleUserName")
        server = Keychain.read("serverAccount").flatMap { try? JSONDecoder().decode(ServerAccount.self, from: Data($0.utf8)) }
    }

    var isSignedIn: Bool { appleUserID != nil || server != nil }
    var name: String? { server?.label ?? appleName }
    var isGoogle: Bool { server?.provider == .google }
    var methodLabel: String { isGoogle ? "Google" : "Apple" }
    var canUseGoogle: Bool { ready?.contains(.google) == true }
    /// サーバーでまだオンになっていない時は、押しても失敗するボタンを出さない。電波がなくて分からない時は出す。
    var canUseApple: Bool { ready?.contains(.apple) != false }
    var canSignIn: Bool { canUseApple || canUseGoogle }

    func checkProviders() async {
        guard !isDemo, let found = await api.providers() else { return }
        ready = found
    }

    // MARK: ログイン

    /// `openBrowser` は、ログインの画面を開いて、戻ってきたリンクを返す。
    func signInWithGoogle(openBrowser: (URL) async throws -> URL) async throws {
        let verifier = AccountAPI.makeVerifier()
        let back = try await openBrowser(api.startURL(verifier: verifier))
        let (account, access) = try await api.finish(back, verifier: verifier)
        signOut()
        enter(account, access)
    }

    /// まず端末の中だけでログインし、サーバーがAppleに対応していれば、続けてサーバーにも入る。
    /// サーバーに入れなくても、アプリはそのまま使える（同期だけができない）。
    func signIn(_ credential: ASAuthorizationAppleIDCredential, nonce: String) async {
        signOut()
        appleUserID = credential.user
        Keychain.write("appleUserID", credential.user)
        // 名前は、はじめてログインした時の1回しか渡されない
        if let parts = credential.fullName {
            let formatted = PersonNameComponentsFormatter().string(from: parts)
            if !formatted.isEmpty { Keychain.write("appleUserName", formatted) }
        }
        appleName = Keychain.read("appleUserName")
        guard let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { return }
        await checkProviders()
        guard ready?.contains(.apple) == true else { return }
        do {
            let (account, access) = try await api.signInWithApple(token: token, nonce: nonce, name: appleName)
            enter(account, access)
        } catch {
            needsLoginAgain = true
        }
    }

    #if DEBUG
    /// テスト用。画面を通さずに、サーバーのログインだけを入れる。
    func enterForTesting(refreshToken: String) async throws {
        let empty = ServerAccount(id: "", provider: .apple, label: nil, refreshToken: refreshToken)
        let tokens = try await api.accessToken(for: empty)
        let id = try TokenReader.read(tokens.access.value)
        enter(ServerAccount(id: id, provider: .apple, label: "テスト", refreshToken: tokens.refresh), tokens.access)
    }

    private enum TokenReader {
        /// 鍵の真ん中に書いてある、本人の番号
        static func read(_ token: String) throws -> String {
            var part = token.split(separator: ".")[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while part.count % 4 != 0 { part += "=" }
            let body = try JSONSerialization.jsonObject(with: Data(base64Encoded: part) ?? Data()) as? [String: Any]
            return body?["sub"] as? String ?? ""
        }
    }
    #endif

    private func enter(_ account: ServerAccount, _ access: AccessToken) {
        self.access = access
        needsLoginAgain = false
        save(account)
    }

    private func save(_ account: ServerAccount) {
        server = account
        if let data = try? JSONEncoder().encode(account) { Keychain.write("serverAccount", String(decoding: data, as: UTF8.self)) }
    }

    // MARK: サーバーの鍵

    /// いま使える鍵。切れていたら取り直す。同時に何度呼ばれても、取り直すのは1回だけ。
    func accessToken() async throws -> String {
        if let access, access.expires > .now { return access.value }
        if let renewing { return try await renewing.value }
        guard let account = server else { throw AccountAPI.Failure.signedOut }
        let task = Task { [api] in
            do {
                let tokens = try await api.accessToken(for: account)
                // 待っている間にログアウトしていたら、もう使わない
                guard server?.id == account.id else { throw AccountAPI.Failure.signedOut }
                var renewed = account
                renewed.refreshToken = tokens.refresh
                save(renewed)
                access = tokens.access
                return tokens.access.value
            } catch AccountAPI.Failure.signedOut {
                if server?.id == account.id { loseServer() }
                throw AccountAPI.Failure.signedOut
            }
        }
        renewing = task
        defer { renewing = nil }
        return try await task.value
    }

    func exchange(since: Int64, records: [[String: Any]]) async throws -> [String: Any] {
        do {
            return try await api.exchange(since: since, records: records, token: accessToken())
        } catch AccountAPI.Failure.signedOut {
            // 鍵が途中で使えなくなった時は、1回だけ取り直してみる
            access = nil
            return try await api.exchange(since: since, records: records, token: accessToken())
        }
    }

    private func loseServer() {
        server = nil
        access = nil
        needsLoginAgain = true
        Keychain.delete("serverAccount")
    }

    // MARK: ログアウトと削除

    /// サーバーにあるアカウントと、同期したデータを消す。
    func deleteFromServer() async throws {
        guard server != nil else { return }
        try await api.deleteAccount(token: accessToken())
    }

    func signOut() {
        let old = server
        let oldAccess = access
        appleUserID = nil
        appleName = nil
        server = nil
        access = nil
        needsLoginAgain = false
        guard !isDemo else { return }
        Keychain.delete("appleUserID")
        Keychain.delete("serverAccount")
        // サーバーに残るログインの記録も消す。通信できなくても、この端末からはもうログアウトしている。
        if let old {
            Task { [api] in
                let token: String? = if let oldAccess, oldAccess.expires > .now { oldAccess.value } else { try? await api.accessToken(for: old).access.value }
                if let token { try? await api.signOut(token: token) }
            }
        }
    }

    /// 名前もふくめて、この端末に残っているログインの情報を消す。
    func forget() {
        signOut()
        if !isDemo { Keychain.delete("appleUserName") }
    }

    /// 設定アプリで「Appleでサインイン」をやめていたら、こちらもログアウトする。
    func checkStillValid() async {
        guard let appleUserID, !isDemo else { return }
        let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: appleUserID)
        if state == .revoked { signOut() }
    }
}
