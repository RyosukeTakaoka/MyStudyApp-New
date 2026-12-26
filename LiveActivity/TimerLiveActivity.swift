import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PlanShiftLiveBundle: WidgetBundle {
    var body: some Widget { TimerLiveActivity() }
}

/// 8 ロック画面：秒が進み、予定の時刻が来ると「つぎは…」に入れかわる。
/// ホーム画面のウィジェットを足す時は、上の WidgetBundle に並べる。
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            LockScreenView(state: context.state, isPastEnd: context.isStale)
                .activityBackgroundTint(Color(uiColor: UIColor(hex: 0x1C1C1E)).opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let view = StateView(state: context.state, isPastEnd: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LogoMark(isSmall: true).frame(width: 28, height: 28).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    view.titles.frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    view.clock(font: .title2.bold()).frame(maxWidth: 88, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) { view.progress }
            } compactLeading: {
                view.ring
            } compactTrailing: {
                view.clock(font: .subheadline.weight(.semibold)).frame(maxWidth: 52)
            } minimal: {
                view.ring
            }
            .keylineTint(Palette.actual)
        }
    }
}

private struct LockScreenView: View {
    let state: TimerActivityAttributes.ContentState
    let isPastEnd: Bool

    var body: some View {
        let view = StateView(state: state, isPastEnd: isPastEnd)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                LogoMark(isSmall: true).frame(width: 28, height: 28)
                view.titles
                Spacer(minLength: 0)
                view.clock(font: .title2.bold()).frame(maxWidth: 104, alignment: .trailing)
            }
            .frame(minHeight: 44)
            .id(isPastEnd || state.isFinished)
            .transition(.push(from: .bottom))
            view.progress
        }
        .padding(16)
        .foregroundStyle(.white)
        // ロック画面の札は、いつも黒い地に出す
        .environment(\.colorScheme, .dark)
    }
}

/// 計っている間・一時停止・予定の時刻を過ぎた・おわった、の4つの出し分け
private struct StateView {
    let state: TimerActivityAttributes.ContentState
    let isPastEnd: Bool

    private var isPaused: Bool { state.pausedRemaining != nil }
    private var isOpenEnded: Bool { state.isOpenEnded == true }
    private var showsNext: Bool { state.isFinished || isPastEnd }
    private var isOver: Bool { !state.isFinished && (isPastEnd || (state.pausedRemaining ?? 0) < 0) }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ja_JP")))
    }

    var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsNext {
                Text(state.nextTitle.map { "つぎは \($0)" } ?? "今日の予定はおわりです").font(.headline).lineLimit(1)
                Text(state.nextStartsAt.map { "\(time($0)) から" } ?? "おつかれさまでした")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
            } else {
                Text(state.title).font(.headline).lineLimit(1)
                Text(isPaused ? "一時停止中" : isOpenEnded ? "計っています" : "\(time(state.endsAt)) まで")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
        }
    }

    @ViewBuilder
    func clock(font: Font) -> some View {
        Group {
            if state.isFinished {
                Text("できた").foregroundStyle(Palette.actualBright)
            } else if let paused = state.pausedRemaining {
                Text(elapsed: state.endsAt.timeIntervalSince(state.startsAt) - paused).foregroundStyle(isOver ? Palette.over : Palette.actualText)
            } else {
                // はじめてからの経過時間を数え上げる。予定の時刻をすぎても、そのまま続ける
                Text(timerInterval: state.startsAt...state.endsAt.addingTimeInterval(24 * 3600), countsDown: false)
                    .foregroundStyle(isOver ? Palette.over : Palette.actualText)
            }
        }
        .font(font.monospacedDigit())
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    @ViewBuilder
    var progress: some View {
        if !isOpenEnded || state.isFinished {
            VStack(spacing: 6) {
                bar.progressViewStyle(.linear).tint(isOver ? Palette.over : Palette.actual).labelsHidden()
                HStack {
                    Text(time(state.startsAt))
                    Spacer()
                    if !isOpenEnded { Text(time(state.endsAt)) }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.secondary)
            }
        }
    }

    @ViewBuilder
    private var bar: some View {
        if showsNext {
            ProgressView(value: 1)
        } else if let paused = state.pausedRemaining {
            ProgressView(value: elapsedFraction(remaining: paused))
        } else {
            ProgressView(timerInterval: state.startsAt...max(state.endsAt, state.startsAt), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
        }
    }

    @ViewBuilder
    var ring: some View {
        Group {
            if showsNext {
                Image(systemName: state.isFinished ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            } else if let paused = state.pausedRemaining {
                ProgressView(value: elapsedFraction(remaining: paused))
            } else {
                ProgressView(timerInterval: state.startsAt...max(state.endsAt, state.startsAt), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            }
        }
        .progressViewStyle(.circular)
        .tint(isOver ? Palette.over : Palette.actualBright)
        .foregroundStyle(isOver ? Palette.over : Palette.actualBright)
        .frame(width: 20, height: 20)
    }

    private func elapsedFraction(remaining: TimeInterval) -> Double {
        let total = max(1, state.endsAt.timeIntervalSince(state.startsAt))
        return min(1, max(0, 1 - remaining / total))
    }
}

private extension Text {
    init(elapsed seconds: TimeInterval) {
        let total = Int(max(0, seconds))
        let text = total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%02d:%02d", total / 60, total % 60)
        self.init(verbatim: text)
    }
}
