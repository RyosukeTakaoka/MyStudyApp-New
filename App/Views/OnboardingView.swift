import AuthenticationServices
import SwiftUI

// MARK: - ログインのボタン

struct AppleSignInButton: View {
    let onFinish: (Bool) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    /// 1回のログインだけに使う文字
    @State private var nonce = ""

    var body: some View {
        SignInWithAppleButton(.signIn) { request in
            nonce = AccountAPI.makeVerifier()
            request.requestedScopes = [.fullName]
            request.nonce = AccountAPI.hashed(nonce)
        } onCompletion: { result in
            switch result {
            case .success(let authorization):
                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return onFinish(false) }
                Task {
                    await app.account.signIn(credential, nonce: nonce)
                    onFinish(true)
                }
            case .failure(let error):
                // 自分でやめた時は何も出さない
                if (error as? ASAuthorizationError)?.code != .canceled { onFinish(false) }
            }
        }
        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
        .id(colorScheme)
        .frame(height: 50)
        .clipShape(.capsule)
    }
}

// MARK: - 9 チュートリアル（7画面）

struct OnboardingView: View {
    enum Step: Int, CaseIterable { case goal, calendar, chooseAI, connect, firstWords, switches, done }

    @Environment(AppModel.self) private var app
    @State private var step: Step = .goal
    /// 通ったページ。とばした時も、もどるで元のページへ帰れるようにする
    @State private var path: [Step] = []
    /// 「設定が終わりました」から直しに来た時は、つぎへで終わりのページに帰る
    @State private var isFixing = false
    @State private var didCopyWords = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if path.isEmpty {
                    Color.clear.frame(width: 44, height: 44)
                } else {
                    IconButton(symbol: "chevron.left", label: "もどる") { goBack() }
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(Step.allCases, id: \.self) {
                        Circle().fill($0 == step ? Palette.actual : Palette.line).frame(width: 8, height: 8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Step.allCases.count)つのうち\(step.rawValue + 1)つめ")
                Spacer()
                Button("スキップ", action: skip).font(.subheadline).frame(minWidth: 44, minHeight: 44)
                    .opacity(step == .done ? 0 : 1).disabled(step == .done).accessibilityHidden(step == .done)
            }
            ScrollView {
                page.padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(step)
            Button(step == .done ? "使い方をためす" : isFixing ? "きめる" : "つぎへ") {
                if step == .done { finish() } else { go(next) }
            }
            .buttonStyle(PillButtonStyle())
            .disabled(isWaiting)
            .accessibilityIdentifier("onboardingNext")
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
    }

    @ViewBuilder
    private var page: some View {
        @Bindable var settings = app.settings
        switch step {
        case .goal:
            PageLayout(title: "1日を終えたい時刻", text: "この時刻より遅くなりそうな時に、オレンジの文字でお知らせします。") {
                VStack(spacing: 16) {
                    GoalPicker(minutes: $settings.goalMinutes)
                    GoalPictures(minutes: settings.goalMinutes)
                }
            }
        case .calendar:
            CalendarChoicePage()
        case .chooseAI:
            PageLayout(title: "ふだん使うAI", text: "なくても使えます。あとから設定でも選べます。") {
                VStack(spacing: 16) {
                    AIPictures()
                    AIChoiceList(selection: $settings.aiChoice)
                }
            }
        case .connect:
            PageLayout(title: "AIとつなぐ", text: "あなた専用のURLを作って、\(aiName)に貼ります。あとから設定でもできます。") { ConnectorCard() }
        case .firstWords:
            PageLayout(title: "最初のひとこと", text: "つないだあとは、\(aiName)にこんなふうに頼みます。") { FirstWords { didCopyWords = true } }
        case .switches:
            PageLayout(title: "使うものだけオン", text: "両方オンにもできます。あとからいつでも変えられます。") { FeatureSwitches() }
        case .done:
            PageLayout(title: "設定が終わりました", text: "直したい所は、押すともどれます。あとから「設定」でも変えられます。") { SetupSummary { fix($0) } }
        }
    }

    private var aiName: String {
        switch app.settings.aiChoice {
        case .chatgpt: "ChatGPT"
        case .other: "お使いのAI"
        default: "Claude"
        }
    }

    /// することがあるページは、終わるまで「つぎへ」を押せない。先に進みたい人には「スキップ」がある。
    private var isWaiting: Bool {
        switch step {
        case .chooseAI: app.settings.aiChoice == nil
        case .connect: app.connector.account == nil
        case .firstWords: !didCopyWords
        default: false
        }
    }

    private var next: Step {
        // AIを使わない人には、その先のAIのページはいらない
        switch step {
        case .chooseAI where app.settings.aiChoice == .later: isFixing ? .done : .switches
        case .chooseAI: .connect
        case .connect: .firstWords
        case .goal where !isFixing: .calendar
        case .calendar where !isFixing: .chooseAI
        case .firstWords where !isFixing: .switches
        default: .done
        }
    }

    /// このページだけをとばす
    private func skip() {
        switch step {
        case .chooseAI:
            app.settings.aiChoice = .later
            go(next)
        case .connect:
            go(isFixing ? .done : .switches)
        default:
            go(next)
        }
    }

    private func go(_ new: Step) {
        path.append(step)
        step = new
        if new == .done { isFixing = false }
    }

    private func goBack() {
        guard let last = path.popLast() else { return }
        step = last
        if last == .done { isFixing = false }
    }

    private func fix(_ target: Step) {
        go(target)
        isFixing = true
    }

    private func finish() {
        // しくみを見たあとの「今日」では、開いた時の動きをもう一度最初から見せる
        app.settings.didOnboard = true
    }
}

/// えらんだことのまとめ。押すと、そのページにもどって直せる。
private struct SetupSummary: View {
    let onFix: (OnboardingView.Step) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let settings = app.settings
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup {
                row("moon", "1日を終えたい時刻", Fmt.time(settings.goal(on: AppClock.now)), .goal)
                row("calendar", "カレンダー", settings.calendarSummary, .calendar)
                row("sparkles", "AI", app.aiSummary, .chooseAI)
                row("bell", "通知", settings.notificationsOn ? "オン" : "オフ", .switches)
            }
            Label("つぎは、長押しでタイマーを動かす練習です。1分ほどで終わります。", systemImage: "hand.tap")
                .font(.subheadline).foregroundStyle(Palette.secondary)
        }
    }

    private func row(_ symbol: String, _ title: String, _ value: String, _ step: OnboardingView.Step) -> some View {
        Button { onFix(step) } label: { SettingsRow(symbol: symbol, title: title, value: value) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("summary-\(title)")
    }
}

