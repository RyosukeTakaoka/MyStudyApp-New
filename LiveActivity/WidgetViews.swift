#if DEBUG || WIDGETS
import AppIntents
import SwiftUI
import WidgetKit

// ホーム画面とロック画面のウィジェットの見た目。
// 開発中は、アプリの中（-demo -screen widgets）でも同じものを出して確かめる。

extension WidgetData {
    /// この先、見た目が変わる時刻
    func changeTimes(from now: Date) -> [Date] {
        let limit = now.addingTimeInterval(24 * 3600)
        var times = Set(plans.filter { !$0.isTimeless }.flatMap { [$0.start, $0.end] } + [Cal.adding(days: 1, to: Cal.startOfDay(now))])
        // おくれている間は、終わる時刻も少しずつのびる
        for step in 1...18 { times.insert(now.addingTimeInterval(Double(step) * 600)) }
        for plan in active where plan.runningSince != nil && plan.hasLength { times.insert(now.addingTimeInterval(plan.remaining(at: now))) }
        return times.filter { $0 > now && $0 < limit }.sorted()
    }

    /// ウィジェットをえらぶ画面に出す見本
    static func sample(now: Date) -> WidgetData {
        let day = Cal.startOfDay(now)
        func plan(_ title: String, _ tint: LabelTint, _ from: Int, _ to: Int, done: Bool = false, since: Date? = nil) -> Plan {
            Plan(id: UUID(stable: title), title: title, tint: tint, start: Cal.time(from, on: day), end: Cal.time(to, on: day), isTimeless: false, isDone: done,
                 isPending: !done && since == nil, isFocus: true, isNight: false, counted: 0, runningSince: since, isActive: since != nil)
        }
        let minute = Cal.minutes(of: now)
        let monday = Cal.mondayWeekStart(now)
        return WidgetData(
            plans: [plan("朝の企画書", .purple, minute - 150, minute - 90, done: true), plan("資料づくり", .purple, minute - 20, minute + 40, since: now.addingTimeInterval(-1100)),
                    plan("英語の勉強", .blue, minute + 60, minute + 120), plan("ジム", .green, minute + 150, minute + 210)],
            goalMinutes: 23 * 60,
            week: (0..<7).map { Day(day: Cal.adding(days: $0, to: monday), planned: [4, 5, 4.5, 6, 4, 3, 2][$0] * 3600, actual: [3.5, 4.5, 4.8, 5, 3, 1, 0][$0] * 3600, over: $0 == 2 ? 1800 : 0) },
            weekPercent: 86,
            weekTasks: [WeekTask(id: UUID(stable: "a"), title: "英単語", tint: .blue, count: 7, done: 4), WeekTask(id: UUID(stable: "b"), title: "ジム", tint: .green, count: 3, done: 1)]
        )
    }
}

// MARK: - 部品

private struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.7) }
}

private struct Dot: View {
    let tint: LabelTint
    var body: some View { Circle().fill(tint.color).frame(width: 8, height: 8) }
}

/// 数え上げる時間。止まっている時は、止まった所の数字を出す。
private struct Elapsed: View {
    let plan: WidgetData.Plan
    let now: Date

