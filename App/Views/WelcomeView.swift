import SwiftUI

/// はじめて開いた人の2画面。何のアプリかを見せてから、ログインへ進む。
struct WelcomeView: View {
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var isLoggingIn = false

    var body: some View {
        Group {
            if isLoggingIn {
                LoginPage { go(false) }.transition(.opacity)
            } else {
                AboutPage { go(true) }.transition(.opacity)
            }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
    }

    private func go(_ toLogin: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isLoggingIn = toLogin }
    }
}

/// 1画面め：何ができるアプリかを、3つの場面で見せる
private struct AboutPage: View {
    let onNext: () -> Void
    @State private var scene: WelcomeStory.Scene = .plan

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 10) {
                        LogoMark(isSmall: true).frame(width: 32, height: 32)
                        Text("MyStudyApp").font(.headline)
                    }
                    .accessibilityElement(children: .combine)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("今日、何時に終わるかが\nいつもわかる")
                            .font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text("予定はふだん使っているAIが立てて、このアプリが時間を計ります。ずれたら、終わる時刻をすぐに計算しなおします。")
                            .font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    WelcomeStory(scene: $scene)
                }
                .padding(.top, 24)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            // 3つの場面を見おわるまでは、つぎの場面へ
            Button("つぎへ") {
                if let next = WelcomeStory.Scene(rawValue: scene.rawValue + 1) { scene = next } else { onNext() }
            }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("welcomeNext")
        }
    }
}

/// 2画面め：名前とアイコンだけの静かなログイン
private struct LoginPage: View {
    let onBack: () -> Void
    @Environment(AppModel.self) private var app
    @State private var isFailed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                IconButton(symbol: "chevron.left", label: "もどる", action: onBack)
                Spacer()
            }
            .padding(.top, 8)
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
                if app.account.canSignIn {
                    Button("ログインしないで使う") { app.settings.didPassLogin = true }
                        .font(.subheadline)
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                } else {
                    Button("ログインしないで使う") { app.settings.didPassLogin = true }.buttonStyle(PillButtonStyle())
                }
                Text(app.account.canSignIn ? "ログインすると、iPhoneとiPadで同じ予定とタイマーを使えます。あとからでもできます。" : "ログインは準備中です。今は、この端末だけで使えます。")
                    .font(.footnote).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            }
        }
        .alert("ログインできませんでした", isPresented: $isFailed) {
            Button("とじる", role: .cancel) {}
        } message: {
            Text("時間をおいてもう一度ためすか、ログインしないで使ってください。あとから設定でログインできます。")
        }
    }
}

/// 予定が届く → 30分のびて終わる時刻が変わる → あしたの予定が直る。
struct WelcomeStory: View {
    enum Scene: Int, CaseIterable {
        case plan, measure, learn

        var caption: String {
            switch self {
            case .plan: "AIが、1日の予定を立てる"
            case .measure: "のびたら、終わる時刻が変わる"
            case .learn: "AIが実績を読んで、あしたに生かす"
            }
        }

        var spoken: String {
            switch self {
            case .plan: "見本。14時から資料づくり、会議、英語の勉強。17時に終わります。"
            case .measure: "見本。資料づくりが30分のびて、17時30分に終わります。"
            case .learn: "見本。あしたの資料づくりは1時間30分。13時30分に始めて、17時に終わります。"
            }
        }
    }

    private struct Row { let title: String; let tint: Color; let start: String; let planned: CGFloat; let over: CGFloat }

    @Environment(AppModel.self) private var app
    @Environment(\.reducesMotion) private var reduceMotion
    @Binding var scene: Scene
    @State private var hasArrived = false

    private var rows: [Row] {
        let (work, meeting, study) = (LabelTint.purple.color, LabelTint.teal.color, LabelTint.blue.color)
        switch scene {
        case .plan:
            return [Row(title: "資料づくり", tint: work, start: "14:00", planned: 60, over: 0),
                    Row(title: "会議", tint: meeting, start: "15:00", planned: 60, over: 0),
                    Row(title: "英語の勉強", tint: study, start: "16:00", planned: 60, over: 0)]
        case .measure:
            return [Row(title: "資料づくり", tint: work, start: "14:00", planned: 60, over: 30),
                    Row(title: "会議", tint: meeting, start: "15:30", planned: 60, over: 0),
                    Row(title: "英語の勉強", tint: study, start: "16:30", planned: 60, over: 0)]
        case .learn:
            return [Row(title: "資料づくり", tint: work, start: "13:30", planned: 90, over: 0),
                    Row(title: "会議", tint: meeting, start: "15:00", planned: 60, over: 0),
                    Row(title: "英語の勉強", tint: study, start: "16:00", planned: 60, over: 0)]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            card
            VStack(spacing: 0) {
                ForEach(Scene.allCases, id: \.self) { item in
                    Button { scene = item } label: {
                        HStack(spacing: 12) {
                            Text("\(item.rawValue + 1)")
                                .font(.footnote.bold().monospacedDigit())
                                .foregroundStyle(item == scene ? .white : Palette.secondary)
                                .frame(width: 24, height: 24)
                                .background(item == scene ? Palette.actual : Palette.fill, in: .circle)
                            Text(item.caption)
                                .font(.subheadline.weight(item == scene ? .semibold : .regular))
                                .foregroundStyle(item == scene ? Color.primary : Palette.secondary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == scene ? .isSelected : [])
                    .accessibilityIdentifier("welcome-\(item.rawValue + 1)")
                }
            }
        }
        .task(id: app.isRevealFinished) {
            guard app.isRevealFinished else { return }
            guard !reduceMotion else {
                hasArrived = true
                return
            }
            guard (try? await Task.sleep(for: .seconds(0.4))) != nil else { return }
            hasArrived = true
        }
        .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8), value: scene)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(scene == .learn ? "あした" : "今日").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                    .contentTransition(.opacity)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(scene == .measure ? "17:30" : "17:00")
                        .font(.system(size: 40, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("に終わります").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(scene == .measure ? Palette.over : Color.primary)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            VStack(spacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    line(row, isFirst: index == 0)
                        .opacity(hasArrived ? 1 : 0)
                        .offset(y: hasArrived ? 0 : -24)
                        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.75).delay(Double(index) * 0.15), value: hasArrived)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scene.spoken)
        .accessibilityIdentifier("welcomeCard")
    }

    private func line(_ row: Row, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(row.start).font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                    .contentTransition(.numericText())
                Text(row.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if isFirst, scene != .plan {
                    Text(scene == .measure ? "+30分" : "1時間30分に変更")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(scene == .measure ? Palette.over : Palette.actualText)
                        .transition(.opacity)
                }
            }
            // 90分で、カードの横幅いっぱい
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Capsule().fill(row.tint).frame(width: geo.size.width * row.planned / 92)
                    if row.over > 0 { Capsule().fill(Palette.over).frame(width: geo.size.width * row.over / 92).transition(.scale(scale: 0, anchor: .leading)) }
                }
            }
            .frame(height: 8)
        }
    }
}