struct PageLayout<Content: View>: View {
    let title: String
    let text: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                if !text.isEmpty { Text(text).font(.body).foregroundStyle(Palette.secondary) }
            }
            content
        }
    }
}

struct FirstWords: View {
    var onCopy: () -> Void = {}
    @Environment(AppModel.self) private var app
    @State private var isCopied = false

    static func text(_ app: AppModel) -> String {
        "今日の予定を立てて、MyStudyAppに入れて。\(Fmt.time(app.settings.goal(on: AppClock.now)))までに終わるようにして。"
    }

    var body: some View {
        let words = Self.text(app)
        VStack(alignment: .leading, spacing: 16) {
            Text(words)
                .font(.body)
                .foregroundStyle(.white)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.actual, in: .rect(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 4, topTrailingRadius: 16))
            Button(isCopied ? "コピーしました" : "この文をコピー", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = words
                isCopied = true
                onCopy()
            }
            .buttonStyle(PillButtonStyle(isQuiet: true))
        }
    }
}

// MARK: - 設定とも共通で使う部品

struct GoalPicker: View {
    @Binding var minutes: Int

    var body: some View {
        DatePicker("1日を終えたい時刻", selection: Binding(
            get: { Cal.time(minutes, on: AppClock.now) },
            set: { minutes = Cal.minutes(of: $0) }
        ), displayedComponents: .hourAndMinute)
        .datePickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .card(24)
    }
}

