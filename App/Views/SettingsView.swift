import SwiftUI

/// 設定のタブ。最初の画面は入口だけにして、中身は次の画面でまとめて見せる。絵の色は1色にそろえる。
struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    SettingsGroup {
                        if app.mode != .sample {
                            SettingsLink("person.crop.circle", "アカウント", accountDetail) { AccountView() }
                                .accessibilityIdentifier("accountLink")
                        }
                        SettingsLink("checklist", "予定", app.mode == .sample ? "目標、色とラベル" : "目標、カレンダー、色とラベル") { PlanSettings() }
                            .accessibilityIdentifier("planLink")
                        if app.mode != .sample {
                            SettingsLink("bell", "AIと通知", "AIとつなぐ、通知とロック画面") { AINoticeSettings() }
                                .accessibilityIdentifier("aiNoticeLink")
                        }
                        SettingsLink("iphone", "画面", "明るさ、動きの量") { ScreenSettings() }
                            .accessibilityIdentifier("screenLink")
                        SettingsLink("questionmark.circle", "困った時は", "使い方、見本、プライバシー") { HelpSettings() }
                            .accessibilityIdentifier("helpLink")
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

    /// ふだんは名前だけ。同期に困っている時は、ここで気づけるようにする。
    private var accountDetail: String {
        guard app.account.isSignedIn else { return "ログインしていません" }
        if app.account.needsLoginAgain || app.sync.status == .failed { return SyncStatus.text(app) }
        return app.account.name ?? "\(app.account.methodLabel)でログイン中"
    }
}

// MARK: - 入口をひらいた先

private struct PlanSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsPage("予定") {
            SettingsGroup {
                SettingsLink("moon", "目標", "1日を終えたい時刻と、集中したい時間", value: Fmt.time(app.settings.goal(on: AppClock.now))) {
                    SettingsPage("目標", "まわしてえらびます。") {
                        GoalFields()
                        Text("「集中した時間」には、食事・移動・休み・生活・睡眠は入りません。").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                }
                .accessibilityIdentifier("goalLink")
                if app.mode != .sample {
                    SettingsLink("calendar", "カレンダー", "iPhoneの予定を、このアプリにも入れる", value: app.settings.calendarSummary) {
                        SettingsPage("カレンダーの予定", "iPhoneのカレンダーの予定を、このアプリにも入れますか？") { CalendarChoiceList() }
                    }
                    .accessibilityIdentifier("calendarLink")
                }
                SettingsLink("tag", "色とラベル", "予定の名前から、自動で付きます") { LabelListView() }
                    .accessibilityIdentifier("labelLink")
            }
        }
    }
}

private struct AINoticeSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        SettingsPage("AIと通知") {
            SettingsGroup {
                SettingsLink("sparkles", "AIとつなぐ", "予定を立ててもらい、実績を読んでもらう", value: app.aiSummary) {
                    SettingsPage("AIとつなぐ", "ふだん使っているAIが立てた予定を、このアプリで受け取れます。") {
                        AIPictures()
                        AIChoiceList(selection: $settings.aiChoice)
                        if app.connector.account != nil || (settings.aiChoice ?? .later) != .later { ConnectorCard() }
                        if app.connector.account != nil {
                            Text("AIにたのむ時の文").font(.headline)
                            FirstWords()
                        }
                    }
                }
                .accessibilityIdentifier("aiLink")
                SettingsLink("bell", "通知とロック画面", "予定が始まる時や、のびた時に知らせる", value: settings.notificationsOn ? "オン" : "オフ") {
                    SettingsPage("通知とロック画面", "1つずつオン・オフできます。両方オンにもできます。") { FeatureSwitches() }
                }
                .accessibilityIdentifier("noticeLink")
            }
        }
    }
}

private struct ScreenSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        @Bindable var settings = app.settings
        SettingsPage("画面", "明るさをえらびます。") {
            PicturePair {
                option(.light, .light)
                option(.dark, .dark)
            }
            SettingsGroup(footer: "iPhoneの設定で「視差効果を減らす」をオンにしている時は、ここがオフでも動きが少なくなります。") {
                // 自動をやめた時は、いま見えている明るさのままにする
                toggle("自動", "iPhoneの明るさに合わせて変わります", Binding(
                    get: { settings.appearance == .system },
                    set: { settings.appearance = $0 ? .system : colorScheme == .dark ? .dark : .light }
                ))
                .accessibilityIdentifier("appearanceAuto")
                toggle("視差効果を減らす", "画面の動きを少なくします", $settings.reducesMotion)
                    .accessibilityIdentifier("reducesMotion")
            }
        }
    }

    private func option(_ appearance: Appearance, _ scheme: ColorScheme) -> some View {
        PictureCard(title: appearance.label, isChosen: colorScheme == scheme) { app.settings.appearance = appearance } picture: {
            TodayPicture().environment(\.colorScheme, scheme)
        }
        .accessibilityIdentifier("appearance-\(appearance.rawValue)")
    }

    private func toggle(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(Palette.secondary)
            }
        }
        .tint(Palette.actual)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct HelpSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsPage("困った時は") {
            SettingsGroup {
                Button { app.isShowingGuide = true } label: {
                    SettingsRow(symbol: "hand.tap", title: "使い方", detail: "動かしながら、もう一度見る")
                }
                .buttonStyle(.plain)
                if app.mode != .sample {
                    Button { app.openSample() } label: {
                        SettingsRow(symbol: "eye", title: "見本でためす", detail: "見本の予定を出します。自分の予定は変わりません")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("openSample")
                }
                SettingsLink("lock", "プライバシーポリシー", "何を、どこに保存するか") { PrivacyView() }
                    .accessibilityIdentifier("privacyLink")
            }
        }
    }
}

// MARK: - 部品

/// 押すと次の画面をひらく行
private struct SettingsLink<Destination: View>: View {
    let row: SettingsRow
    let destination: Destination

    init(_ symbol: String, _ title: String, _ detail: String, value: String? = nil, @ViewBuilder to destination: () -> Destination) {
        row = SettingsRow(symbol: symbol, title: title, detail: detail, value: value)
        self.destination = destination()
    }

    var body: some View {
        NavigationLink { destination } label: { row }.buttonStyle(.plain)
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

/// 設定の1行。左に1色の絵、まん中に名前と説明、右にいまの値。
struct SettingsRow: View {
    let symbol: String
    let title: String
    var detail: String?
    var value: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 21))
                .frame(width: 32, height: 32)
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
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// 設定から開く画面のわく。大きな見出しと、短い説明が上に付く。
private struct SettingsPage<Content: View>: View {
    let title: String
    let text: String
    @ViewBuilder var content: Content

    init(_ title: String, _ text: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.text = text
        self.content = content()
    }

    var body: some View {
        ScrollView {
            PageLayout(title: title, text: text) {
                VStack(alignment: .leading, spacing: 16) { content }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        // 見出しは下に大きく出すので、上の細い見出しは見せない
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
    }
}

extension AppSettings {
    var calendarSummary: String { calendarOn ? "入れる" : "入れない" }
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
        SettingsPage("アカウント") {
            VStack(alignment: .leading, spacing: 24) {
                if app.account.isSignedIn {
                    // 同じアカウントの端末どうしで、同じ中身になる
                    HStack(spacing: 16) {
                        Image(systemName: "iphone")
                        Image(systemName: "arrow.left.arrow.right").font(.title2).foregroundStyle(Palette.secondary)
                        Image(systemName: "ipad.landscape")
                    }
                    .font(.system(size: 44, weight: .light))
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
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
        }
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
