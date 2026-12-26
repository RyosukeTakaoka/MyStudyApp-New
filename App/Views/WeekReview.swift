import SwiftUI

private struct DayTotals: Identifiable {
    let id: Date
    let stats: PlanStats
    /// まだ来ていない予定もふくめた、その日の予定の合計
    let planned: TimeInterval
    let blocks: [PlanBlock]
}

struct WeekReview: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 が今週、-1 が先週
    @State private var offset = 0
    @State private var isGrown = true
    /// 古い棒が出ていく向き（0 なら動いていない）
    @State private var leaving: CGFloat = 0
    @State private var isMoving = false
    /// 棒を押してえらんだ日
    @State private var picked: Date?

    private let chartHeight: CGFloat = 200

    var body: some View {
        let now = AppClock.now
        let start = Cal.adding(days: offset * 7, to: Cal.mondayWeekStart(now))
        let blocks = app.store.blocks(from: start, to: Cal.adding(days: 7, to: start))
        let total = app.store.stats(blocks, now: now)
        let days = days(blocks, start: start, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ReviewHeader(title: "\(Fmt.day(start))〜\(Fmt.day(Cal.adding(days: 6, to: start)))", unit: "週",
                             canGoNext: offset < 0) { change(by: $0) }
                VStack(alignment: .leading, spacing: 12) {
                    sentence(total)
                    if let text = overText(days) { LateChip(text: text) }
                }
                chart(days)
                if let day = days.first(where: { $0.id == picked }) {
                    WeekDayCard(day: day.id, blocks: day.blocks, planned: day.planned, now: now) { picked = nil }
                        .id(day.id)
                        .transition(.opacity)
                }
                rows(days, total: total)
                LabelTotals(blocks: blocks, now: now)
                ItemTotalsList(blocks: blocks, now: now)
                if total.planned > 0 {
                    ShareLink(item: consultation(blocks, start: start, total: total, now: now)) {
                        Label("AIに来週の計画を相談する", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PillButtonStyle(isQuiet: true))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func sentence(_ total: PlanStats) -> some View {
        let isThisWeek = offset == 0
        if let percent = total.percent {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(isThisWeek ? "今週は予定の" : "この週は予定の")
                    RollingText(text: "\(percent)%", size: 22, height: 28).foregroundStyle(Palette.actualText)
                    Text("を")
                }
                Text(isThisWeek ? "実際にできています" : "実際にできました")
            }
            .font(.title2.bold())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(isThisWeek ? "今週" : "この週")は予定の\(percent)%を実際にできて\(isThisWeek ? "います" : "ました")")
        } else {
            Text("この週の記録はまだありません").font(.title2.bold())
        }
    }

    /// いちばんのびた日。15分より短ければ出さない。
    private func overText(_ days: [DayTotals]) -> String? {
        let late = days.filter { $0.stats.over >= 15 * 60 }
        guard let worst = late.max(by: { $0.stats.over < $1.stats.over }) else { return nil }
        let name = "\(Fmt.shortWeekday(worst.id))曜"
        return late.count == 1 ? "\(name)だけ \(Fmt.over(worst.stats.over))のびた" : "いちばんのびたのは\(name) \(Fmt.over(worst.stats.over))"
    }

    private func rows(_ days: [DayTotals], total: PlanStats) -> some View {
        let planned = days.reduce(0) { $0 + $1.planned }
        let actual = days.reduce(0) { $0 + app.focusTime(on: $1.id) }
        return VStack(spacing: 16) {
            row(offset == 0 ? "今週の予定" : "この週の予定", planned)
            row(offset == 0 ? "ここまでの実際" : "実際", actual)
            if offset == 0, total.planned > 0, planned > total.planned {
                // これからの予定も、ここまでと同じ割合でできるとして数える
                row("このペースなら、今週は", actual + (planned - total.planned) * total.achieved / total.planned)
            }
        }
        .padding(16)
        .card()
    }

    private func row(_ title: String, _ time: TimeInterval) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text(Fmt.duration(time)).font(.subheadline.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: 6 棒グラフ

    private func chart(_ days: [DayTotals]) -> some View {
        let longest = days.map { max($0.planned, $0.stats.actual) }.max() ?? 0
        // 札（+25分）の場所を上に残す
        let scale = longest > 0 ? (chartHeight - 24) / longest : 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    let isPicked = day.id == picked
                    Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { picked = isPicked ? nil : day.id } } label: {
                        VStack(spacing: 8) {
                            bars(day, index: index, scale: scale)
                                .offset(x: leaving * 120)
                                .opacity(leaving == 0 ? 1 : 0)
                                .animation(leaving == 0 || reduceMotion ? nil : .easeIn(duration: 0.25).delay(Double(index) * 0.03), value: leaving)
                            Text(Fmt.shortWeekday(day.id)).font(.caption.weight(Cal.isSameDay(day.id, AppClock.now) || isPicked ? .bold : .regular))
                                .foregroundStyle(Cal.isSameDay(day.id, AppClock.now) ? Palette.over : isPicked ? .primary : Palette.secondary)
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(isPicked ? Palette.fill : .clear, in: .rect(cornerRadius: 10))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(barLabel(day))
                    .accessibilityHint("この日の中身を見る")
                    .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("weekBar-\(index)")
                }
            }
            .sensoryFeedback(.selection, trigger: picked)
            HStack(spacing: 12) {
                ChartKey(title: "予定") { RoundedRectangle(cornerRadius: 3).fill(Palette.plan) }
                ChartKey(title: "実際") { RoundedRectangle(cornerRadius: 3).fill(Palette.actual) }
                ChartKey(title: "のびた分") { RoundedRectangle(cornerRadius: 3).fill(Palette.over) }
                Spacer(minLength: 0)
                Text("棒を押すと中身").lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.caption)
            .foregroundStyle(Palette.secondary)
        }
        .padding(16)
        .card()
        .contentShape(.rect)
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
            guard abs(value.translation.width) > 50, abs(value.translation.width) > abs(value.translation.height) else { return }
            change(by: value.translation.width < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekChart")
    }

    private func bars(_ day: DayTotals, index: Int, scale: Double) -> some View {
        let actual = day.stats.actual * scale
        let over = day.stats.over * scale
        let isOver = day.stats.over >= 60
        return HStack(alignment: .bottom, spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Palette.plan)
                .frame(width: 16, height: day.planned * scale)
            VStack(spacing: 0) {
                Palette.over.frame(height: isOver ? over : 0)
                Palette.actual
            }
            .frame(width: 16, height: actual)
            .clipShape(.rect(cornerRadius: 4))
            .scaleEffect(y: isGrown ? 1 : 0, anchor: .bottom)
            .animation(grow(index), value: isGrown)
        }
        .frame(height: chartHeight, alignment: .bottom)
        .overlay(alignment: .bottom) {
            if isOver {
                Text(Fmt.over(day.stats.over))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.onOver)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Palette.over, in: .rect(cornerRadius: 8))
                    .fixedSize()
                    .scaleEffect(isGrown ? 1 : 0.4)
                    .opacity(isGrown ? 1 : 0)
                    .animation(isGrown && !reduceMotion ? .spring(response: 0.35, dampingFraction: 0.5).delay(0.55 + Double(index) * 0.06) : nil, value: isGrown)
                    .offset(y: -max(actual, day.planned * scale) - 4)
            }
        }
    }

    private func grow(_ index: Int) -> Animation? {
        guard isGrown, !reduceMotion else { return nil }
        return .spring(response: 0.45, dampingFraction: 0.55).delay(Double(index) * 0.06)
    }

    private func change(by step: Int) {
        guard !isMoving, offset + step <= 0 else { return }
        picked = nil
        guard !reduceMotion else {
            offset += step
            return
        }
        isMoving = true
        leaving = step > 0 ? -1 : 1
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            isGrown = false
            leaving = 0
            offset += step
            // 縮んだ形を1回描いてから伸ばす
            try? await Task.sleep(for: .seconds(0.05))
            isGrown = true
            isMoving = false
        }
    }

    private func barLabel(_ day: DayTotals) -> String {
        var text = "\(Fmt.dayWithWeekday(day.id))、予定\(Fmt.duration(day.planned))、実際\(Fmt.duration(day.stats.actual))"
        if day.stats.over >= 60 { text += "、\(Fmt.duration(day.stats.over))のびた" }
        return text
    }

    private func days(_ blocks: [PlanBlock], start: Date, now: Date) -> [DayTotals] {
        let byDay = Dictionary(grouping: blocks, by: \.day)
        return (0..<7).map { index in
            let day = Cal.adding(days: index, to: start)
            let items = byDay[day] ?? []
            return DayTotals(id: day, stats: app.store.stats(items, now: now),
                             planned: app.store.focus(items).reduce(0) { $0 + $1.plannedDuration }, blocks: items)
        }
    }

    /// ふだん使うAIに貼って相談できる文章。アプリからAIへは何も送らない。
    private func consultation(_ blocks: [PlanBlock], start: Date, total: PlanStats, now: Date) -> String {
        let lines = Dictionary(grouping: blocks, by: \.title).sorted { $0.key < $1.key }.compactMap { title, group -> String? in
            let stats = app.store.stats(group, now: now)
            guard stats.planned > 0 else { return nil }
            return "・\(title)：予定 \(Fmt.duration(stats.planned))、実際 \(Fmt.duration(stats.actual))"
        }
        return """
        \(Fmt.day(start))からの1週間のふりかえりです。予定の\(total.percent ?? 0)%を実際にできました。
        \(lines.joined(separator: "\n"))
        この結果をもとに、無理のない来週の計画を一緒に立ててください。
        """
    }
}

