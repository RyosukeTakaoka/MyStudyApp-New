import SwiftUI

/// 設定のタブ。1行に1つのことだけを書いて、いまの値を右に出し、くわしいことは次の画面で決める。
struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if app.mode != .sample {
                        SettingsGroup(footer: app.account.isSignedIn ? nil : "ログインすると、iPhoneとiPadで同じ予定を使えます。しなくても使えます。") {
                            link("person.fill", .blue, app.account.isSignedIn ? (app.account.name ?? "\(app.account.methodLabel)でログイン中") : "ログインしていません",
                                 app.account.isSignedIn ? SyncStatus.text(app) : "この端末だけに保存しています") { AccountView() }
                                .accessibilityIdentifier("accountLink")
                        }
                    }
                    SettingsGroup("予定") {
                        link("moon.fill", .navy, "目標", "1日を終えたい時刻と、集中したい時間", value: Fmt.time(settings.goal(on: AppClock.now))) {
                            SettingsPage("目標") {
                                GoalFields()
                                Text("終えたい時刻より遅くなりそうな時は、「今日」の終わる時刻がオレンジになります。「集中した時間」には、食事・移動・休み・生活・睡眠は入りません。")
                                    .font(.footnote).foregroundStyle(Palette.secondary)
                            }
                        }
                        .accessibilityIdentifier("goalLink")
                        if app.mode != .sample {
                            link("calendar", .red, "カレンダー", "iPhoneの予定を、どこに出すか", value: settings.calendarSummary) {
                                SettingsPage("") { CalendarChoicePage() }
                            }
                            .accessibilityIdentifier("calendarLink")
                        }
                        link("tag.fill", .green, "色とラベル", "予定の名前から、自動で付きます") { LabelListView() }
                            .accessibilityIdentifier("labelLink")
                    }
                    if app.mode != .sample {
                        SettingsGroup("AIと通知") {
                            link("sparkles", .purple, "AIとつなぐ", "予定を立ててもらい、実績を読んでもらう", value: app.aiSummary) {
                                SettingsPage("AIとつなぐ") {
                                    Text("ふだん使っているAIをえらぶと、つなぎ方が下に出ます。つなぐと、AIが立てた予定がこのアプリに届きます。")
                                        .font(.subheadline).foregroundStyle(Palette.secondary)
                                    AIChoiceList(selection: $settings.aiChoice)
                                    if app.connector.account != nil || (settings.aiChoice ?? .later) != .later { ConnectorCard() }
                                    if app.connector.account != nil {
                                        Text("AIにたのむ時の文").font(.headline)
                                        FirstWords()
                                    }
                                }
                            }
                            .accessibilityIdentifier("aiLink")
                            link("bell.fill", .brown, "通知とロック画面", "予定が始まる時や、のびた時に知らせる", value: settings.notificationsOn ? "オン" : "オフ") {
                                SettingsPage("通知とロック画面") { FeatureSwitches().card() }
                            }
                            .accessibilityIdentifier("noticeLink")
                        }
                    }
                    SettingsGroup("画面", footer: "iPhoneの設定で「視差効果を減らす」をオンにしている時は、ここがオフでも動きが少なくなります。") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("明るさ")
                            Picker("明るさ", selection: $settings.appearance) {
                                ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        Toggle(isOn: $settings.reducesMotion) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("視差効果を減らす")
                                Text("画面の動きを少なくします").font(.footnote).foregroundStyle(Palette.secondary)
                            }
                        }
                        .tint(Palette.actual)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("reducesMotion")
                    }
                    SettingsGroup("困った時は") {
                        Button { app.isShowingGuide = true } label: {
                            SettingsRow(symbol: "questionmark", tint: .teal, title: "使い方", detail: "動かしながら、もう一度見る")
                        }
                        .buttonStyle(.plain)
                        if app.mode != .sample {
                            Button { app.openSample() } label: {
                                SettingsRow(symbol: "eye.fill", tint: .olive, title: "見本でためす", detail: "見本の予定を出します。自分の予定は変わりません")
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("openSample")
                        }
                        link("hand.raised.fill", .gray, "プライバシーポリシー", "何を、どこに保存するか") { PrivacyView() }
                            .accessibilityIdentifier("privacyLink")
                    }
                    Text("バージョン \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")（\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")）")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: 640)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.background)
            .navigationTitle("設定")
        }
    }

    private func link(_ symbol: String, _ tint: LabelTint, _ title: String, _ detail: String, value: String? = nil, @ViewBuilder to destination: () -> some View) -> some View {
        NavigationLink(destination: destination) { SettingsRow(symbol: symbol, tint: tint, title: title, detail: detail, value: value) }
            .buttonStyle(.plain)
    }
}

/// 見出し・中身・補足をひとまとめにした箱。行と行の間に線を引く。
struct SettingsGroup<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            Group(subviews: content) { rows in
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id { Palette.line.frame(height: 1).padding(.leading, 16) }
                    }
                }
            }
            .card()
            if let footer { Text(footer).font(.footnote).foregroundStyle(Palette.secondary).padding(.horizontal, 16) }
        }
    }
}

/// 設定の1行。左に絵、まん中に名前と説明、右にいまの値。
struct SettingsRow: View {
    let symbol: String
    let tint: LabelTint
    let title: String
    var detail: String?
    var value: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint.solid, in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)
            // 文字を大きくしている人には、値を下に出す
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading) }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let value { Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1).fixedSize() }
            }
            if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.planDash).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// 設定から開く画面のわく
private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(16)
                .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension AppSettings {
    /// カレンダーの出し方を、設定の行の右に出す短いことば
    var calendarSummary: String { !calendarOn ? "オフ" : calendarPlace == .plans ? "今日に入れる" : "ふりかえり" }
}

extension AppModel {
    var aiSummary: String {
        if connector.account != nil { return "接続中" }
        return (settings.aiChoice ?? .later) == .later ? "使わない" : "まだ"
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
