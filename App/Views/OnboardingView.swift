import AuthenticationServices
import SwiftUI

// MARK: - ログイン（名前とアイコンだけの静かな画面）

struct LoginView: View {
    @Environment(AppModel.self) private var app
    @State private var isFailed = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 20) {
                LogoMark().frame(width: 96, height: 96)
                Text("MyStudyApp").font(.largeTitle.bold())
            }
            Spacer()
            VStack(spacing: 8) {
                SignInButtons { succeeded in
                    if succeeded { app.settings.didPassLogin = true } else { isFailed = true }
                }
                HStack(spacing: 0) {
                    quiet("ログインしないで使う") { app.settings.didPassLogin = true }
                    quiet("見本を見てみる") { app.openSample() }.accessibilityIdentifier("openSample")
                }
                Text("ログインすると、iPhoneとiPadで同じ予定とタイマーを使えます。")
                    .font(.footnote).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 420)
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
        .alert("ログインできませんでした", isPresented: $isFailed) {
            Button("とじる", role: .cancel) {}
        } message: {
            Text("時間をおいてもう一度ためすか、ログインしないで使ってください。あとから設定でログインできます。")
        }
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline)
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
    }
}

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
    enum Step: Int, CaseIterable { case how, goal, chooseAI, connect, firstWords, arrived, switches }

    @Environment(AppModel.self) private var app
    @State private var step: Step = .how

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if step == .how {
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
                .accessibilityLabel("7つのうち\(step.rawValue + 1)つめ")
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
        case .how:
            PageLayout(title: "しくみ", text: "予定はふだん使っているAIが立てて、このアプリは実際にかかった時間を残します。") { HowItWorks() }
        case .goal:
            PageLayout(title: "1日を終えたい時刻", text: "この時刻より遅くなりそうな時に、オレンジの文字でお知らせします。") { GoalPicker(minutes: $settings.goalMinutes) }
        case .chooseAI:
            PageLayout(title: "ふだん使うAI", text: "なくても使えます。あとから設定でも選べます。") { AIChoiceList(selection: $settings.aiChoice) }
        case .connect:
            PageLayout(title: "つなぐ", text: "あなた専用のURLを作って、\(aiName)に貼ります。あとから設定でもできます。") { ConnectorCard() }
        case .firstWords:
            PageLayout(title: "最初のひとこと", text: "つないだあとは、\(aiName)にこんなふうに頼みます。") { FirstWords() }
        case .arrived:
            PageLayout(title: "予定が届いた", text: "AIが立てた予定は、こんなふうに並びます。これは見本です。") { SamplePlans() }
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

    /// 「あとでつなぐ」を選んだ人は 4〜6 をとばす
    private var skipsConnection: Bool { app.settings.aiChoice == .later }

    private var next: Step {
        if step == .chooseAI, skipsConnection { return .switches }
        return Step(rawValue: step.rawValue + 1) ?? .switches
    }

    private var previous: Step {
        if step == .switches, skipsConnection { return .chooseAI }
        return Step(rawValue: step.rawValue - 1) ?? .how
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

/// AIの返事から予定が飛んできて並ぶ
private struct HowItWorks: View {
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var hasReplied = false
    @State private var hasLanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("あなたのAI").font(.caption).foregroundStyle(Palette.secondary)
                ZStack(alignment: .leading) {
                    TypingDots().opacity(hasReplied ? 0 : 1)
                    Text("今日の予定を3つ入れました").font(.subheadline).opacity(hasReplied ? 1 : 0)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Palette.fill, in: .rect(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("このアプリ").font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
                ForEach(Array(SamplePlans.plans.enumerated()), id: \.offset) { index, plan in
                    SampleChip(title: plan.title, time: plan.time)
                        .opacity(hasLanded ? 1 : 0)
                        .scaleEffect(hasLanded ? 1 : 0.6)
                        .rotationEffect(.degrees(hasLanded ? 0 : -6))
                        .offset(x: hasLanded ? 0 : -30, y: hasLanded ? 0 : -120)
                        .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.7).delay(Double(index) * 0.12), value: hasLanded)
                }
                Text("17:00 に終わります").font(.footnote.weight(.semibold).monospacedDigit())
                    .scaleEffect(hasLanded ? 1 : 0.6)
                    .opacity(hasLanded ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.5).delay(0.8), value: hasLanded)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.background, in: .rect(cornerRadius: 16))
        }
        .padding(16)
        .card(24)
        .task {
            if reduceMotion {
                hasReplied = true
                hasLanded = true
                return
            }
            // ロゴリビールのすぐ後に始まるので、少し待つ
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.easeOut(duration: 0.3)) { hasReplied = true }
            try? await Task.sleep(for: .seconds(0.5))
            hasLanded = true
        }
    }
}

private struct TypingDots: View {
    @State private var isUp = false
    @Environment(\.reducesMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle().fill(Palette.secondary).frame(width: 8, height: 8)
                    .offset(y: isUp ? -4 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3).repeatCount(5, autoreverses: true).delay(Double(index) * 0.15), value: isUp)
            }
        }
        .onAppear { isUp = true }
        .accessibilityHidden(true)
    }
}

private struct SampleChip: View {
    let title: String
    let time: String

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text(time).font(.footnote.monospacedDigit()).foregroundStyle(Palette.onActual)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Palette.actual, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

private struct SamplePlans: View {
    static let plans = [("企画書", "9:00〜10:00"), ("定例ミーティング", "11:00〜12:00"), ("ジム", "16:00〜17:00")].map { (title: $0.0, time: $0.1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.plans.enumerated()), id: \.offset) { SampleChip(title: $0.element.title, time: $0.element.time) }
            Text("17:00 に終わります").font(.footnote.weight(.semibold).monospacedDigit())
        }
        .padding(16)
        .card(24)
    }
}

private struct FirstWords: View {
    @Environment(AppModel.self) private var app
    @State private var isCopied = false

    private var words: String {
        "今日の予定を立てて、MyStudyAppに入れて。\(Fmt.time(app.settings.goal(on: AppClock.now)))までに終わるようにして。"
    }

    var body: some View {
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
            row("カレンダー", "iPhoneの予定を読みこむ（書きかえません）", app.settings.calendarOn) { on in
                Task { if await !app.setCalendar(on) { deniedFeature = "カレンダー" } }
            }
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
