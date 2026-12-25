import SwiftUI

struct WeekView: View {
    var body: some View {
        AdaptiveSplit { WeekMain() } side: { SidePanel() }
    }
}

private struct DayTotals: Identifiable {
    let id: Date
    let stats: PlanStats
    /// まだ来ていない予定もふくめた、その日の予定の合計
    let planned: TimeInterval
}

private struct ItemTotals: Identifiable {
    let id: String
    let stats: PlanStats
}

private struct WeekMain: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 が今週、-1 が先週
    @State private var offset = 0
    @State private var isGrown = true
    /// 古い棒が出ていく向き（0 なら動いていない）
    @State private var leaving: CGFloat = 0
    @State private var isMoving = false

    private let chartHeight: CGFloat = 200

    var body: some View {
        let now = AppClock.now
        let start = Cal.adding(days: offset * 7, to: Cal.mondayWeekStart(now))
        let blocks = app.store.blocks(from: start, to: Cal.adding(days: 7, to: start))
        let total = app.store.stats(blocks, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(start)
                sentence(total)
                chart(days(blocks, start: start, now: now))
                items(blocks, now: now)
                if total.planned > 0 {
                    ShareLink(item: consultation(blocks, start: start, total: total, now: now)) {
                        Label("AIに来週の計画を相談する", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PillButtonStyle(background: Palette.card))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private func header(_ start: Date) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Fmt.day(start))〜\(Fmt.day(Cal.adding(days: 6, to: start)))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.tertiary)
                Text("ふりかえり").font(.largeTitle.bold())
            }
            Spacer()
            IconButton(symbol: "chevron.left", label: "前の週") { change(by: -1) }
            IconButton(symbol: "chevron.right", label: "次の週") { change(by: 1) }
                .disabled(offset == 0).opacity(offset == 0 ? 0.3 : 1)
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

    // MARK: 6 棒グラフ

    private func chart(_ days: [DayTotals]) -> some View {
        let longest = days.map { max($0.planned, $0.stats.actual) }.max() ?? 0
        // 札（+25分）の場所を上に残す
        let scale = longest > 0 ? (chartHeight - 24) / longest : 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 8) {
                        bars(day, index: index, scale: scale)
                            .offset(x: leaving * 120)
                            .opacity(leaving == 0 ? 1 : 0)
                            .animation(leaving == 0 || reduceMotion ? nil : .easeIn(duration: 0.25).delay(Double(index) * 0.03), value: leaving)
                        Text(Fmt.shortWeekday(day.id)).font(.caption)
                            .foregroundStyle(Cal.isSameDay(day.id, AppClock.now) ? .white : Palette.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(barLabel(day))
                }
            }
            HStack(spacing: 16) {
                legend("予定") { RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.planDash, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])) }
                legend("実際") { RoundedRectangle(cornerRadius: 3).fill(Palette.actual) }
                legend("のびた分") { RoundedRectangle(cornerRadius: 3).fill(Palette.over) }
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
        .accessibilityIdentifier("weekChart")
    }

    private func bars(_ day: DayTotals, index: Int, scale: Double) -> some View {
        let actual = day.stats.actual * scale
        let over = day.stats.over * scale
        let isOver = day.stats.over >= 60
        return HStack(alignment: .bottom, spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Palette.planDash, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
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
                    .foregroundStyle(.black)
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

    private func legend(_ title: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: 4) {
            mark().frame(width: 12, height: 12)
            Text(title)
        }
    }

    private func barLabel(_ day: DayTotals) -> String {
        var text = "\(Fmt.dayWithWeekday(day.id))、予定\(Fmt.duration(day.planned))、実際\(Fmt.duration(day.stats.actual))"
        if day.stats.over >= 60 { text += "、\(Fmt.duration(day.stats.over))のびた" }
        return text
    }

    // MARK: 項目ごと

    @ViewBuilder
    private func items(_ blocks: [PlanBlock], now: Date) -> some View {
        let totals = Dictionary(grouping: blocks, by: \.title)
            .map { ItemTotals(id: $0.key, stats: app.store.stats($0.value, now: now)) }
            .filter { $0.stats.planned > 0 }
            .sorted { ($0.stats.planned, $1.id) > ($1.stats.planned, $0.id) }
        if !totals.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("項目ごと（実際 / 予定）").font(.footnote.weight(.semibold)).foregroundStyle(Palette.tertiary)
                    .padding(.leading, 4)
                VStack(spacing: 0) {
                    ForEach(totals) { item in
                        HStack(spacing: 12) {
                            Text(item.id).font(.body).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(Fmt.duration(item.stats.actual)) / \(Fmt.duration(item.stats.planned))")
                                .font(.footnote).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.8)
                            Text("\(item.stats.percent ?? 0)%")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.actualText)
                                .frame(width: 48, alignment: .trailing)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .overlay(alignment: .bottom) { if item.id != totals.last?.id { Palette.line.frame(height: 1) } }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
            }
        }
    }

    private func days(_ blocks: [PlanBlock], start: Date, now: Date) -> [DayTotals] {
        let byDay = Dictionary(grouping: blocks, by: \.day)
        return (0..<7).map { index in
            let day = Cal.adding(days: index, to: start)
            let items = byDay[day] ?? []
            return DayTotals(id: day, stats: app.store.stats(items, now: now),
                             planned: items.reduce(0) { $0 + $1.plannedDuration })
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
