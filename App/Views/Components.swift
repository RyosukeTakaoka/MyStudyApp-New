import SwiftUI

extension EnvironmentValues {
    /// 画面の動きを少なくする。iPhoneの設定か、アプリの設定のどちらかがオンの時。
    @Entry var reducesMotion = false
}

// MARK: - 回る数字

/// 1けたぶん。position が 3.4 なら、3 が4割上へ流れて次の 4 が見え始めている状態。
private struct RollingDigit: View, Animatable {
    var position: Double
    let height: CGFloat

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let base = position.rounded(.down)
        let fraction = position - base
        ZStack {
            Text(verbatim: "\(digit(base))").offset(y: -fraction * height)
            Text(verbatim: "\(digit(base + 1))").offset(y: (1 - fraction) * height)
        }
        .frame(height: height)
        .clipped()
    }

    private func digit(_ value: Double) -> Int {
        let rest = Int(value) % 10
        return rest < 0 ? rest + 10 : rest
    }
}

private struct DigitColumn: View {
    let digit: Int
    let height: CGFloat
    let isRolled: Bool
    let delay: Double
    @State private var position: Double
    @Environment(\.reducesMotion) private var reduceMotion

    private static let lead = 7.0

    init(digit: Int, height: CGFloat, isRolled: Bool, delay: Double) {
        self.digit = digit
        self.height = height
        self.isRolled = isRolled
        self.delay = delay
        _position = State(initialValue: Double(digit) - (isRolled ? 0 : Self.lead))
    }

    var body: some View {
        RollingDigit(position: position, height: height)
            .onChange(of: isRolled) { _, rolled in
                guard rolled else {
                    position = Double(digit) - Self.lead
                    return
                }
                move(to: Double(digit), .timingCurve(0.2, 0.9, 0.25, 1.06, duration: 1.4).delay(delay))
            }
            .onChange(of: digit) { _, new in
                guard isRolled else {
                    position = Double(new) - Self.lead
                    return
                }
                // いまの位置から近い方向へ回す（9→0 は1つ進むだけ）
                let current = position.rounded()
                var step = (Double(new) - current).truncatingRemainder(dividingBy: 10)
                if step > 5 { step -= 10 } else if step < -5 { step += 10 }
                move(to: current + step, .timingCurve(0.2, 0.9, 0.25, 1.1, duration: 0.6))
            }
    }

    private func move(to target: Double, _ animation: Animation) {
        if reduceMotion { position = target } else { withAnimation(animation) { position = target } }
    }
}

/// 数字だけが1けたずつ回る文字。「:」や「%」はそのまま出す。
struct RollingText: View {
    let text: String
    var size: CGFloat = 56
    var height: CGFloat = 60
    var isRolled = true
    var symbolColor: Color?

    var body: some View {
        let characters = Array(text)
        HStack(spacing: 0) {
            // 右から番号をつけると、9:05 → 10:05 とけたが増えても下の位がずれない
            ForEach(characters.indices, id: \.self) { index in
                let character = characters[index]
                Group {
                    if let digit = character.wholeNumberValue {
                        DigitColumn(digit: digit, height: height, isRolled: isRolled, delay: Double(index) * 0.08)
                    } else {
                        Text(String(character)).foregroundStyle(symbolColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground)).frame(height: height)
                    }
                }
                .id(characters.count - index)
            }
        }
        .font(.system(size: size, weight: .bold).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

// MARK: - 小さい部品

/// 「+25分」などのオレンジの札
struct OverChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(Palette.onOver)
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
            .background(Palette.over, in: .rect(cornerRadius: 10))
            .fixedSize()
    }
}

/// 「目標より59分おそい」などの、少し大きいオレンジの札
struct LateChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(Palette.onOver)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Palette.over, in: .capsule)
    }
}

