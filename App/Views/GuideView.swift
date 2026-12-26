import SwiftUI

/// 使い方。はじめの設定が終わったあとに1回だけ自動で出し、設定からいつでも見られる。
struct GuideView: View {
    enum Page: Int, CaseIterable { case about, hold, check, move, learn, connect }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var page: Page
    @State private var pages: [Page]
    @State private var aboutScene: WelcomeStory.Scene = .plan
    private var isFirstTime: Bool { pages.first != .about }

    /// はじめての人は、説明と「つなぐ」を見たばかりなので、さわってためすページだけにする
    init(isFirstTime: Bool = false) {
        let pages: [Page] = isFirstTime ? [.hold, .check, .move, .learn] : Page.allCases
        _pages = State(initialValue: pages)
        _page = State(initialValue: pages[0])
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Color.clear.frame(width: 44, height: 44)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(pages, id: \.self) {
                        Circle().fill($0 == page ? Palette.actual : Palette.line).frame(width: 8, height: 8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(pages.count)つのうち\((pages.firstIndex(of: page) ?? 0) + 1)つめ")
                Spacer()
                Button(isFirstTime ? "とばす" : "とじる") { if isFirstTime { goNext() } else { dismiss() } }.font(.subheadline).frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 16)
            TabView(selection: $page) {
                if !isFirstTime { guidePage(.about, "何ができるアプリ？", "AIが立てた予定を受け取って、実際にかかった時間を計ります。ずれたら、今日が何時に終わるかをすぐに計算しなおします。") { WelcomeStory(scene: $aboutScene) } }
                guidePage(.hold, "長押しでタイマー", "「今日」の予定を長押しすると、その予定のタイマーがすぐに始まります。いくつでも同時に動かせます。") { HoldDemo() }
                guidePage(.check, "終わったら丸をタップ", "右の丸を押すと、予定が終わりになります。") { CheckDemo() }
                guidePage(.move, "おくれたら、ずらす", "「カレンダー」の日の画面で、予定を少し押さえたまま上下に動かします。うしろの予定と、終わる時刻もいっしょに動きます。") { MoveDemo() }
                guidePage(.learn, "AIが実績を読んで、つぎに生かす", "予定だけでなく、実際にかかった時間もAIが読めます。のびやすい予定を見つけて、つぎの計画を直してもらえます。") { LearnDemo() }
                if !isFirstTime { guidePage(.connect, "予定をつなぐ", "ほかのアプリの予定を、ここに読みこめます。") { ConnectGuide() } }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            Button(page == pages.last ? (isFirstTime ? "今日をひらく" : "とじる") : "つぎへ", action: goNext)
            .buttonStyle(PillButtonStyle())
            .padding(.horizontal, 16)
            .accessibilityIdentifier("guideNext")
        }
        .frame(maxWidth: 520)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
        .onAppear { app.settings.didSeeGuide = true }
    }

    private func goNext() {
        if page == .about, let scene = WelcomeStory.Scene(rawValue: aboutScene.rawValue + 1) {
            aboutScene = scene
        } else if let index = pages.firstIndex(of: page), index + 1 < pages.count {
            withAnimation(reduceMotion ? nil : .default) { page = pages[index + 1] }
        } else {
            dismiss()
        }
    }

    private func guidePage(_ page: Page, _ title: String, _ text: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            PageLayout(title: title, text: text, content: content)
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .tag(page)
    }
}

// MARK: - さわってためせる見本

/// 見本の中で画面を押している指
private struct Finger: View {
    let isDown: Bool

    var body: some View {
        Circle()
            .fill(Palette.secondary.opacity(isDown ? 0.45 : 0.2))
            .frame(width: 44, height: 44)
            .scaleEffect(isDown ? 0.85 : 1.15)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// さわるまで、指の動きをくり返して見せる。
private struct FingerHint: View {
    let isShown: Bool
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var isDown = false

    var body: some View {
        if isShown {
            Finger(isDown: isDown)
                .task {
                    guard !reduceMotion else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(0.9))
                        withAnimation(.easeInOut(duration: 0.3)) { isDown.toggle() }
                    }
                }
        }
    }
}

/// ためす前と、できた後のことば
private struct TryLine: View {
    let isDone: Bool
    let before: String
    let after: String

