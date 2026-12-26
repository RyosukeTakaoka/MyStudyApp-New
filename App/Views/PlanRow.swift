import SwiftUI

/// 予定の行。押すと編集、長押しでタイマー、右の丸いチェックで終わり。
/// 青くぬるのは「タイマーが動いている」時だけ。ほかのようすは、題名の上の小さい札で伝える。
struct PlanRow: View {
    enum Status { case running, paused, current, normal }

    let block: PlanBlock
    let status: Status
    let now: Date
    /// 今日の予定だけ、長押しでタイマーを始められる
    var canHold = true
    let onOpen: () -> Void
    let onHold: () -> Void
    let onToggle: () -> Void
    @State private var holds = 0
    @Environment(AppModel.self) private var app

    var body: some View {
        let label = app.labels.label(for: block)
        HStack(spacing: 0) {
            Group {
                HStack(spacing: 12) {
                    if !block.isTimeless {
                        Text(Fmt.time(block.start))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(status == .running ? Palette.actualText : Palette.secondary)
                            .frame(width: 48, alignment: .leading)
                    }
                    Capsule().fill(label.tint.color).frame(width: 4).padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        if let tag { StatusTag(text: tag) }
                        StrikeText(text: block.title, isStruck: block.isDone)
                            .font(status == .normal ? .body : .headline)
                        if block.hasLength, status == .running || status == .paused { progress }
                        HStack(spacing: 8) {
                            LabelTag(label: label)
                            if block.repeatID != nil {
                                Image(systemName: "repeat").font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary).accessibilityLabel("くり返し")
                            }
                            if let detail { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(2) }
                        }
                        if !block.note.isEmpty {
                            Text(block.note).font(.footnote).foregroundStyle(Palette.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .onTapGesture(perform: onOpen)
            .onLongPressGesture(minimumDuration: 0.45) {
                guard canHold, !block.isDone else { return }
                holds += 1
                onHold()
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: holds)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "タイマーをはじめる") { if canHold, !block.isDone { onHold() } }
            .accessibilityIdentifier("row-\(block.title)")
            DoneMark(title: block.title, isDone: block.isDone, action: onToggle)
                .padding(.trailing, 6)
        }
        .background(status == .running ? Palette.runningRow : .clear)
    }

    /// 終わった予定は一言、途中まで計った予定は使った時間、それ以外は予定の長さ
    private var detail: String? {
        if let remark = block.remark { return remark }
        let actual = block.actualDuration(at: now)
        if status == .normal || status == .current, actual >= 60 {
            return block.hasLength ? "\(Fmt.duration(actual)) / \(Fmt.duration(block.plannedDuration))" : Fmt.duration(actual)
        }
        return block.hasLength ? Fmt.duration(block.plannedDuration) : nil
    }

    private var tag: String? {
        switch status {
        case .paused: "一時停止中"
        case .current: "今の予定"
        case .running, .normal: nil
        }
    }

    private var progress: some View {
        ProgressView(value: min(block.actualDuration(at: now), block.plannedDuration), total: max(block.plannedDuration, 1))
            .tint(status == .running ? Palette.actual : Palette.secondary)
    }
}

/// 「一時停止中」「今の予定」の札
struct StatusTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.planDash) }
    }
}

struct DoneMark: View {
    let title: String
    let isDone: Bool
    let action: () -> Void
    @Environment(\.reducesMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(Palette.planDash, lineWidth: 1.5)
                Circle().fill(Palette.actual).scaleEffect(isDone ? 1 : 0.2).opacity(isDone ? 1 : 0)
                Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white).opacity(isDone ? 1 : 0)
            }
            .frame(width: 26, height: 26)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: isDone)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: isDone) { _, done in done }
        .accessibilityLabel("\(title)を終わりにする")
        .accessibilityAddTraits(isDone ? .isSelected : [])
        .accessibilityIdentifier("done-\(title)")
    }
}

/// 終わった時に、題名へ左から線が引かれる文字
struct StrikeText: View {
    let text: String
    let isStruck: Bool
    @Environment(\.reducesMotion) private var reduceMotion

    var body: some View {
        Text(text)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .textRenderer(StrikeRenderer(progress: isStruck ? 1 : 0))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: isStruck)
    }
}

private struct StrikeRenderer: TextRenderer {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { context.draw(line) }
        // 2行の時は、1行目を引き終わってから2行目へ進む
        var rest: CGFloat = layout.reduce(0) { $0 + $1.typographicBounds.width } * progress
        for line in layout {
            let bounds = line.typographicBounds
            let width = min(rest, bounds.width)
            guard width > 0 else { return }
            let y = bounds.origin.y - bounds.ascent * 0.34
            var path = Path()
            path.move(to: CGPoint(x: bounds.origin.x, y: y))
            path.addLine(to: CGPoint(x: bounds.origin.x + width, y: y))
            context.stroke(path, with: .foreground, lineWidth: 1.5)
            rest -= width
        }
    }
}
