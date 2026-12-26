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
    enum Step: Int, CaseIterable { case goal, calendar, chooseAI, connect, firstWords, switches }

    @Environment(AppModel.self) private var app
    @State private var step: Step = .goal

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if step == .goal {
                    Color.clear.frame(width: 44, height: 44)
                } else {
                    IconButton(symbol: "chevron.left", label: "もどる") { step = previous }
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
                Button("とばす") { app.settings.didSeeGuide = true; finish() }.font(.subheadline).frame(minWidth: 44, minHeight: 44)
            }
            ScrollView {
                page.padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button(step == .switches ? "はじめる" : "つぎへ") {
                if step == .switches { finish() } else { step = next }
            }
            .buttonStyle(PillButtonStyle())
            .disabled(step == .chooseAI && app.settings.aiChoice == nil)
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
            PageLayout(title: "1日を終えたい時刻", text: "この時刻より遅くなりそうな時に、オレンジの文字でお知らせします。") { GoalPicker(minutes: $settings.goalMinutes) }
        case .calendar:
            CalendarChoicePage()
        case .chooseAI:
            PageLayout(title: "ふだん使うAI", text: "なくても使えます。あとから設定でも選べます。") { AIChoiceList(selection: $settings.aiChoice) }
        case .connect:
            PageLayout(title: "AIとつなぐ", text: "あなた専用のURLを作って、\(aiName)に貼ります。あとから設定でもできます。") { ConnectorCard() }
        case .firstWords:
            PageLayout(title: "最初のひとこと", text: "つないだあとは、\(aiName)にこんなふうに頼みます。") { FirstWords() }
        case .switches:
            PageLayout(title: "使うものだけオン", text: "あとからいつでも変えられます。") { FeatureSwitches().card() }
        }
    }

    private var aiName: String {
        switch app.settings.aiChoice {
        case .chatgpt: "ChatGPT"
        case .other: "お使いのAI"
        default: "Claude"
        }
    }

    /// 「あとでつなぐ」を選んだ人は 4〜5 をとばす
    private var skipsConnection: Bool { app.settings.aiChoice == .later }

    private var next: Step {
        if step == .chooseAI, skipsConnection { return .switches }
        return Step(rawValue: step.rawValue + 1) ?? .switches
    }

    private var previous: Step {
        if step == .switches, skipsConnection { return .chooseAI }
        return Step(rawValue: step.rawValue - 1) ?? .goal
    }

    private func finish() {
        // しくみを見たあとの「今日」では、開いた時の動きをもう一度最初から見せる
        app.settings.didOnboard = true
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
                Text(text).font(.body).foregroundStyle(Palette.secondary)
            }
            content
        }
    }
}

struct FirstWords: View {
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

struct FeatureSwitches: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var deniedFeature: String?

    var body: some View {
        VStack(spacing: 0) {
            row("通知", "タイマーが予定の長さになったら知らせる", app.settings.notificationsOn) { on in
                Task { if await !app.setNotifications(on) { deniedFeature = "通知" } }
            }
            if app.settings.notificationsOn {
                row("始まる5分前の通知", "予定が始まる前にも知らせる", app.settings.remindBeforeOn) { app.setReminder(\.remindBeforeOn, $0) }
                row("10分ずれた時の通知", "始めるのがおくれたり、一時停止が続いたりした時に知らせる", app.settings.remindLateOn) { app.setReminder(\.remindLateOn, $0) }
            }
            row("ロック画面のタイマー", "ダイナミックアイランドがある機種では、そこにも出る", app.settings.lockScreenTimerOn) { app.setLockScreenTimer($0) }
            row("集中モードの案内", "タイマー中に、オンにする方法を出す", app.settings.focusHintOn, isLast: true) { app.settings.focusHintOn = $0 }
        }
        .alert("\(deniedFeature ?? "")が許可されていません", isPresented: Binding(get: { deniedFeature != nil }, set: { if !$0 { deniedFeature = nil } })) {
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
