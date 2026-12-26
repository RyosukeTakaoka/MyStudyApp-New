import EventKit
import SwiftUI

/// ふりかえり。日・週・タスク・月を切りかえる。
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
                Text("タスク").tag(ReviewMode.task)
                Text("月").tag(ReviewMode.month)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            switch app.reviewMode {
            case .day: DayReview()
            case .week: WeekReview()
            case .task: TaskReview()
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
                ReviewHeader(title: Fmt.dayWithWeekday(app.reviewDay) + (app.reviewDay == today ? "・今日" : ""), unit: "日", canGoNext: app.reviewDay < today) {
                    app.reviewDay = Cal.adding(days: $0, to: app.reviewDay)
                }
                DaySummaryView(day: app.reviewDay, isFull: true)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }
}

/// 1日ぶんのまとめ。「ふりかえり」の日と、まとめのシートで同じものを使う。
struct DaySummaryView: View {
    let day: Date
    /// 24時間の円と、記録の一覧も出す
    var isFull = false
    @Environment(AppModel.self) private var app
    @State private var editor: EditorTarget?
    @State private var events: [CalendarEvent] = []

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = AppClock.now
            let blocks = app.store.blocks(on: day)
            let stats = app.store.stats(blocks, now: now)
            VStack(alignment: .leading, spacing: 24) {
                if let percent = stats.percent {
                    Text("予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) を\n\(Cal.isSameDay(day, now) ? "ここまでに" : "実際に")できました")
                        .font(.title2.bold().monospacedDigit())
                } else {
                    Text(blocks.isEmpty ? "この日の予定はありません" : "記録はまだありません").font(.title2.bold())
                }
                if stats.planned > 0 || stats.actual > 0 { figures(blocks, stats: stats, now: now) }
                LabelTotals(blocks: blocks, now: now)
                if isFull, !blocks.isEmpty { DayRing(day: day, blocks: blocks) }
                if !blocks.isEmpty { list(blocks.timed + blocks.tasks) }
                if isFull { CalendarEventsCard(events: events) }
                NoteCard(day: day).id(day)
                if isFull { SessionList(blocks: blocks, now: now) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $editor) { BlockEditor(target: $0) }
        .onAppear(perform: readCalendar)
        .onChange(of: day) { readCalendar() }
        .onChange(of: app.settings.calendarPlace) { readCalendar() }
        .onChange(of: app.settings.calendarOn) { readCalendar() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in readCalendar() }
    }

    private func readCalendar() {
        events = isFull ? app.calendarEvents(from: day, to: Cal.adding(days: 1, to: day)).compactMap { $0.part(on: day) } : []
    }

    private func figures(_ blocks: [PlanBlock], stats: PlanStats, now: Date) -> some View {
        let focus = app.store.focus(blocks)
        let sessions = blocks.flatMap(\.sessions).map { ($0.start, $0.end ?? now) }
        // 丸いチェックだけで終わりにした予定は、いつやったかわからないので数えない
        let idle = IdleMath.idle(plans: focus.timed.filter { !($0.isDone && $0.sessions.isEmpty) }.map { ($0.start, $0.end) }, sessions: sessions, until: now)
        return VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                FigureCard(title: "ここまでの予定", value: Fmt.duration(stats.planned))
                FigureCard(title: "集中した時間", value: Fmt.duration(app.focusTime(on: day, now: now)))
            }
            HStack(alignment: .top, spacing: 12) {
                FigureCard(title: "のびた", value: stats.over >= 60 ? Fmt.over(stats.over) : "なし",
                           color: stats.over >= 60 ? Palette.over : .primary)
                FigureCard(title: "予定の中で止まっていた", value: idle >= 60 ? Fmt.duration(idle) : "なし")
            }
        }
    }

    private func list(_ blocks: [PlanBlock]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                Button { editor = .existing(block) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(block.isTimeless ? "—" : Fmt.time(block.start)).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                            .frame(width: 48, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(block.title).font(.body).multilineTextAlignment(.leading)
                            HStack(spacing: 8) {
                                LabelTag(label: app.labels.label(for: block))
                                if let remark = block.remark {
                                    Text(remark).font(.footnote).foregroundStyle(Palette.secondary)
                                }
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
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { if index < blocks.count - 1 { Palette.line.frame(height: 1) } }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

/// iPhoneのカレンダーの予定。設定で「ふりかえりに出す」をえらんだ時だけ、見るだけで出す。
private struct CalendarEventsCard: View {
    let events: [CalendarEvent]

    var body: some View {
        Group {
            if !events.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("カレンダーの予定").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(event.isAllDay ? "終日" : Fmt.range(event.start, event.end))
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                                    .frame(width: 104, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title).font(.body)
                                    if !event.calendar.isEmpty { Text(event.calendar).font(.footnote).foregroundStyle(Palette.secondary) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .overlay(alignment: .bottom) { if index < events.count - 1 { Palette.line.frame(height: 1).padding(.horizontal, 16) } }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .card()
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("calendarEvents")
            }
        }
    }
}

/// 今日はどうだったか、のひとことメモ。書き終わったら自動で残る。
private struct NoteCard: View {
    let day: Date
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("ひとことメモ").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                Spacer()
                if isFocused { Button("完了") { isFocused = false }.font(.footnote.weight(.semibold)) }
            }
            TextField("この日はどうでしたか？", text: $text, axis: .vertical)
                .lineLimit(2...6)
                .focused($isFocused)
                .accessibilityIdentifier("dayNote")
        }
        .padding(16)
        .card()
        .onAppear { text = app.store.note(on: day) }
        .onChange(of: isFocused) { _, focused in if !focused { save() } }
        .onDisappear(perform: save)
    }

    private func save() {
        guard text != app.store.note(on: day) else { return }
        app.store.setNote(text, on: day)
    }
}

/// 何時から何時まで何をしたかの一覧。行が多いので、はじめは閉じておく。
private struct SessionList: View {
    let blocks: [PlanBlock]
    let now: Date
    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        let rows = blocks.flatMap { block in block.sessions.map { (block: block, session: $0) } }.sorted { $0.session.start < $1.session.start }
        if !rows.isEmpty {
            DisclosureGroup(isExpanded: $isOpen) {
                VStack(spacing: 12) {
                    ForEach(rows, id: \.session.id) { row in
                        let end = row.session.end ?? now
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(app.labels.label(for: row.block).tint.color).frame(width: 8, height: 8)
                            Text(Fmt.range(row.session.start, end)).font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                            Text(row.block.title).font(.subheadline).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(Fmt.duration(end.timeIntervalSince(row.session.start))).font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 12)
            } label: {
                Text("この日の記録（\(rows.count)件）").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
            }
            .padding(16)
            .card()
        }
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
                            Circle().fill(app.labels.label(for: item.id).tint.color).frame(width: 10, height: 10)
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
