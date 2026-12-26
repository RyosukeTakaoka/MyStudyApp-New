import SwiftUI

struct MonthReview: View {
    @Environment(AppModel.self) private var app
    /// 0 が今月、-1 が先月
    @State private var offset = 0

    var body: some View {
        let now = AppClock.now
        let month = Cal.adding(months: offset, to: Cal.monthStart(now))
        let blocks = app.store.blocks(from: month, to: Cal.adding(months: 1, to: month))
        let total = app.store.stats(blocks, now: now)
        let pace = offset == 0 ? pace(blocks, total: total, now: now) : nil
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ReviewHeader(title: "\(Fmt.year(month))\(Fmt.month(month))", unit: "月", canGoNext: offset < 0) { offset += $0 }
                if let pace {
                    headline(pace)
                } else if let percent = total.percent {
                    Text("\(offset == 0 ? "今月" : "この月")は予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) を\n実際にできて\(offset == 0 ? "います" : "ました")")
                        .font(.title2.bold().monospacedDigit())
                } else {
                    Text("この月の記録はまだありません").font(.title2.bold())
                }
                weeks(blocks, month: month, now: now)
                if let pace, pace.extraPerDay > 0 { catchUp(pace) }
                LabelTotals(blocks: blocks, now: now)
                ItemTotalsList(blocks: blocks, now: now)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    // MARK: このペースなら

    private func pace(_ blocks: [PlanBlock], total: PlanStats, now: Date) -> MonthPace? {
        let focus = app.store.focus(blocks).filter(\.hasLength)
        guard let first = focus.map(\.day).min(), let last = focus.map(\.day).max() else { return nil }
        return MonthPace.compute(firstDay: first, lastDay: last, today: Cal.startOfDay(now),
                                 planned: focus.reduce(0) { $0 + $1.plannedDuration }, due: total.planned, achieved: total.achieved)
    }

    private func headline(_ pace: MonthPace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let finish = pace.finishDay {
                Text("このペースなら\n\(Text(Fmt.day(finish)).foregroundStyle(pace.lateDays > 0 ? Palette.over : Palette.actualText))に終わります")
                    .font(.title.bold().monospacedDigit())
                Text(pace.lateDays > 0
                    ? "予定していたのは\(Fmt.day(pace.lastDay))です。\(pace.lateDays)日おくれています。"
                    : "予定どおりに進んでいます。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
            } else {
                Text("まだ予定が\nあまり進んでいません").font(.title.bold())
                Text("記録がふえると、いつ終わるかがここに出ます。").font(.subheadline).foregroundStyle(Palette.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("monthPace")
    }

    private func catchUp(_ pace: MonthPace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("間に合わせるには").font(.subheadline).foregroundStyle(Palette.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("1日あたり").font(.headline)
                Text("+\(Fmt.duration(minutes: pace.extraPerDay))").font(.title.bold().monospacedDigit()).foregroundStyle(Palette.over)
                Text("ふやす").font(.headline)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text("むずかしい時は、これからの予定をへらすのも1つの方法です。").font(.footnote).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card()
        .accessibilityElement(children: .combine)
    }

    // MARK: 週ごとの予定と実際

    private struct WeekBar: Identifiable {
        let id: Int
        let planned: TimeInterval
        let actual: TimeInterval
    }

    /// 月曜で区切る。月をまたぐ週は、この月の分だけを数える。
    @ViewBuilder
    private func weeks(_ blocks: [PlanBlock], month: Date, now: Date) -> some View {
        let first = Cal.mondayWeekStart(month)
        let byWeek = Dictionary(grouping: app.store.focus(blocks)) {
            (Cal.calendar.dateComponents([.day], from: first, to: Cal.mondayWeekStart($0.day)).day ?? 0) / 7
        }
        let count = ((Cal.calendar.dateComponents([.day], from: first, to: Cal.adding(days: Cal.daysInMonth(month) - 1, to: month)).day ?? 0) / 7) + 1
        let rows = (0..<count).map { index in
            WeekBar(id: index, planned: (byWeek[index] ?? []).reduce(0) { $0 + $1.plannedDuration },
                    actual: (byWeek[index] ?? []).reduce(0) { $0 + $1.actualDuration(at: now) })
        }
        let longest = rows.map { max($0.planned, $0.actual) }.max() ?? 0
        if longest > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Text("週ごとの予定と実際").font(.subheadline).foregroundStyle(Palette.secondary)
                ForEach(rows) { row in
                    HStack(spacing: 12) {
                        Text("第\(row.id + 1)週").font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary).frame(width: 44, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                if row.planned > 0 {
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(Palette.planDash, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                        .frame(width: max(8, geo.size.width * row.planned / longest))
                                }
                                if row.actual > 0 {
                                    RoundedRectangle(cornerRadius: 6).fill(Palette.actual)
                                        .frame(width: max(8, geo.size.width * row.actual / longest))
                                }
                            }
                        }
                        .frame(height: 22)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("第\(row.id + 1)週、予定\(Fmt.duration(row.planned))、実際\(Fmt.duration(row.actual))")
                }
                HStack(spacing: 16) {
                    ChartKey(title: "予定") { RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.planDash, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])) }
                    ChartKey(title: "実際") { RoundedRectangle(cornerRadius: 3).fill(Palette.actual) }
                }
            }
            .padding(16)
            .card()
        }
    }
}

/// グラフの色の見かた
struct ChartKey<Mark: View>: View {
    let title: String
    @ViewBuilder let mark: Mark

    var body: some View {
        HStack(spacing: 4) {
            mark.frame(width: 12, height: 12)
            Text(title)
        }
        .font(.caption)
        .foregroundStyle(Palette.secondary)
    }
}
