import SwiftUI

/// タイマー1つぶんのボタン。「今日」とタイマーの画面で同じものを使う。押したらすぐ効き、確かめの画面は出さない。
struct TimerActionButtons: View {
    let block: PlanBlock
    /// いくつも同時に動いている時の、横1列の形
    var isSmall = false
    @Environment(AppModel.self) private var app
    var onFinish: () -> Void = {}

    var body: some View {
        if isSmall {
            HStack(spacing: 8) {
                pause.buttonStyle(PillButtonStyle(isSmall: true))
                Group { finish; stop }.buttonStyle(PillButtonStyle(isQuiet: true, isSmall: true))
            }
        } else {
            VStack(spacing: 12) {
                pause.buttonStyle(PillButtonStyle())
                HStack(spacing: 12) { finish; stop }.buttonStyle(PillButtonStyle(isQuiet: true))
            }
        }
    }

    private var pause: some View {
        Button { app.togglePause(block) } label: { label(block.isPaused ? "再開" : "一時停止", block.isPaused ? "play.fill" : "pause.fill") }
            .accessibilityIdentifier("pauseTimer")
    }

    private var finish: some View {
        Button { end(marksDone: true) } label: { label("完了", "checkmark") }
            .accessibilityHint("予定を終わりにする")
            .accessibilityIdentifier("finishTimer")
    }

    private var stop: some View {
        Button { end(marksDone: false) } label: { label("記録して終了", "stop.fill") }
            .accessibilityHint("かかった時間だけ残して、予定は終わりにしない")
            .accessibilityIdentifier("stopTimer")
    }

    @ViewBuilder
    private func label(_ title: String, _ symbol: String) -> some View {
        if isSmall { Text(title) } else { Label(title, systemImage: symbol) }
    }

    private func end(marksDone: Bool) {
        app.finishTimer(block, marksDone: marksDone)
        onFinish()
    }
}

/// 2つの終わり方のちがい
struct FinishExplanation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Text("完了").bold())：予定が終わった時。予定に線が引かれます。")
            Text("\(Text("記録して終了").bold())：つづきをあとでする時。かかった時間だけ残ります。")
        }
        .font(.footnote)
        .foregroundStyle(Palette.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 動いているタイマーの一覧。押すと、そのタイマーの画面をひらく。
struct ActiveTimerRows: View {
    /// いま画面に出しているタイマーは、一覧に入れない
    var except: UUID?
    var limit = Int.max
    @Environment(AppModel.self) private var app
    var onOpen: ((PlanBlock) -> Void)?

    var body: some View {
        let all = app.activeBlocks.filter { $0.id != except }
        TimelineView(.periodic(from: .now, by: all.allSatisfy(\.isPaused) ? 60 : 1)) { _ in
            let now = AppClock.now
            VStack(spacing: 4) {
                ForEach(all.prefix(limit)) { block in
                    Button { if let onOpen { onOpen(block) } else { app.timerBlock = block } } label: { row(block, now: now) }
                        .buttonStyle(.plain)
                        .accessibilityHint("タイマーをひらく")
                        .accessibilityIdentifier("activeTimer-\(block.title)")
                }
                if all.count > limit {
                    Text("ほか\(all.count - limit)つ").font(.footnote).foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func row(_ block: PlanBlock, now: Date) -> some View {
        HStack(spacing: 8) {
            Circle().fill(app.labels.label(for: block).tint.color).frame(width: 8, height: 8)
            Text(block.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            if block.isPaused { Text("一時停止中").font(.caption).foregroundStyle(Palette.secondary).fixedSize() }
            Spacer(minLength: 0)
            Text(Fmt.elapsed(block.actualDuration(at: now))).font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(block.over(at: now) > 0 ? Palette.over : .primary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
        }
        .frame(minHeight: 36)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