    var body: some View {
        Label(isDone ? after : before, systemImage: isDone ? "checkmark.circle.fill" : "hand.tap")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isDone ? Palette.actualText : Palette.secondary)
            .accessibilityIdentifier("tryLine")
    }
}

/// 長押しすると、この画面の中で本当にタイマーが動きだす。「完了」と「記録して終了」のちがいもためせる。記録には残らない。
private struct HoldDemo: View {
    private struct Running { let index: Int; let since: Date }
    private struct Finished { var time: TimeInterval; var isDone: Bool }
    private static let plans = [("9:00", "企画書", 90), ("11:00", "定例ミーティング", 60)].map { (time: $0.0, title: $0.1, minutes: $0.2) }

    @Environment(\.reducesMotion) private var reduceMotion
    @State private var running: Running?
    @State private var finished: [Int: Finished] = [:]
    @State private var triedDone = false
    @State private var triedStop = false
    @State private var holds = 0

    private var hasHeld: Bool { holds > 0 }

    private var advice: String {
        if running != nil { return "タイマーが動きました。下のどちらかで止めてみてください" }
        if !hasHeld { return "下の予定を、指で長押ししてみてください" }
        return triedDone ? "もう1つを長押しして、「記録して終了」もためせます" : "もう一度長押しして、「完了」もためせます"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TryLine(isDone: triedDone && triedStop && running == nil, before: advice, after: "できました。「今日」の予定でも同じです")
            VStack(spacing: 0) {
                ForEach(Self.plans.indices, id: \.self) { index in
                    row(index)
                    if index == 0 { Palette.line.frame(height: 1) }
                }
            }
            .card(24)
            .clipShape(.rect(cornerRadius: 24))
            if let running { timer(running).transition(.opacity) }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: holds)
    }

    private func row(_ index: Int) -> some View {
        let plan = Self.plans[index]
        let isRunning = running?.index == index
        let result = isRunning ? nil : finished[index]
        return HStack(spacing: 12) {
            Text(plan.time).font(.subheadline.monospacedDigit())
                .foregroundStyle(isRunning ? Palette.actualText : Palette.secondary)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                StrikeText(text: plan.title, isStruck: result?.isDone == true).font(isRunning ? .headline : .body)
                if let result {
                    Text(result.isDone ? "\(Fmt.elapsed(result.time)) で完了" : "\(Fmt.elapsed(result.time)) を記録。長押しで、つづきから計れます")
                        .font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                        .accessibilityIdentifier("guideResult-\(index)")
                }
            }
            Spacer(minLength: 0)
            if isRunning {
                Text("計っています").font(.footnote.weight(.semibold)).foregroundStyle(Palette.actualText)
            } else if result?.isDone == true {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Palette.actual).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .background(isRunning ? Palette.runningRow : .clear)
        .overlay { if index == 0 { FingerHint(isShown: !hasHeld) } }
        .contentShape(.rect)
        .onLongPressGesture(minimumDuration: 0.45) { start(index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "タイマーをはじめる") { start(index) }
        .accessibilityIdentifier("guidePlan-\(index)")
    }

    private func timer(_ running: Running) -> some View {
        let plan = Self.plans[running.index]
        return VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: running.since, by: 1)) { _ in
                let elapsed = Date.now.timeIntervalSince(running.since)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(plan.title).font(.headline)
                        Spacer()
                        Text("予定 \(Fmt.duration(minutes: plan.minutes))").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    Text(Fmt.elapsed(elapsed)).font(.system(size: 44, weight: .bold).monospacedDigit())
                        .accessibilityIdentifier("guideElapsed")
                    ProgressView(value: min(elapsed, Double(plan.minutes * 60)), total: Double(plan.minutes * 60)).tint(Palette.actual)
                }
            }
            HStack(spacing: 8) {
                Button("完了", systemImage: "checkmark") { finish(running, isDone: true) }
                    .accessibilityIdentifier("guideFinish")
                Button("記録して終了", systemImage: "stop.fill") { finish(running, isDone: false) }
                    .accessibilityIdentifier("guideStop")
            }
            .buttonStyle(PillButtonStyle(isQuiet: true))
            FinishExplanation()
        }
        .padding(16)
        .card(24)
    }

    private func start(_ index: Int) {
        // 動いている間にもう1つを長押しした時は、前の分を記録してから切りかえる
        if let running {
            guard running.index != index else { return }
            finished[running.index] = Finished(time: Date.now.timeIntervalSince(running.since), isDone: false)
        }
        holds += 1
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            // 記録して終了した予定は、つづきから
            let before = finished[index].map { $0.isDone ? 0 : $0.time } ?? 0
            finished[index] = nil
            running = Running(index: index, since: .now.addingTimeInterval(-before))
        }
    }

    private func finish(_ running: Running, isDone: Bool) {
        if isDone { triedDone = true } else { triedStop = true }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            finished[running.index] = Finished(time: Date.now.timeIntervalSince(running.since), isDone: isDone)
            self.running = nil
        }
    }
}