/// 棒を押した日の中身
private struct WeekDayCard: View {
    let day: Date
    let blocks: [PlanBlock]
    let planned: TimeInterval
    let now: Date
    let onClose: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let stats = app.store.stats(blocks, now: now)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(Fmt.dayWithWeekday(day)).font(.headline.monospacedDigit())
                Spacer()
                Button("とじる", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .padding(-12)
                    .accessibilityLabel("中身をとじる")
            }
            HStack(alignment: .top, spacing: 0) {
                figure("予定", Fmt.duration(planned))
                figure("実際", Fmt.duration(app.focusTime(on: day, now: now)))
                figure("のびた分", stats.over >= 60 ? Fmt.over(stats.over) : "なし", color: stats.over >= 60 ? Palette.over : .primary)
                figure("できた割合", stats.percent.map { "\($0)%" } ?? "—", color: Palette.actualText)
            }
            if blocks.isEmpty {
                Text("この日の予定はありません").font(.subheadline).foregroundStyle(Palette.secondary)
            } else {
                VStack(spacing: 12) { ForEach(blocks.timed + blocks.tasks) { line($0) } }
            }
            if day <= now, !blocks.isEmpty {
                Button("この日のふりかえりを見る") {
                    app.reviewDay = day
                    app.reviewMode = .day
                }
                .buttonStyle(PillButtonStyle(isQuiet: true))
                .accessibilityIdentifier("openDayReview")
            }
        }
        .padding(16)
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekDetail")
    }

    private func figure(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Palette.secondary)
            Text(value).font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func line(_ block: PlanBlock) -> some View {
        let actual = block.actualDuration(at: now)
        let over = block.over(at: now)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(app.labels.label(for: block).tint.color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("予定 \(block.hasLength ? Fmt.duration(block.plannedDuration) : "なし") → 実際 \(actual >= 60 ? Fmt.duration(actual) : block.isDone ? "記録なし" : "なし")")
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            if over >= 60 { OverChip(text: Fmt.over(over)) }
            if block.isDone { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.actual).accessibilityLabel("できた") }
        }
        .accessibilityElement(children: .combine)
    }
}
