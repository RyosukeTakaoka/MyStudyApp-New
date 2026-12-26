import AuthenticationServices
import SwiftUI

/// ログインのボタンのまとまり。はじめの画面と設定の両方で使う。
struct SignInButtons: View {
    let onFinish: (Bool) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webSession
    @State private var isBusy = false

    var body: some View {
        VStack(spacing: 12) {
            if app.account.canUseApple { AppleSignInButton(onFinish: onFinish) }
            if app.account.canUseGoogle {
                Button(action: signInWithGoogle) {
                    HStack(spacing: 8) {
                        Image("GoogleG").resizable().frame(width: 18, height: 18)
                        Text("Googleでサインイン")
                    }
                }
                .buttonStyle(PillButtonStyle(isQuiet: true))
                .disabled(isBusy)
                .accessibilityIdentifier("signInGoogle")
            }
        }
        .task { await app.account.checkProviders() }
    }

    private func signInWithGoogle() {
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await app.account.signInWithGoogle {
                    try await webSession.authenticate(using: $0, callback: .customScheme(AccountAPI.scheme), additionalHeaderFields: [:])
                }
                onFinish(true)
            } catch {
                // 自分でやめた時は何も出さない
                if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { onFinish(false) }
            }
        }
    }
}