struct AIChoiceList: View {
    @Binding var selection: AIChoice?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(AIChoice.allCases) { choice in
                Button { selection = choice } label: {
                    HStack {
                        Text(choice.label).font(.body)
                        Spacer()
                        Image(systemName: selection == choice ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selection == choice ? Palette.actual : Palette.planDash)
                            .font(.title3)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == choice ? .isSelected : [])
                .overlay(alignment: .bottom) { if choice != .later { Palette.line.frame(height: 1) } }
            }
        }
        .card()
    }
}

/// アプリからのひとこと。1つずつオン・オフと、時刻をえらべる。
private struct VoiceSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("アプリからのひとこと").font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(VoiceKind.allCases) { kind in
                    row(kind)
                    if kind != VoiceKind.allCases.last { Palette.line.frame(height: 1) }
                }
            }
            .card()
            Text("ひとことは、1日に2回までです。3つ重なる日は、夜をお休みします。").font(.footnote).foregroundStyle(Palette.secondary)
        }
    }

    private func row(_ kind: VoiceKind) -> some View {
        let isOn = app.settings.voiceOn.contains(kind)
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(kind.title, isOn: Binding(get: { isOn }, set: { app.setVoice(kind, $0) }))
                .tint(Palette.actual)
                .accessibilityIdentifier("voice-\(kind.rawValue)")
            HStack(alignment: .center, spacing: 8) {
                Text(kind.example).font(.footnote).foregroundStyle(Palette.secondary)
                Spacer(minLength: 0)
                if isOn {
                    DatePicker("\(kind.title)の時刻", selection: Binding(
                        get: { Cal.time(app.settings[kind], on: AppClock.now) },
                        set: { app.setVoice(kind, minutes: Cal.minutes(of: $0)) }
                    ), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityIdentifier("voiceTime-\(kind.rawValue)")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// 通知とロック画面のタイマーは絵からえらび、細かいことは下のスイッチで決める。
struct FeatureSwitches: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var isDenied = false

    var body: some View {
        let settings = app.settings
        VStack(alignment: .leading, spacing: 12) {
            PicturePair {
                SwitchCard(title: "通知", detail: "朝と夜のひとことや、予定の時間を知らせる", isOn: settings.notificationsOn) {
                    Task { isDenied = await !app.setNotifications(!settings.notificationsOn) }
                } picture: {
                    NoticePicture()
                }
                .accessibilityIdentifier("feature-notifications")
                SwitchCard(title: "ロック画面のタイマー", detail: "アプリをとじても見える", isOn: settings.lockScreenTimerOn) {
                    app.setLockScreenTimer(!settings.lockScreenTimerOn)
                } picture: {
                    LockTimerPicture()
                }
                .accessibilityIdentifier("feature-lockScreen")
            }
            if settings.notificationsOn { VoiceSettings() }
            VStack(spacing: 0) {
                if settings.notificationsOn {
                    row("始まる5分前の通知", "予定が始まる前にも知らせる", settings.remindBeforeOn) { app.setReminder(\.remindBeforeOn, $0) }
                    row("10分ずれた時の通知", "始めるのがおくれたり、一時停止が続いたりした時に知らせる", settings.remindLateOn) { app.setReminder(\.remindLateOn, $0) }
                }
                row("集中モードの案内", "タイマー中に、オンにする方法を出す", settings.focusHintOn, isLast: true) { settings.focusHintOn = $0 }
            }
            .card()
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: [settings.notificationsOn, settings.lockScreenTimerOn])
        .alert("通知が許可されていません", isPresented: $isDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリで許可すると使えます。")
        }
    }

    private func row(_ title: String, _ detail: String, _ isOn: Bool, isLast: Bool = false, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: set)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                Text(detail).font(.footnote).foregroundStyle(Palette.secondary)
            }
        }
        .tint(Palette.actual)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { if !isLast { Palette.line.frame(height: 1) } }
    }
}
