import SwiftUI

/// 設定のタブ
struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section("目標") { GoalFields() }
                    section("予定") {
                        link("色とラベル", "予定の名前から自動で付きます。自分でも作れます") { LabelListView() }
                            .accessibilityIdentifier("labelLink")
                    }
                    section("画面") {
                        Picker("明るさ", selection: $settings.appearance) {
                            ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Toggle(isOn: $settings.reducesMotion) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("視差効果を減らす")
                                Text("画面の動きを少なくします。iPhoneの設定でオンにしている時は、ここがオフでも少なくなります。").font(.footnote).foregroundStyle(Palette.secondary)
                            }
                        }
                        .tint(Palette.actual)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .card()
                        .accessibilityIdentifier("reducesMotion")
                    }
                    if app.mode != .sample {
                        section("カレンダー") {
                            link("カレンダーの予定", settings.calendarOn ? settings.calendarPlace.label : "読みこまない") {
                                ScrollView { CalendarChoicePage().frame(maxWidth: 640).padding(16).frame(maxWidth: .infinity) }.background(Palette.background)
                            }
                            .accessibilityIdentifier("calendarLink")
                        }
                        section("使うもの") { FeatureSwitches().card() }
                        section("AI") {
                            AIChoiceList(selection: $settings.aiChoice)
                            if app.connector.account != nil || (settings.aiChoice ?? .later) != .later { ConnectorCard() }
                        }
                        section("アカウントと同期") {
                            link(app.account.isSignedIn ? (app.account.name ?? "\(app.account.methodLabel)でログイン中") : "ログインしていません",
                                 app.account.isSignedIn ? SyncStatus.text(app) : "ログインすると、iPhoneとiPadで同じ予定を使えます") { AccountView() }
                                .accessibilityIdentifier("accountLink")
                        }
                    }
                    section("このアプリについて") {
                        VStack(spacing: 0) {
                            button("使い方", "questionmark.circle") { app.isShowingGuide = true }
                            if app.mode != .sample {
                                Palette.line.frame(height: 1)
                                button("見本でためす", "eye") { app.openSample() }.accessibilityIdentifier("openSample")
                            }
                        }
                        .card()
                        link("プライバシーポリシー", "何を、どこに保存するか") { PrivacyView() }
                            .accessibilityIdentifier("privacyLink")
                    }
                    Text("バージョン \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")（\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")）")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: 640)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.background)
            .navigationTitle("設定")
        }
    }

    private func link(_ title: String, _ detail: String, @ViewBuilder to destination: () -> some View) -> some View {
        NavigationLink(destination: destination) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.footnote).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .contentShape(.rect)
            .card()
        }
        .buttonStyle(.plain)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: symbol).foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
            content()
        }
    }
}

/// 同期のようすを、短いことばにする
@MainActor
enum SyncStatus {
    static func text(_ app: AppModel) -> String {
        if app.account.needsLoginAgain { return "もう一度ログインすると、同期できます" }
        guard app.account.server != nil else { return "この端末だけに保存しています" }
        if app.sync.status == .failed { return "同期できませんでした。通信がもどると、自動でやり直します" }
        guard let last = app.sync.lastSuccess else { return "同期しています" }
        return "自動で同期しています（最後は \(Cal.isSameDay(last, .now) ? "" : Fmt.day(last) + " ")\(Fmt.time(last))）"
    }
}

/// App Store で必要な、アプリの中からのアカウント削除
struct AccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false
    @State private var isDeleting = false
    @State private var isOfferingLocal = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if app.account.isSignedIn {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.account.name ?? "名前なし").font(.title2.bold())
                        Text("\(app.account.methodLabel)でログイン中").font(.subheadline).foregroundStyle(Palette.secondary)
                        Text(SyncStatus.text(app)).font(.subheadline).foregroundStyle(app.sync.status == .failed ? Palette.over : Palette.secondary)
                            .accessibilityIdentifier("syncStatus")
                    }
                    if app.account.server != nil {
                        Text("予定・タイマー・ラベル・目標が、同じアカウントでログインしたiPhoneとiPadで同じになります。iPhoneのカレンダーと、AIをつなぐURLは、端末ごとです。")
                            .font(.footnote).foregroundStyle(Palette.secondary)
                    } else {
                        SignInButtons { if !$0 { message = "ログインできませんでした。時間をおいてためしてください。" } }
                    }
                    Button("ログアウト") { app.account.signOut() }.buttonStyle(PillButtonStyle(isQuiet: true))
                } else {
                    Text("ログインすると、iPhoneとiPadで同じ予定とタイマーを使えます。ログインしなくても、この端末だけで使えます。").font(.body).foregroundStyle(Palette.secondary)
                    SignInButtons { if !$0 { message = "ログインできませんでした。時間をおいてためしてください。" } }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("アカウントとデータの削除").font(.headline)
                    Text("予定、実際の記録、設定、ログイン情報、AIとつなぐURLを、この端末とサーバーからすべて消します。元にはもどせません。ほかの端末に入っている分は、その端末でも消してください。iPhoneのカレンダーの予定は消えません。")
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                    if app.account.isSignedIn, !app.account.isGoogle {
                        Text("Appleとのつながりは、設定アプリの 自分の名前 →「Appleでサインイン」からも解除できます。")
                            .font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    Button("アカウントとデータを削除", role: .destructive) { isConfirming = true }
                        .font(.headline)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .overlay { Capsule().strokeBorder(.red.opacity(0.6)) }
                        .contentShape(.capsule)
                        .disabled(isDeleting)
                        .accessibilityIdentifier("deleteAccount")
                }
                .padding(16)
                .card()
            }
            .padding(16)
        }
        .background(Palette.background)
        .navigationTitle("アカウント")
        .navigationBarTitleDisplayMode(.inline)
        .alert("すべて削除しますか？", isPresented: $isConfirming) {
            Button("削除する", role: .destructive) { delete() }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("元にはもどせません。")
        }
        .alert("サーバーの分は、まだ消せません", isPresented: $isOfferingLocal) {
            Button("この端末の分だけ消す", role: .destructive) { delete(onlyHere: true) }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("サーバーの分も消すには、もう一度ログインしてから削除してください。ほかの端末でアカウントを消したあとなら、この端末の分だけ消せば終わりです。")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("とじる", role: .cancel) {}
        }
    }

    private func delete(onlyHere: Bool = false) {
        isDeleting = true
        Task {
            do {
                try await app.deleteAccount(onlyHere: onlyHere)
            } catch AppModel.DeleteFailure.needsLogin {
                isOfferingLocal = true
            } catch {
                message = "削除できませんでした。通信を確認して、もう一度ためしてください。"
            }
            isDeleting = false
        }
    }
}
