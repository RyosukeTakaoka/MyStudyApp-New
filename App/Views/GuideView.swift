import SwiftUI

/// 使い方。はじめの設定が終わったあとに1回だけ自動で出し、設定からいつでも見られる。
struct GuideView: View {
    enum Page: Int, CaseIterable { case about, hold, check, add, week, move, learn, connect }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var page: Page
    @State private var pages: [Page]
    @State private var aboutScene: WelcomeStory.Scene = .plan
    /// ためし終わったページ
    @State private var tried: Set<Page> = []
    private var isFirstTime: Bool { pages.first != .about }
    private var index: Int { pages.firstIndex(of: page) ?? 0 }
    /// はじめての時は、ためし終わるまで「つぎへ」を押せない。先に進みたい人には「スキップ」がある。
    private var isWaiting: Bool { isFirstTime && !tried.contains(page) }

    /// はじめての人は、説明と「つなぐ」を見たばかりなので、さわってためすページだけにする
    init(isFirstTime: Bool = false) {
        let pages: [Page] = isFirstTime ? [.hold, .check, .add, .week, .move, .learn] : Page.allCases
        _pages = State(initialValue: pages)
        _page = State(initialValue: pages[0])
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                if isFirstTime, index > 0 {
                    IconButton(symbol: "chevron.left", label: "もどる") { page = pages[index - 1] }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(pages, id: \.self) {
                        Circle().fill($0 == page ? Palette.actual : Palette.line).frame(width: 8, height: 8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(pages.count)つのうち\(index + 1)つめ")
                Spacer()
                Button(isFirstTime ? "スキップ" : "とじる") { if isFirstTime { goNext() } else { dismiss() } }.font(.subheadline).frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 16)
            if isFirstTime {
                // 指で横に送って、練習を通りすぎないようにする
                content(page).id(page).transition(.opacity)
            } else {
                TabView(selection: $page) {
                    ForEach(pages, id: \.self) { content($0).tag($0) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            Button(page == pages.last ? (isFirstTime ? "今日をひらく" : "とじる") : "つぎへ", action: goNext)
            .buttonStyle(PillButtonStyle())
            .disabled(isWaiting)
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
        } else if index + 1 < pages.count {
            withAnimation(reduceMotion ? nil : .default) { page = pages[index + 1] }
        } else {
            dismiss()
        }
    }

    @ViewBuilder
    private func content(_ page: Page) -> some View {
        switch page {
        case .about:
            guidePage("何ができるアプリ？", "AIが立てた予定を受け取って、実際にかかった時間を計ります。ずれたら、今日が何時に終わるかをすぐに計算しなおします。") { WelcomeStory(scene: $aboutScene) }
        case .hold:
            guidePage("長押しでタイマー", "「今日」の予定を長押しすると、その予定のタイマーがすぐに始まります。") { HoldDemo { tried.insert(.hold) } }
        case .check:
            guidePage("終わったら丸をタップ", "右の丸を押すと、予定が終わりになります。") { CheckDemo { tried.insert(.check) } }
        case .add:
            guidePage("予定とやることを足す", "「今日」の右上の「＋」で足します。「買い物」のように時刻を決めないものは、「時刻なし」にすると「やること」に入ります。") { AddDemo { tried.insert(.add) } }
        case .week:
            guidePage("週に何回かは、タスクに", "「英単語を週5回」のようなことは、「ふりかえり」の「タスク」で決めます。できた回数だけ、しるしが付きます。") { WeekTaskDemo { tried.insert(.week) } }
        case .move:
            guidePage("おくれたら、ずらす", "「カレンダー」の日の画面で、予定を少し押さえたまま上下に動かします。うしろの予定と、終わる時刻もいっしょに動きます。") { MoveDemo { tried.insert(.move) } }
        case .learn:
            guidePage("AIが実績を読んで、つぎに生かす", "予定だけでなく、実際にかかった時間もAIが読めます。のびやすい予定を見つけて、つぎの計画を直してもらえます。") { LearnDemo { tried.insert(.learn) } }
        case .connect:
            guidePage("予定をつなぐ", "ほかのアプリの予定を、ここに読みこめます。") { ConnectGuide() }
        }
    }

    private func guidePage(_ title: String, _ text: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            PageLayout(title: title, text: text, content: content)
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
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

/// この画面の中で本当にタイマーを動かして、1つずつ順番に練習する。記録には残らない。
private struct HoldDemo: View {
    /// 長押し → 記録して終了 → もう一度長押し → 完了 → 2つ同時に動かす
    private enum Lesson { case hold, stop, again, finish, both, done }
    private struct Finished { var time: TimeInterval; var isDone: Bool }
    private static let plans = [("9:00", "企画書", 90), ("11:00", "定例ミーティング", 60), ("14:00", "英語の勉強", 60)].map { (time: $0.0, title: $0.1, minutes: $0.2) }

    let onDone: () -> Void
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var lesson: Lesson = .hold
    /// 動いているタイマーと、始めた時刻
    @State private var running: [Int: Date] = [:]
    @State private var finished: [Int: Finished] = [:]
    @State private var holds = 0

    private var advice: (step: Int, text: String) {
        switch lesson {
        case .hold: (1, "「企画書」を、指で長押ししてください")
        case .stop: (2, "動きました。つづきをあとでする時は「記録して終了」です。押してください")
        case .again: (3, "時間が残りました。もう一度長押しすると、つづきから計れます")
        case .finish: (3, "予定が終わった時は「完了」です。押してください")
        case .both: (4, running.isEmpty ? "さいごに、のこりの2つを順番に長押ししてください" : "動かしたまま、もう1つも長押ししてください")
        case .done: (4, "できました。タイマーは、いくつでも同時に動かせます")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(lesson == .done ? "\(Image(systemName: "checkmark"))" : "\(advice.step)/4")
                    .font(.footnote.bold().monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Palette.actual, in: .capsule)
                Text(advice.text).font(.subheadline.weight(.semibold))
                    .foregroundStyle(lesson == .done ? Palette.actualText : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("holdAdvice")
            VStack(spacing: 0) {
                ForEach(Self.plans.indices, id: \.self) { index in
                    row(index)
                    if index < Self.plans.count - 1 { Palette.line.frame(height: 1) }
                }
            }
            .background(Palette.card)
            .clipShape(.rect(cornerRadius: 24))
            if lesson == .both || lesson == .done {
                HStack(spacing: 12) {
                    ForEach(running.keys.sorted(), id: \.self) { small($0) }
                }
            } else if let index = running.keys.first {
                timer(index).transition(.opacity)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: holds)
        .sensoryFeedback(.success, trigger: lesson) { $1 == .done }
    }

    /// いま長押しできる予定
    private func canHold(_ index: Int) -> Bool {
        guard running[index] == nil, finished[index]?.isDone != true else { return false }
        return lesson == .hold ? index == 0 : lesson == .again ? finished[index] != nil : lesson == .both
    }

    private func row(_ index: Int) -> some View {
        let plan = Self.plans[index]
        let isRunning = running[index] != nil
        let result = isRunning ? nil : finished[index]
        return HStack(spacing: 12) {
            Text(plan.time).font(.subheadline.monospacedDigit())
                .foregroundStyle(isRunning ? Palette.actualText : Palette.secondary)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                StrikeText(text: plan.title, isStruck: result?.isDone == true).font(isRunning ? .headline : .body)
                if let result {
                    Text("\(Fmt.elapsed(result.time)) \(result.isDone ? "で完了" : "を記録")")
                        .font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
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
        .frame(minHeight: 60)
        .background(isRunning ? Palette.runningRow : .clear)
        .overlay(alignment: .trailing) { FingerHint(isShown: canHold(index)).padding(.trailing, 32) }
        .contentShape(.rect)
        .onLongPressGesture(minimumDuration: 0.45) { start(index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "タイマーをはじめる") { start(index) }
        .accessibilityIdentifier("guidePlan-\(index)")
    }

    private func timer(_ index: Int) -> some View {
        let plan = Self.plans[index]
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(plan.title).font(.headline)
                Spacer()
                Text("予定 \(Fmt.duration(minutes: plan.minutes))").font(.footnote).foregroundStyle(Palette.secondary)
            }
            elapsed(index, size: 44)
            // いま押すボタンだけを青くして、もう1つは押せなくする
            HStack(spacing: 8) {
                Button("完了", systemImage: "checkmark") { finish(index, isDone: true) }
                    .buttonStyle(PillButtonStyle(isQuiet: lesson != .finish))
                    .disabled(lesson != .finish)
                    .accessibilityIdentifier("guideFinish")
                Button("記録して終了", systemImage: "stop.fill") { finish(index, isDone: false) }
                    .buttonStyle(PillButtonStyle(isQuiet: lesson != .stop))
                    .disabled(lesson != .stop)
                    .accessibilityIdentifier("guideStop")
            }
        }
        .padding(16)
        .card(24)
    }

    /// 2つならべる時の、小さいタイマー
    private func small(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.plans[index].title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            elapsed(index, size: 32)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(24)
    }

    private func elapsed(_ index: Int, size: CGFloat) -> some View {
        let since = running[index] ?? .now
        return TimelineView(.periodic(from: since, by: 1)) { _ in
            Text(Fmt.elapsed(Date.now.timeIntervalSince(since))).font(.system(size: size, weight: .bold).monospacedDigit())
        }
        .accessibilityIdentifier("guideElapsed-\(index)")
    }

    private func start(_ index: Int) {
        guard canHold(index) else { return }
        holds += 1
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            // 記録して終了した予定は、つづきから
            running[index] = Date.now.addingTimeInterval(-(finished[index]?.time ?? 0))
            finished[index] = nil
            switch lesson {
            case .hold: lesson = .stop
            case .again: lesson = .finish
            case .both where running.count == 2:
                lesson = .done
                onDone()
            default: break
            }
        }
    }

    private func finish(_ index: Int, isDone: Bool) {
        guard let since = running[index] else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            finished[index] = Finished(time: Date.now.timeIntervalSince(since), isDone: isDone)
            running[index] = nil
            lesson = isDone ? .both : .again
        }
    }
}

private struct CheckDemo: View {
    let onDone: () -> Void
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
                    onDone()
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

/// 「＋」から、時刻なしの「やること」を足して、終わりにする
private struct AddDemo: View {
    private enum Lesson { case open, timeless, save, check, done }

    let onDone: () -> Void
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var lesson: Lesson = .open
    @State private var isTimeless = false
    @State private var isDone = false

    private var isEditing: Bool { lesson == .timeless || lesson == .save }

    private var advice: String {
        switch lesson {
        case .open: "「＋」を押してみてください"
        case .timeless: "「時刻なし」をえらんでください"
        case .save: "「保存」を押してください"
        case .check, .done: "「やること」に入りました。終わったら、右の丸を押します"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TryLine(isDone: lesson == .done, before: advice, after: "できました。やることも、長押しでタイマーを計れます")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("今日").font(.headline)
                    Spacer()
                    IconButton(symbol: "plus", label: "見本に予定を追加") { go(.timeless) }
                        .disabled(lesson != .open)
                        .overlay { FingerHint(isShown: lesson == .open) }
                        .accessibilityIdentifier("guideAdd")
                }
                HStack(spacing: 12) {
                    Text("13:00").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                        .frame(width: 48, alignment: .leading)
                    Text("資料づくり")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .card()
                .accessibilityElement(children: .combine)
                if isEditing { editor.transition(.opacity) }
                if lesson == .check || lesson == .done { task.transition(.opacity) }
            }
        }
        .sensoryFeedback(.success, trigger: lesson) { $1 == .done }
    }

    /// 本物の「予定を追加」の画面を、小さくしたもの
    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("予定を追加").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                Spacer()
                Button("保存") { go(.check) }
                    .font(.headline)
                    .foregroundStyle(Palette.actualText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .disabled(lesson != .save)
                    .opacity(lesson == .save ? 1 : 0.4)
                    .overlay { FingerHint(isShown: lesson == .save) }
                    .accessibilityIdentifier("guideSave")
            }
            Text("買い物").font(.body)
            Picker("時刻", selection: $isTimeless) {
                Text("時刻あり").tag(false)
                Text("時刻なし").tag(true)
            }
            .pickerStyle(.segmented)
            .overlay {
                // 右半分の「時刻なし」のまん中に出す
                HStack(spacing: 0) {
                    Color.clear
                    Color.clear.overlay { FingerHint(isShown: lesson == .timeless) }
                }
                .allowsHitTesting(false)
            }
            .onChange(of: isTimeless) { go(isTimeless ? .save : .timeless) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .card(24)
    }

    private var task: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("やること（時刻なし）").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
            HStack(spacing: 12) {
                StrikeText(text: "買い物", isStruck: isDone)
                Spacer(minLength: 0)
                DoneMark(title: "見本の買い物", isDone: isDone) {
                    isDone.toggle()
                    guard lesson == .check else { return }
                    go(.done)
                    onDone()
                }
                .overlay { FingerHint(isShown: lesson == .check) }
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .frame(minHeight: 56)
            .card()
            Text("「やること」は、1日が終わる時刻には入りません。").font(.footnote).foregroundStyle(Palette.secondary).padding(.leading, 4)
        }
    }

    private func go(_ new: Lesson) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { lesson = new }
    }
}

/// 今週のタスクに、しるしを付ける。数字を押しても、つないだ予定を終わりにしても付く。
private struct WeekTaskDemo: View {
    private static let count = 5

    let onDone: () -> Void
    @Environment(\.reducesMotion) private var reduceMotion
    /// 数字を押して付けた分
    @State private var checked = 2
    @State private var isPlanDone = false
    @State private var hasTapped = false
    @State private var hasFinished = false

    private var filled: Int { min(Self.count, checked + (isPlanDone ? 1 : 0)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TryLine(isDone: hasTapped && hasFinished,
                    before: hasTapped ? "つぎは、下の予定の丸を押してみてください" : "あいている数字を押してみてください",
                    after: "できました。予定が終わると、しるしも付きます")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle().fill(LabelTint.blue.color).frame(width: 10, height: 10)
                    Text("英単語").font(.headline)
                    Spacer(minLength: 0)
                    Text("\(filled) / \(Self.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                        .accessibilityIdentifier("guideWeekCount")
                }
                HStack(spacing: 4) { ForEach(0..<Self.count, id: \.self) { box($0) } }
            }
            .padding(16)
            .card(24)
            VStack(alignment: .leading, spacing: 8) {
                Text("今日の予定").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
                HStack(spacing: 12) {
                    Text("16:00").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                        .frame(width: 48, alignment: .leading)
                    StrikeText(text: "英単語", isStruck: isPlanDone)
                    Spacer(minLength: 0)
                    DoneMark(title: "見本の英単語", isDone: isPlanDone) {
                        change { isPlanDone.toggle() }
                        hasFinished = true
                    }
                    .overlay { FingerHint(isShown: hasTapped && !hasFinished) }
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .frame(minHeight: 56)
                .card()
            }
            Text("予定を開いて「今週のタスク」をえらんでおくと、自動で付きます。「ふりかえり」の「日」「週」「月」では、予定と実際のちがいも見られます。")
                .font(.footnote).foregroundStyle(Palette.secondary)
        }
        .sensoryFeedback(.success, trigger: filled) { $1 > $0 }
        .onChange(of: hasTapped && hasFinished) { _, isDone in if isDone { onDone() } }
    }

    private func box(_ index: Int) -> some View {
        let isDone = index < filled
        // 今日の予定で付くしるしは、青い枠にする
        let isWaiting = !isPlanDone && index == filled
        return Button {
            // 本物と同じように、付いているものを押すと1つ減る
            change { checked = max(0, checked + (isDone ? -1 : 1)) }
            if !isDone { hasTapped = true }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(isDone ? Palette.actual : Palette.fill)
                if isWaiting { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.actualBright, lineWidth: 2) }
                if isDone {
                    Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.white)
                } else {
                    Text("\(index + 1)").font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                }
            }
            .frame(width: 40, height: 40)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay { FingerHint(isShown: !hasTapped && index == filled) }
        .accessibilityLabel("英単語の\(index + 1)つめ")
        .accessibilityAddTraits(isDone ? .isSelected : [])
        .accessibilityIdentifier("guideBox-\(index + 1)")
    }

    private func change(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), action)
    }
}

private struct MoveDemo: View {
    /// 1時間を60ptで描く
    private static let limit: CGFloat = 60
    let onDone: () -> Void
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
            .onChange(of: hasTried) { onDone() }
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
    let onDone: () -> Void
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
            Text("使うには、設定でAIとつないで、「AIが予定と記録を読めるようにする」をオンにします。オンにするまで、AIには見えません。")
                .font(.footnote).foregroundStyle(Palette.secondary)
        }
        .sensoryFeedback(.success, trigger: step) { $1 == 2 }
    }

    private func ask() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { step = 1 }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { step = 2 }
            onDone()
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