    var body: some View {
        Group {
            if plan.runningSince != nil {
                let start = now.addingTimeInterval(-plan.elapsed(at: now))
                Text(timerInterval: start...start.addingTimeInterval(24 * 3600), countsDown: false)
            } else {
                Text(Fmt.elapsed(plan.elapsed(at: now)))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(plan.hasLength && plan.remaining(at: now) < 0 ? Palette.over : plan.isPaused ? Palette.secondary : .primary)
    }
}

/// ボタンの地の色。ホーム画面の色を1色にそろえている時は、文字が埋もれないように薄くする。
private struct ButtonShape: ViewModifier {
    let isMain: Bool
    @Environment(\.widgetRenderingMode) private var mode

    func body(content: Content) -> some View {
        let isFullColor = mode == .fullColor
        content.foregroundStyle(isMain && isFullColor ? .white : .primary)
            .background((isMain ? Palette.actual : Palette.fill).opacity(isFullColor ? 1 : 0.25), in: .capsule)
    }
}

/// 丸いチェック。押すと、アプリを開かずに「できた」にする。
private struct CheckButton: View {
    let plan: WidgetData.Plan

    var body: some View {
        Button(intent: TimerCommandIntent(plan.isDone ? .undo : .complete, plan.id.uuidString)) {
            Image(systemName: plan.isDone ? "checkmark.circle.fill" : "circle").font(.title3)
                .foregroundStyle(plan.isDone ? Palette.actual : Palette.planDash)
                .frame(width: 32, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.title)を\(plan.isDone ? "まだにもどす" : "終わりにする")")
    }
}

private struct PlanLine: View {
    let plan: WidgetData.Plan
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Text(plan.isTimeless ? "—" : Fmt.time(plan.start)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                .lineLimit(1).minimumScaleFactor(0.8).frame(width: 38, alignment: .leading)
            Capsule().fill(plan.tint.color).frame(width: 3, height: 18)
            Text(plan.title).font(.subheadline.weight(plan.isActive || (plan.start <= now && now < plan.end && !plan.isDone) ? .semibold : .regular))
                .strikethrough(plan.isDone).foregroundStyle(plan.isDone ? Palette.secondary : .primary).lineLimit(1)
            Spacer(minLength: 0)
            if plan.isActive { Elapsed(plan: plan, now: now).font(.caption.weight(.semibold)).multilineTextAlignment(.trailing).frame(maxWidth: 56, alignment: .trailing) }
            CheckButton(plan: plan)
        }
    }
}

/// 終わる時刻の大きい数字
private struct EndTime: View {
    let data: WidgetData
    let now: Date
    var size: CGFloat = 40

    var body: some View {
        if let end = data.dayEnd(at: now) {
            let late = end.timeIntervalSince(Cal.time(data.goalMinutes + (data.goalMinutes < 300 ? 1440 : 0), on: now))
            VStack(alignment: .leading, spacing: 2) {
                Caption("今日の終わり")
                Text(Fmt.time(end)).font(.system(size: size, weight: .bold).monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
                Text(end <= now ? "に終わりました" : "に終わります").font(.footnote.weight(.semibold))
                if late >= 60 {
                    // せまい時は、短い書き方にする
                    ViewThatFits(in: .horizontal) {
                        Text("目標より\(Fmt.duration(late))おそい")
                        Text("目標+\(Fmt.duration(late))").minimumScaleFactor(0.7)
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(Palette.over).lineLimit(1)
                } else if end > now {
                    Text("あと\(Fmt.duration(end.timeIntervalSince(now)))").font(.caption).foregroundStyle(Palette.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Caption("今日の終わり")
                Text("今日の予定は\nまだありません").font(.subheadline.weight(.semibold))
            }
        }
    }
}

// MARK: - 今日の終わり

struct DayEndView: View {
    let data: WidgetData
    let now: Date
    let family: WidgetFamily

    private var fraction: Double {
        let plans = data.timed(on: now).filter { !$0.isNight }
        let total = plans.reduce(0) { $0 + $1.planned }
        return total > 0 ? min(1, plans.filter(\.isDone).reduce(0) { $0 + $1.planned } / total) : 0
    }

    var body: some View {
        let dayEnd = data.dayEnd(at: now)
        let end = dayEnd.map(Fmt.time) ?? "—"
        switch family {
        case .accessoryInline: Text(dayEnd.map { "\(end) \($0 <= now ? "に終わりました" : "に終わります")" } ?? "予定はありません")
        case .accessoryCircular: Gauge(value: fraction) { Text("終わり") } currentValueLabel: { Text(end).font(.system(size: 13, weight: .semibold)) }.gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text("今日の終わり").font(.caption)
                if dayEnd == nil { Text("予定はありません").font(.headline) } else { Text(end).font(.title2.bold().monospacedDigit()) }
                if let next = data.next(after: now) { Text("つぎ \(Fmt.time(next.start)) \(next.title)").font(.caption).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                EndTime(data: data, now: now, size: 44)
                if dayEnd != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Caption("できた分")
                        ProgressView(value: fraction).tint(Palette.actual)
                        ForEach(data.timed(on: now).filter { !$0.isDone && $0.end > now }.prefix(2)) { plan in
                            HStack(spacing: 6) {
                                Dot(tint: plan.tint)
                                Text(plan.title).font(.footnote).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(Fmt.time(plan.start)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        default:
            EndTime(data: data, now: now).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - いま

struct NowView: View {
    let data: WidgetData
    let now: Date
    let family: WidgetFamily

    var body: some View {
        // タイマーが動いていれば、時刻より、そちらを「いま」とみる
        let current = data.active.first ?? data.current(at: now)
        let next = data.next(after: now).flatMap { $0.id == current?.id ? nil : $0 }
        switch family {
        case .accessoryInline: Text(current.map { "いま \($0.title)" } ?? next.map { "\(Fmt.time($0.start)) \($0.title)" } ?? "予定はありません")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text(current == nil ? "つぎの予定" : "いま").font(.caption)
                Text((current ?? next)?.title ?? "予定はありません").font(.headline).lineLimit(1)
                if let plan = current ?? next {
                    // 時刻を決めていない予定は、計っている時間を出す
                    if plan.isTimeless { Elapsed(plan: plan, now: now).font(.caption) } else { Text(Fmt.range(plan.start, plan.end)).font(.caption.monospacedDigit()) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ViewThatFits(in: .vertical) {
                board(current, next, spacing: 6)
                board(current, next, spacing: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// 小さい機種では、間をつめて入れる
    private func board(_ current: WidgetData.Plan?, _ next: WidgetData.Plan?, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            if let current {
                HStack(spacing: 6) {
                    Dot(tint: current.tint)
                    Caption(current.isActive ? (current.isPaused ? "一時停止中" : "計っています") : "いまの予定")
                }
                Text(current.title).font(.headline).lineLimit(2)
                if current.isActive {
                    Elapsed(plan: current, now: now).font(.title.bold())
                } else {
                    Text("\(Fmt.time(current.end)) まで").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                }
                if !current.isTimeless, !current.isActive { ProgressView(timerInterval: current.start...current.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(current.tint.color) }
            } else {
                Caption("いま")
                Text(next == nil ? "このあとの予定はありません" : "あいています").font(.headline)
            }
            Spacer(minLength: 0)
            if let next {
                Text("つぎ \(Fmt.time(next.start)) \(next.title)").font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 今日の予定

struct TodayBoardView: View {
    enum Size {
        case medium, large, wide, tall
        init(_ family: WidgetFamily) {
            switch family {
            case .systemMedium: self = .medium
            case .systemLarge: self = .large
            case .systemExtraLarge: self = .wide
            // iPadの縦長の特大（iOS 27から）
            default: self = .tall
            }
        }
    }

    let data: WidgetData
    let now: Date
    let size: Size

    var body: some View {
        switch size {
        case .medium: list(limit: 4)
        case .large:
            VStack(alignment: .leading, spacing: 10) {
                header
                list(limit: 10)
            }
        case .wide:
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    EndTime(data: data, now: now, size: 56)
                    Spacer(minLength: 0)
                    WeekBarsView(data: data, now: now).frame(maxHeight: 150)
                }
                .frame(maxWidth: 280, maxHeight: .infinity, alignment: .topLeading)
                list(limit: 11)
            }
        case .tall:
            VStack(alignment: .leading, spacing: 16) {
                EndTime(data: data, now: now, size: 56)
                list(limit: 15)
                WeekBarsView(data: data, now: now).frame(maxHeight: 170)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Fmt.dayWithWeekday(now)).font(.headline)
            Spacer()
            if let end = data.dayEnd(at: now) {
                Text("\(Text(Fmt.time(end)).bold()) に終わり").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
        }
    }

    /// 枠の高さは機種でちがうので、入る数まで減らす。
    private func list(limit: Int) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach(0..<(size == .medium ? 4 : 6), id: \.self) { rows(limit - $0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == .medium ? .leading : .topLeading)
    }

    /// 入りきらない時は、終わった予定から先にはぶく
    private func rows(_ limit: Int) -> some View {
        let all = data.timed(on: now) + data.plans(on: now).filter(\.isTimeless)
        let open = all.filter { !$0.isDone }
        let shownDone = max(0, limit - open.count)
        let done = Set(all.filter(\.isDone).suffix(shownDone).map(\.id))
        let shown = all.filter { !$0.isDone || done.contains($0.id) }.prefix(limit)
        return VStack(alignment: .leading, spacing: 4) {
            // 特大は「今日の終わり」の所にも「まだありません」と出るので、ちがう言葉にする
            if all.isEmpty { Text(size == .wide || size == .tall ? "予定を入れると、ここにならびます" : "今日の予定はまだありません").font(.subheadline).foregroundStyle(Palette.secondary) }
            ForEach(shown) { PlanLine(plan: $0, now: now) }
            if size != .medium, open.count > limit { Caption("ほか\(open.count - limit)件").padding(.leading, 46) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - タイマー

struct TimersView: View {
    let data: WidgetData
    let now: Date
    let family: WidgetFamily

    var body: some View {
        ViewThatFits(in: .vertical) {
            board(isTight: false)
            board(isTight: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 小さい機種では、間をつめて入れる
    private func board(isTight: Bool) -> some View {
        let active = data.active
        return VStack(alignment: .leading, spacing: isTight ? 3 : 8) {
            if active.isEmpty {
                Caption("タイマー")
                if let next = data.current(at: now) ?? data.next(after: now) {
                    HStack(spacing: 6) {
                        Dot(tint: next.tint)
                        Text(next.title).font(.headline).lineLimit(family == .systemSmall ? 2 : 1)
                    }
                    Text(Fmt.range(next.start, next.end)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 0)
                    command(.start, next, "はじめる", "play.fill", height: isTight ? 30 : 34)
                } else {
                    Text("動いているタイマーはありません").font(.subheadline)
                }
            } else if family == .systemSmall {
                one(active[0], isTight: isTight)
            } else {
                Caption(active.count > 1 ? "\(active.count)つ同時に動いています" : "タイマー")
                ForEach(active.prefix(family == .systemMedium ? 2 : 5)) { row($0) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func one(_ plan: WidgetData.Plan, isTight: Bool) -> some View {
        HStack(spacing: 6) {
            Dot(tint: plan.tint)
            Text(plan.title).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        Elapsed(plan: plan, now: now).font(isTight ? .title2.bold() : .title.bold())
        if data.active.count > 1 { Caption("ほか\(data.active.count - 1)つ") }
        Spacer(minLength: 0)
        HStack(spacing: 6) {
            icon(.pause, plan, plan.isPaused ? "再開" : "一時停止", plan.isPaused ? "play.fill" : "pause.fill", height: isTight ? 30 : 34)
            icon(.complete, plan, "完了", "checkmark", height: isTight ? 30 : 34)
        }
    }

    private func row(_ plan: WidgetData.Plan) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(plan.tint.color).frame(width: 3, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(plan.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Elapsed(plan: plan, now: now).font(.headline)
            }
            Spacer(minLength: 0)
            icon(.pause, plan, plan.isPaused ? "再開" : "一時停止", plan.isPaused ? "play.fill" : "pause.fill").frame(width: 52)
            icon(.complete, plan, "完了", "checkmark").frame(width: 52)
        }
    }

    private func icon(_ command: TimerCommand, _ plan: WidgetData.Plan, _ name: String, _ symbol: String, height: CGFloat = 34) -> some View {
        Button(intent: TimerCommandIntent(command, plan.id.uuidString)) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: height)
                .modifier(ButtonShape(isMain: command == .pause))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.title)を\(name)")
    }

    private func command(_ command: TimerCommand, _ plan: WidgetData.Plan, _ name: String, _ symbol: String, height: CGFloat = 34) -> some View {
        Button(intent: TimerCommandIntent(command, plan.id.uuidString)) {
            Label(name, systemImage: symbol).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: height)
                .modifier(ButtonShape(isMain: true))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.title)のタイマーを\(name)")
    }
}

// MARK: - 今週の予定と実際

struct WeekBarsView: View {
    let data: WidgetData
    let now: Date

    var body: some View {
        let top = max(3600, data.week.map { max($0.planned, $0.actual) }.max() ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                if let percent = data.weekPercent {
                    Text("今週は予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText))").font(.subheadline.weight(.semibold))
                } else {
                    Text("今週の記録はまだありません").font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 0)
                Text(Fmt.duration(data.week.reduce(0) { $0 + $1.actual })).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(data.week, id: \.day) { day in
                    VStack(spacing: 4) {
                        GeometryReader { geo in
                            HStack(alignment: .bottom, spacing: 2) {
                                bar(day.planned, top, geo.size.height, Palette.planDash.opacity(0.6))
                                bar(day.actual, top, geo.size.height, day.over >= 60 ? Palette.over : Palette.actual)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                        Text(Fmt.shortWeekday(day.day)).font(.caption2.weight(Cal.isSameDay(day.day, now) ? .bold : .regular))
                            .foregroundStyle(Cal.isSameDay(day.day, now) ? Palette.actualText : Palette.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Fmt.weekday(day.day))、予定\(Fmt.duration(day.planned))、実際\(Fmt.duration(day.actual))")
                }
            }
        }
    }

    private func bar(_ value: TimeInterval, _ top: TimeInterval, _ height: CGFloat, _ color: Color) -> some View {
        // 0の日も、うすい線を出して、ならびが分かるようにする
        RoundedRectangle(cornerRadius: 3).fill(value > 0 ? color : Palette.fill).frame(height: max(3, height * value / top))
    }
}

// MARK: - 今週のタスク

struct WeekTasksView: View {
    let data: WidgetData
    let family: WidgetFamily

    var body: some View {
        ViewThatFits(in: .vertical) {
            board(spacing: 8)
            board(spacing: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 小さい機種では、間をつめて入れる
    private func board(spacing: CGFloat) -> some View {
        let tasks = data.weekTasks
        return VStack(alignment: .leading, spacing: spacing) {
            HStack(spacing: 4) {
                Caption("今週のタスク")
                Spacer(minLength: 0)
                if !tasks.isEmpty {
                    Text("\(tasks.reduce(0) { $0 + $1.done })/\(tasks.reduce(0) { $0 + $1.count })").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.actualText)
                        .lineLimit(1).layoutPriority(1)
                }
            }
            if tasks.isEmpty { Text("「ふりかえり」の「タスク」で決められます").font(.footnote).foregroundStyle(Palette.secondary) }
            ForEach(tasks.prefix(family == .systemLarge ? 7 : 3)) { task in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Dot(tint: task.tint)
                        Text(task.title).font(.footnote.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(task.done)/\(task.count)").font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                    }
                    HStack(spacing: 2) {
                        ForEach(0..<min(task.count, 30), id: \.self) { index in
                            Capsule().fill(index < task.done ? task.tint.color : Palette.fill).frame(height: 5)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(task.title)、\(task.count)回のうち\(task.done)回できた")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
