import AuthenticationServices
import SwiftUI

/// ログインのボタンのまとまり。はじめの画面と設定の両方で使う。
struct SignInButtons: View {
    let onFinish: (Bool) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webSession
    @State private var isWritingEmail = false
    @State private var isBusy = false

    var body: some View {
        VStack(spacing: 12) {
            AppleSignInButton(onFinish: onFinish)
            ForEach(app.account.webMethods, id: \.self) { method in
                Button { start(method) } label: {
                    HStack(spacing: 8) {
                        switch method {
                        case .google: Image("GoogleG").resizable().frame(width: 18, height: 18)
                        case .email: Image(systemName: "envelope.fill")
                        }
                        Text("\(method.label)でサインイン")
                    }
                }
                .buttonStyle(PillButtonStyle(isQuiet: true))
                .disabled(isBusy)
                .accessibilityIdentifier("signIn-\(method.rawValue)")
            }
        }
        .task { await app.account.loadWebMethods() }
        .sheet(isPresented: $isWritingEmail) { EmailSignInView() }
    }

    private func start(_ method: WebMethod) {
        guard method == .google else {
            isWritingEmail = true
            return
        }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let url = try await webSession.authenticate(using: app.account.beginGoogle(), callback: .customScheme(WebSignIn.scheme),
                                                            additionalHeaderFields: [:])
                onFinish(await app.account.finishWebSignIn(url))
            } catch {
                // 自分でやめた時は何も出さない
                if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { onFinish(false) }
            }
        }
    }
}

/// メールアドレスを入れると、ログインのリンクが届く。パスワードは使わない。
private struct EmailSignInView: View {
    private enum Phase { case writing, sending, sent, failed }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var phase: Phase = .writing
    @FocusState private var isFocused: Bool

    private var trimmed: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if phase == .sent {
                        Text("メールを送りました").font(.title2.bold())
                        Text("\(trimmed) に届いたリンクを、このiPhoneで押してください。このアプリに戻って、ログインが終わります。")
                            .font(.body).foregroundStyle(Palette.secondary)
                        Button("別のアドレスにする") { phase = .writing }.buttonStyle(PillButtonStyle(isQuiet: true))
                    } else {
                        Text("ログイン用のリンクをメールで送ります。パスワードはいりません。").font(.body).foregroundStyle(Palette.secondary)
                        TextField("メールアドレス", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isFocused)
                            .padding(16)
                            .card()
                        if phase == .failed {
                            Text("送れませんでした。アドレスと通信を確認して、少し待ってからためしてください。")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.over)
                        }
                        Button(phase == .sending ? "送っています…" : "リンクを送る", action: send)
                            .buttonStyle(PillButtonStyle())
                            .disabled(phase == .sending || !trimmed.contains("@"))
                            .opacity(trimmed.contains("@") ? 1 : 0.4)
                    }
                }
                .padding(16)
            }
            .background(Palette.background)
            .navigationTitle("メールでサインイン")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("とじる") { dismiss() } } }
            .onAppear { isFocused = true }
        }
        .presentationDetents([.medium, .large])
        .onChange(of: app.account.isSignedIn) { _, isSignedIn in if isSignedIn { dismiss() } }
    }

    private func send() {
        phase = .sending
        Task { phase = await app.account.sendLoginLink(to: trimmed) ? .sent : .failed }
    }
}
