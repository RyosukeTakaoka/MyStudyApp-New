import SwiftUI
import WidgetKit

@main
struct PlanShiftLiveBundle: WidgetBundle {
    var body: some Widget {
        // 入れ方は README の「ウィジェット」
        #if WIDGETS
        DayEndWidget()
        NowWidget()
        TodayWidget()
        TimersWidget()
        WeekWidget()
        WeekTasksWidget()
        #endif
        TimerLiveActivity()
    }
}

#if WIDGETS

struct BoardEntry: TimelineEntry {
    let date: Date
    /// まだ一度もアプリを開いていない時は nil
    let data: WidgetData?
}

/// 6つのウィジェットで同じ中身を使う。アプリが書いた予定から、時刻ごとの見た目を先に作っておく。
struct BoardProvider: TimelineProvider {
    func placeholder(in context: Context) -> BoardEntry { BoardEntry(date: .now, data: .sample(now: .now)) }

    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        completion(BoardEntry(date: .now, data: context.isPreview ? .sample(now: .now) : .read()?.fresh(at: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        let now = Date.now
        let data = WidgetData.read()
        let times = data?.changeTimes(from: now) ?? []
        completion(Timeline(entries: ([now] + times).map { BoardEntry(date: $0, data: data?.fresh(at: $0)) }, policy: .atEnd))
    }
}

private func configuration(_ kind: String, _ name: String, _ text: String, _ families: [WidgetFamily],
                           @ViewBuilder content: @escaping (WidgetData, Date, WidgetFamily) -> some View) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BoardProvider()) { entry in
        BoardFrame(entry: entry, content: content)
    }
    .configurationDisplayName(name)
    .description(text)
    .supportedFamilies(families)
}

private struct BoardFrame<Content: View>: View {
    let entry: BoardEntry
    @ViewBuilder let content: (WidgetData, Date, WidgetFamily) -> Content
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let data = entry.data { content(data, entry.date, family) } else { Text("アプリをひらくと、予定が出ます").font(.footnote) }
        }
        .environment(\.locale, Locale(identifier: "ja_JP"))
        // 大きさの決まった枠なので、文字を大きくしている人でも、はみ出さない所までにする
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .containerBackground(Palette.card, for: .widget)
    }
}

struct DayEndWidget: Widget {
    var body: some WidgetConfiguration {
        configuration("DayEnd", "今日の終わり", "このままなら何時に終わるかを出します。",
                      [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]) { DayEndView(data: $0, now: $1, family: $2) }
    }
}

struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        configuration("Now", "いま", "いまの予定と、つぎの予定を出します。", [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline]) { NowView(data: $0, now: $1, family: $2) }
    }
}

struct TodayWidget: Widget {
    private var families: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemMedium, .systemLarge, .systemExtraLarge]
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        #endif
        return families
    }

    var body: some WidgetConfiguration {
        configuration("Today", "今日の予定", "今日の予定をならべます。丸を押すと、できたことにできます。", families) { TodayBoardView(data: $0, now: $1, size: .init($2)) }
    }
}

struct TimersWidget: Widget {
    var body: some WidgetConfiguration {
        configuration("Timers", "タイマー", "動いているタイマーを出します。ここから始めたり、止めたりできます。", [.systemSmall, .systemMedium, .systemLarge]) { TimersView(data: $0, now: $1, family: $2) }
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        configuration("Week", "今週の予定と実際", "予定した時間と、実際に集中した時間をくらべます。", [.systemMedium, .systemLarge]) { data, now, _ in WeekBarsView(data: data, now: now) }
    }
}

struct WeekTasksWidget: Widget {
    var body: some WidgetConfiguration {
        configuration("WeekTasks", "今週のタスク", "今週やると決めた回数と、できた回数を出します。", [.systemSmall, .systemMedium, .systemLarge]) { data, _, family in WeekTasksView(data: data, family: family) }
    }
}
#endif