private struct CheckDemo: View {
    @State private var isDone = false
    @State private var hasTried = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TryLine(isDone: hasTried, before: "右の丸を押してみてください", after: "できました。もう一度押すと、元にもどります")
            HStack(spacing: 12) {
                Text("9:00").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                    .frame(width: 48, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    StrikeText(text: "企画書", isStruck: isDone)
                    if isDone { Text("予定どおり").font(.footnote).foregroundStyle(Palette.secondary) }
                }
                Spacer(minLength: 0)
                DoneMark(title: "見本", isDone: isDone) {
                    isDone.toggle()
                    hasTried = true
                }
                .overlay { FingerHint(isShown: !hasTried) }
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .frame(minHeight: 72)
            .card(24)
        }
    }
}

private struct MoveDemo: View {
    /// 1時間を60ptで描く
    private static let limit: CGFloat = 60
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    /// 動かし始めた時の位置
    @State private var origin: CGFloat = 0
    @State private var isHeld = false
    @State private var hasTried = false

    private var minutes: Int { Int(offset / Self.limit * 60) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TryLine(isDone: hasTried, before: "「資料づくり」を少し押さえて、下へ動かしてみてください", after: "できました。うしろの「ジム」も動きました")
            VStack(alignment: .leading, spacing: 16) {
                Text("\(17 + minutes / 60):\(String(format: "%02d", minutes % 60)) に終わります")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(minutes > 0 ? Palette.over : .primary)
                    .accessibilityIdentifier("guideEnd")
                ZStack(alignment: .top) {
                    plan("資料づくり").overlay { FingerHint(isShown: !hasTried) }
                        .scaleEffect(isHeld && !reduceMotion ? 1.03 : 1)
                        .offset(y: offset)
                        .zIndex(1)
                        .gesture(HoldDragGesture(
                            isEnabled: true,
                            onBegan: {
                                origin = offset
                                withAnimation(.snappy(duration: 0.2)) { isHeld = true }
                            },
                            onMoved: { moved in
                                // 本物と同じように、15分ずつ動く
                                offset = min(Self.limit, max(0, ((origin + moved) / 15).rounded() * 15))
                                if offset != origin { hasTried = true }
                            },
                            onEnded: { withAnimation(.snappy(duration: 0.2)) { isHeld = false } }
                        ))
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("guideMove")
                        .accessibilityAdjustableAction { direction in
                            offset = min(Self.limit, max(0, offset + (direction == .increment ? 15 : -15)))
                            hasTried = true
                        }
                    plan("ジム").offset(y: 68 + offset)
                        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.6), value: offset)
                }
                .frame(maxWidth: .infinity, minHeight: 192, alignment: .top)
            }
            .padding(16)
            .card(24)
            .sensoryFeedback(.selection, trigger: offset)
        }
    }

    private func plan(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Palette.planDash, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .contentShape(.rect)
    }
}

