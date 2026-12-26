import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = app.settings
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section("1日を終えたい時刻") {
                        DatePicker("時刻", selection: Binding(
                            get: { Cal.time(settings.goalMinutes, on: AppClock.now) },
                            set: { settings.goalMinutes = Cal.minutes(of: $0) }
                        ), displayedComponents: .hourAndMinute)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 56)
                        .card()
                    }
                    section("明るさ") {
                        Picker("明るさ", selection: $settings.appearance) {
                            ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    section("使うもの") { FeatureSwitches().card() }
                    section("AI") {
                        AIChoiceList(selection: $settings.aiChoice)
                        if let choice = settings.aiChoice, choice != .later { ConnectorCard() }
                    }
                    section("アカウント") {
                        NavigationLink { AccountView() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.account.isSignedIn ? (app.account.name ?? "\(app.account.methodLabel)でログイン中") : "ログインしていません")
                                    Text("ログイン・データの削除").font(.footnote).foregroundStyle(Palette.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Palette.secondary)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            .contentShape(.rect)
                            .card()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("accountLink")
                    }
                    Text("予定と記録は、このiPhoneの中に保存されます。AIから届く予定だけは、アプリが受け取るまでサーバーに置かれます。\nバージョン \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                }
                .padding(16)
            }
            .background(Palette.background)
            .navigationTitle("設定")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("とじる") { dismiss() } } }
        }
        .countsAsOpenSheet()
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
            content()
        }
    }
}

/// App Store で必要な、アプリの中からのアカウント削除
struct AccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false
    @State private var isDeleting = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if app.account.isSignedIn {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.account.name ?? "名前なし").font(.title2.bold())
                        Text("\(app.account.methodLabel)でログイン中").font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    Button("ログアウト") { app.account.signOut() }.buttonStyle(PillButtonStyle(isQuiet: true))
                } else {
                    Text("ログインしなくても、すべての機能を使えます。").font(.body).foregroundStyle(Palette.secondary)
                    SignInButtons { if !$0 { message = "ログインできませんでした。時間をおいてためしてください。" } }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("アカウントとデータの削除").font(.headline)
                    Text("予定、実際の記録、設定、ログイン情報、AIとつなぐURLをすべて消します。元にはもどせません。iPhoneのカレンダーの予定は消えません。")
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
            Button("削除する", role: .destructive, action: delete)
            Button("やめる", role: .cancel) {}
        } message: {
            Text("元にはもどせません。")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("とじる", role: .cancel) {}
        }
    }

    private func delete() {
        isDeleting = true
        Task {
            do {
                try await app.deleteAccount()
            } catch {
                message = "削除できませんでした。通信を確認して、もう一度ためしてください。"
            }
            isDeleting = false
        }
    }
}
