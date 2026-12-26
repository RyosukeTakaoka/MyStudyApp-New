import SwiftUI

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                guard rolled else { return }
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

/// 高さ50ptの丸いボタン
struct PillButtonStyle: ButtonStyle {
    /// 灰色の、2番目のボタン
    var isQuiet = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isQuiet ? Color.primary : .white)
            .frame(maxWidth: .infinity, minHeight: 50)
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

    var body: some View {
        GeometryReader { geo in
            if sizeClass == .regular, geo.size.width > geo.size.height {
                HStack(spacing: 0) {
                    main.frame(width: geo.size.width * 0.7)
                    ScrollView { side.padding(16) }
                        .frame(width: geo.size.width * 0.3)
                }
            } else {
                main
            }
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
                if !isBesideToday, let block = app.activeBlock ?? app.nextBlock(now: now) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.activeBlock == nil ? "つぎの予定" : "いまの予定")
                                .font(.footnote).foregroundStyle(Palette.secondary)
                            Text(block.title).font(.headline)
                        }
                        Button(app.activeBlock == nil ? "タイマーをはじめる" : "タイマーをひらく") { app.timerBlock = block }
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

// MARK: - 予定の追加と編集

enum EditorTarget: Identifiable {
    case new(day: Date)
    case existing(PlanBlock)
    var id: String {
        switch self {
        case .new: "new"
        case .existing(let block): block.id.uuidString
        }
    }
}

struct BlockEditor: View {
    let target: EditorTarget
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var start: Date
    @State private var end: Date
    @FocusState private var isTitleFocused: Bool

    init(target: EditorTarget) {
        self.target = target
        switch target {
        case .existing(let block):
            _title = State(initialValue: block.title)
            _start = State(initialValue: block.start)
            _end = State(initialValue: block.end)
        case .new(let day):
            // 今日なら次の15分から、ほかの日なら9時から
            let now = AppClock.now
            let minutes = Cal.isSameDay(day, now) ? min((Cal.minutes(of: now) / 15 + 1) * 15, 23 * 60 + 30) : 9 * 60
            let start = Cal.time(minutes, on: day)
            _title = State(initialValue: "")
            _start = State(initialValue: start)
            _end = State(initialValue: start.addingTimeInterval(3600))
        }
    }

    private var block: PlanBlock? {
        if case .existing(let block) = target { block } else { nil }
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("予定の名前", text: $title)
                        .focused($isTitleFocused)
                        .submitLabel(.done)
                    DatePicker("はじまり", selection: $start)
                    DatePicker("おわり", selection: $end, in: start.addingTimeInterval(60)...)
                } footer: {
                    if block?.sourceRaw == PlanSource.calendar.rawValue {
                        Text("iPhoneのカレンダーから読みこんだ予定です。ここで変えても、カレンダーの中身は変わりません。")
                    }
                }
                if let block, app.activeBlock?.id != block.id {
                    Section("実際の記録") {
                        if block.sessions.isEmpty {
                            if block.start <= AppClock.now {
                                Button("予定どおりできた") { app.store.recordAsPlanned(block); dismiss() }
                            } else {
                                Text("まだありません").foregroundStyle(.secondary)
                            }
                        } else {
                            LabeledContent("使った時間", value: Fmt.duration(block.actualDuration(at: AppClock.now)))
                            Button("記録を消す", role: .destructive) { app.store.clearRecord(block); dismiss() }
                        }
                    }
                    Section {
                        Button("予定を消す", role: .destructive) { app.store.delete(block); dismiss() }
                    }
                }
            }
            .navigationTitle(block == nil ? "予定を追加" : "予定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(trimmed.isEmpty || end <= start)
                }
            }
            .onChange(of: start) { old, new in end = end.addingTimeInterval(new.timeIntervalSince(old)) }
            .onAppear { isTitleFocused = block == nil }
        }
        .presentationDetents([.medium, .large])
        .countsAsOpenSheet()
    }

    private func save() {
        if let block {
            app.store.edit(block, title: trimmed, start: start, end: end)
        } else {
            app.store.add(title: trimmed, start: start, end: end)
        }
        app.refreshLiveActivity()
        dismiss()
    }
}