/// 丸いボタン
struct PillButtonStyle: ButtonStyle {
    /// 灰色の、2番目のボタン
    var isQuiet = false
    /// 横に3つならべる時の、小さい形
    var isSmall = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(isSmall ? .footnote.weight(.semibold) : .headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isQuiet ? Color.primary : .white)
            .frame(maxWidth: .infinity, minHeight: isSmall ? 44 : 50)
            .background(isQuiet ? Palette.fill : Palette.actual, in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { IconCircle(symbol: symbol) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }
}

/// 丸いボタンの見た目。メニューの目印にも使う。
struct IconCircle: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.primary)
            .frame(width: 44, height: 44)
            .background(Palette.card, in: .circle)
            .contentShape(.circle)
    }
}

/// 開いている間は、朝のまとめを出さずに待たせる
private struct OpenSheet: ViewModifier {
    @Environment(AppModel.self) private var app
    func body(content: Content) -> some View {
        content.onAppear { app.openSheets += 1 }.onDisappear { app.openSheets -= 1 }
    }
}

extension View {
    func countsAsOpenSheet() -> some View { modifier(OpenSheet()) }

    func card(_ radius: CGFloat = 16) -> some View {
        background(Palette.card, in: .rect(cornerRadius: radius))
    }
}

/// iPadの横向きは「メイン7：サブ3」。それ以外はメインだけ。
struct AdaptiveSplit<Main: View, Side: View>: View {
    @ViewBuilder var main: Main
    @ViewBuilder var side: Side
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var size = CGSize.zero

    var body: some View {
        // main はいつも同じ場所に置く。分けて書くと、切りかわった時に作り直されて、開いていたシートが閉じてしまう。
        HStack(spacing: 0) {
            main.frame(maxWidth: .infinity, maxHeight: .infinity)
            if sizeClass == .regular, size.width > size.height {
                ScrollView { side.padding(16) }
                    .frame(width: size.width * 0.3)
            }
        }
        .background {
            // キーボードが出ても「横長になった」と数えないように、キーボードをのぞいた大きさで見る
            GeometryReader { geo in
                Color.clear.onChange(of: geo.size, initial: true) { _, new in size = new }
            }
            .ignoresSafeArea(.keyboard)
        }
        .background(Palette.background)
    }
}

/// iPadの横向きで右側に出るまとめ
struct SidePanel: View {
    @Environment(AppModel.self) private var app
    /// 「今日」には終わる時刻と次の予定がもうあるので、今週の割合だけを出す
    var isBesideToday = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = AppClock.now
            VStack(alignment: .leading, spacing: 16) {
                if !isBesideToday, let end = app.projectedEnd(now: now) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("このままなら").font(.subheadline).foregroundStyle(Palette.secondary)
                        RollingText(text: Fmt.time(end), size: 48, height: 52, symbolColor: Palette.actualBright)
                        Text("に終わります").font(.headline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .card(24)
                } else if isBesideToday {
                    WeekSentenceCard(now: now)
                }
                if !isBesideToday, !app.activeBlocks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("いま計っている予定").font(.footnote).foregroundStyle(Palette.secondary)
                        ActiveTimerRows()
                    }
                    .padding(16)
                    .card()
                } else if !isBesideToday, let block = app.nextBlock(now: now) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("つぎの予定").font(.footnote).foregroundStyle(Palette.secondary)
                            Text(block.title).font(.headline)
                        }
                        Button("タイマーをはじめる") { app.timerBlock = block }
                            .buttonStyle(PillButtonStyle())
                    }
                    .padding(16)
                    .card()
                }
            }
        }
    }
}

private struct WeekSentenceCard: View {
    @Environment(AppModel.self) private var app
    let now: Date

    var body: some View {
        let start = Cal.mondayWeekStart(now)
        let stats = app.store.stats(app.store.blocks(from: start, to: Cal.adding(days: 7, to: start)), now: now)
        VStack(alignment: .leading, spacing: 4) {
            Text("今週").font(.subheadline).foregroundStyle(Palette.secondary)
            if let percent = stats.percent {
                Text("予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) を実際にできています")
                    .font(.title2.bold())
            } else {
                Text("記録はまだありません").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .card(24)
    }
}