/// AIにたのむと、きのうの実績に合わせて、あしたの予定が変わる。中身はすべて見本。
private struct LearnDemo: View {
    @Environment(\.reducesMotion) private var reduceMotion
    /// 0：まだ　1：たのんだ　2：返事が来た
    @State private var step = 0
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TryLine(isDone: step == 2, before: "下のボタンで、AIにたのんでみてください", after: "実績に合わせて、予定が30分長くなりました")
            VStack(alignment: .leading, spacing: 12) {
                Text("きのうの記録").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                record("資料づくり", planned: 60, actual: 90)
                record("英語の勉強", planned: 60, actual: 55)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(24)
            if step == 0 {
                Button("「あしたの予定を立てて」とたのむ", systemImage: "sparkles", action: ask)
                    .buttonStyle(PillButtonStyle(isQuiet: true))
                    .accessibilityIdentifier("guideAsk")
            } else {
                bubble("あしたの予定を立てて", isMine: true)
                if step == 2 {
                    bubble("資料づくりは、きのう予定より30分のびていました。あしたは1時間30分とります。", isMine: false).transition(.opacity)
                    result.transition(.opacity)
                }
            }
            Text("使うには、\(app.mode == .sample ? "設定" : "つぎのページ")でAIとつないで、「AIが予定と記録を読めるようにする」をオンにします。オンにするまで、AIには見えません。")
                .font(.footnote).foregroundStyle(Palette.secondary)
        }
        .sensoryFeedback(.success, trigger: step) { $1 == 2 }
    }

    private func ask() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { step = 1 }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { step = 2 }
        }
    }

    /// 上が予定、下が実際。のびた分は色を変える。
    private func record(_ title: String, planned: Int, actual: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("予定 \(Fmt.duration(minutes: planned)) → 実際 \(Fmt.duration(minutes: actual))").font(.footnote.monospacedDigit())
                    .foregroundStyle(actual > planned ? Palette.over : Palette.secondary)
            }
            GeometryReader { geo in
                let unit = geo.size.width / 100
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(Palette.planDash.opacity(0.6)).frame(width: unit * CGFloat(planned), height: 6)
                    HStack(spacing: 0) {
                        Palette.actual.frame(width: unit * CGFloat(min(planned, actual)))
                        Palette.over.frame(width: unit * CGFloat(max(0, actual - planned)))
                    }
                    .frame(height: 6)
                    .clipShape(.capsule)
                }
            }
            .frame(height: 15)
            .accessibilityHidden(true)
        }
    }

    private func bubble(_ text: String, isMine: Bool) -> some View {
        Text(text).font(.subheadline)
            .foregroundStyle(isMine ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isMine ? Palette.actual : Palette.fill, in: .rect(cornerRadius: 18))
            .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
            .accessibilityLabel("\(isMine ? "あなた" : "AI")：\(text)")
    }

    private var result: some View {
        HStack(spacing: 12) {
            Capsule().fill(LabelTint.purple.color).frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("資料づくり").font(.headline)
                Text("あした 9:00〜10:30").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            Text("＋30分").font(.footnote.weight(.semibold)).foregroundStyle(Palette.actualText)
        }
        .padding(16)
        .card(24)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guideResult")
    }
}

// MARK: - 連携のしかた

private struct ConnectGuide: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isDenied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("iPhoneのカレンダー").font(.headline)
                Text("予定を読みこむだけで、カレンダーの中身は書きかえません。").font(.subheadline).foregroundStyle(Palette.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            CalendarChoiceList()
            VStack(alignment: .leading, spacing: 12) {
                Text("Googleカレンダーなど").font(.headline)
                Text("先にiPhoneのカレンダーへ入れると、ここにも出ます。").font(.subheadline).foregroundStyle(Palette.secondary)
                NumberedStep(1, "iPhoneの「設定」をひらく")
                NumberedStep(2, "「アプリ」→「カレンダー」→「カレンダーアカウント」")
                NumberedStep(3, "「アカウントを追加」で「Google」をえらんでログイン")
                NumberedStep(4, "この画面で、出す場所をえらぶ")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            if app.mode != .sample {
                VStack(alignment: .leading, spacing: 8) {
                    Text("AI（ChatGPT・Claudeなど）").font(.headline)
                    ConnectorCard()
                }
            }
        }
        .alert("カレンダーが許可されていません", isPresented: $isDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリで許可すると使えます。")
        }
    }
}
