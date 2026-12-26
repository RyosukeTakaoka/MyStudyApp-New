import SwiftUI

/// ふりかえり。日・週・月を切りかえる。
struct ReviewView: View {
    var body: some View {
        AdaptiveSplit { ReviewMain() } side: { SidePanel() }
    }
}

private struct ReviewMain: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: 12) {
            Text("ふりかえり").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
            Picker("期間", selection: $app.reviewMode) {
                Text("日").tag(ReviewMode.day)
                Text("週").tag(ReviewMode.week)
                Text("月").tag(ReviewMode.month)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            switch app.reviewMode {
            case .day: DayReview()
            case .week: WeekReview()
            case .month: MonthReview()
            }
        }
        .padding(.top, 8)
    }
}

/// 期間の名前と、前・次のボタン
struct ReviewHeader: View {
    let title: String
    let unit: String
    let canGoNext: Bool
    let onMove: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.headline.monospacedDigit())
            Spacer()
            IconButton(symbol: "chevron.left", label: "前の\(unit)") { onMove(-1) }
            IconButton(symbol: "chevron.right", label: "次の\(unit)") { onMove(1) }
                .disabled(!canGoNext).opacity(canGoNext ? 1 : 0.3)
        }
    }
}

// MARK: - 日

private struct DayReview: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let today = Cal.startOfDay(AppClock.now)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ReviewHeader(title: Fmt.dayWithWeekday(app.reviewDay), unit: "日", canGoNext: app.reviewDay < today) {
                    app.reviewDay = Cal.adding(days: $0, to: app.reviewDay)
                }
                DaySummaryView(day: app.reviewDay)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }
}

/// 1日ぶんのまとめ。「ふりかえり」の日と、まとめのシートで同じものを使う。
struct DaySummaryView: View {
    let day: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = AppClock.now
            let blocks = app.store.blocks(on: day)
            let stats = app.store.stats(blocks, now: now)
            VStack(alignment: .leading, spacing: 24) {
                if let percent = stats.percent {
                    Text("予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) を\n\(Cal.isSameDay(day, now) ? "ここまでに" : "実際に")できました")
                        .font(.title2.bold().monospacedDigit())
                    HStack(alignment: .top, spacing: 12) {
                        FigureCard(title: "予定", value: Fmt.duration(stats.planned))
                        FigureCard(title: "実際", value: Fmt.duration(stats.actual))
                        FigureCard(title: "のびた", value: stats.over >= 60 ? Fmt.over(stats.over) : "なし",
                                   color: stats.over >= 60 ? Palette.over : .primary)
                    }
                } else {
                    Text(blocks.isEmpty ? "この日の予定はありません" : "記録はまだありません").font(.title2.bold())
                }
                if !blocks.isEmpty { list(blocks) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func list(_ blocks: [PlanBlock]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Fmt.time(block.start)).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                        .frame(width: 48, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(block.title).font(.body)
                        if let remark = block.remark {
                            Text(remark).font(.footnote).foregroundStyle(Palette.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if block.isDone {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.actual).accessibilityLabel("できた")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 48)
                .overlay(alignment: .bottom) { if index < blocks.count - 1 { Palette.line.frame(height: 1) } }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

/// 小さい数字のカード
struct FigureCard: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.footnote).foregroundStyle(Palette.secondary)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .card()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 1日のまとめのシート

struct SummarySheet: View {
    let target: SummaryTarget
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Fmt.dayWithWeekday(target.day)).font(.subheadline).foregroundStyle(Palette.secondary)
                    Text(target.isMorning ? "きのうのまとめ" : "1日のまとめ").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                DaySummaryView(day: target.day)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            Button(target.isMorning ? "今日をはじめる" : "とじる") { dismiss() }
                .buttonStyle(PillButtonStyle())
                .frame(maxWidth: 520)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(Palette.background)
        }
        .background(Palette.background)
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 月

private struct MonthReview: View {
    @Environment(AppModel.self) private var app
    /// 0 が今月、-1 が先月
    @State private var offset = 0

    var body: some View {
        let now = AppClock.now
        let month = Cal.adding(months: offset, to: Cal.monthStart(now))
        let next = Cal.adding(months: 1, to: month)
        let blocks = app.store.blocks(from: month, to: next)
        let total = app.store.stats(blocks, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ReviewHeader(title: "\(Fmt.year(month))\(Fmt.month(month))", unit: "月", canGoNext: offset < 0) { offset += $0 }
                if let percent = total.percent {
                    Text("\(offset == 0 ? "今月" : "この月")は予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) を\n実際にできて\(offset == 0 ? "います" : "ました")")
                        .font(.title2.bold().monospacedDigit())
                    weeks(blocks, month: month, next: next, now: now)
                } else {
                    Text("この月の記録はまだありません").font(.title2.bold())
                }
                ItemTotalsList(blocks: blocks, now: now)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    /// 週ごとの割合。月をまたぐ週は、この月の分だけを数える。
    private func weeks(_ blocks: [PlanBlock], month: Date, next: Date, now: Date) -> some View {
        let byWeek = Dictionary(grouping: blocks) { Cal.mondayWeekStart($0.day) }
        let rows = byWeek.keys.sorted().compactMap { start in
            app.store.stats(byWeek[start] ?? [], now: now).percent.map { (start: start, percent: $0) }
        }
        return VStack(spacing: 16) {
            ForEach(rows, id: \.start) { row in
                let first = max(row.start, month)
                let last = min(Cal.adding(days: 6, to: row.start), Cal.adding(days: -1, to: next))
                VStack(spacing: 8) {
                    HStack {
                        Text("\(Fmt.day(first))〜\(Fmt.day(last))").font(.subheadline)
                        Spacer()
                        Text("\(row.percent)%").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.actualText)
                    }
                    .monospacedDigit()
                    ProgressView(value: Double(row.percent), total: 100).tint(Palette.actual)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .card()
    }
}

// MARK: - 項目ごと（週と月で使う）

struct ItemTotalsList: View {
    let blocks: [PlanBlock]
    let now: Date
    @Environment(AppModel.self) private var app

    private struct Item: Identifiable {
        let id: String
        let stats: PlanStats
    }

    var body: some View {
        let items = Dictionary(grouping: blocks, by: \.title)
            .map { Item(id: $0.key, stats: app.store.stats($0.value, now: now)) }
            .filter { $0.stats.planned > 0 }
            .sorted { ($0.stats.planned, $1.id) > ($1.stats.planned, $0.id) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("項目ごと（実際 / 予定）").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                    .padding(.leading, 4)
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        HStack(spacing: 12) {
                            Text(item.id).font(.body).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(actualText(item.stats)) / \(Fmt.duration(item.stats.planned))")
                                .font(.footnote).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.8)
                            Text("\(item.stats.percent ?? 0)%")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.actualText)
                                .frame(width: 48, alignment: .trailing)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .overlay(alignment: .bottom) { if item.id != items.last?.id { Palette.line.frame(height: 1) } }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
            }
        }
    }

    /// 丸いチェックだけで終わりにした予定は、かかった時間がわからない
    private func actualText(_ stats: PlanStats) -> String {
        stats.actual == 0 && stats.achieved > 0 ? "記録なし" : Fmt.duration(stats.actual)
    }
}
