import SwiftUI

struct CalendarView: View {
    var body: some View {
        AdaptiveSplit { CalendarMain() } side: { SidePanel() }
    }
}

private struct CalendarMain: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editor: EditorTarget?
    @State private var cellFrames: [Date: CGRect] = [:]
    /// 7 月：押した日付のマスから広がっている途中の日
    @State private var openingDay: Date?
    @State private var isExpanded = false

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 12) {
            header
            Picker("表示", selection: $app.calendarMode) {
                Text("日").tag(CalendarMode.day)
                Text("月").tag(CalendarMode.month)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .disabled(openingDay != nil)

            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    if app.calendarMode == .month {
                        MonthGrid(month: Cal.monthStart(app.selectedDay), frames: $cellFrames, onSelect: open, onMove: moveMonth)
                    } else {
                        dayPage(app.selectedDay)
                    }
                    if let openingDay { growingDay(openingDay, in: geo.size) }
                }
                .coordinateSpace(.named("calendar"))
            }
        }
        .padding(.top, 8)
        .sheet(item: $editor) { BlockEditor(target: $0) }
    }

    private var header: some View {
        let day = app.selectedDay
        let isMonth = app.calendarMode == .month
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isMonth ? Fmt.year(day) : Fmt.weekday(day)).font(.subheadline).foregroundStyle(Palette.secondary)
                Text(isMonth ? Fmt.month(day) : Fmt.day(day)).font(.largeTitle.bold().monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            if !Cal.isSameDay(day, AppClock.now) {
                Button("今日") { app.selectedDay = Cal.startOfDay(AppClock.now) }
                    .font(.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
            }
            IconButton(symbol: "chevron.left", label: isMonth ? "前の月" : "前の日") { isMonth ? moveMonth(-1) : moveDay(-1) }
            IconButton(symbol: "chevron.right", label: isMonth ? "次の月" : "次の日") { isMonth ? moveMonth(1) : moveDay(1) }
            IconButton(symbol: "plus", label: "予定を追加") { editor = .new(day: day) }
        }
        .padding(.horizontal, 16)
    }

    private func dayPage(_ day: Date) -> some View {
        VStack(spacing: 12) {
            WeekStrip(selected: day) { app.selectedDay = $0 }
            DayTimeline(day: day) { editor = .existing($0) }.id(day)
        }
    }

    // MARK: 7 日付のマスから日の画面が広がる

    private func growingDay(_ day: Date, in size: CGSize) -> some View {
        let cell = cellFrames[day] ?? CGRect(x: size.width / 2, y: 0, width: 44, height: 56)
        let frame = isExpanded ? CGRect(origin: .zero, size: size) : cell
        return dayPage(day)
            .frame(width: size.width, height: size.height)
            .opacity(isExpanded ? 1 : 0)
            .background(isExpanded ? Palette.background : Palette.card)
            .mask(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: isExpanded ? 24 : 14)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            .allowsHitTesting(false)
    }

    private func open(_ day: Date) {
        guard openingDay == nil else { return }
        guard !reduceMotion else {
            app.selectedDay = day
            app.calendarMode = .day
            return
        }
        openingDay = day
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.45)) {
                isExpanded = true
            } completion: {
                app.selectedDay = day
                app.calendarMode = .day
                openingDay = nil
                isExpanded = false
            }
        }
    }

    private func moveMonth(_ months: Int) {
        app.selectedDay = Cal.adding(months: months, to: Cal.monthStart(app.selectedDay))
    }

    private func moveDay(_ days: Int) {
        app.selectedDay = Cal.adding(days: days, to: app.selectedDay)
    }
}

/// 日の画面の上に出る1週間
private struct WeekStrip: View {
    let selected: Date
    let onSelect: (Date) -> Void

    var body: some View {
        let start = Cal.sundayWeekStart(selected)
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let day = Cal.adding(days: index, to: start)
                let isSelected = Cal.isSameDay(day, selected)
                Button { onSelect(day) } label: {
                    VStack(spacing: 2) {
                        Text(Fmt.shortWeekday(day)).font(.system(size: 11))
                            .foregroundStyle(isSelected ? Palette.onActual : Palette.secondary)
                        Text("\(Cal.calendar.component(.day, from: day))").font(.headline.monospacedDigit())
                            .foregroundStyle(isSelected ? .white : .primary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(isSelected ? Palette.actual : .clear, in: .rect(cornerRadius: 14))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Fmt.dayWithWeekday(day))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct MonthGrid: View {
    let month: Date
    @Binding var frames: [Date: CGRect]
    let onSelect: (Date) -> Void
    let onMove: (Int) -> Void
    @Environment(AppModel.self) private var app

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        let now = AppClock.now
        let leading = Cal.calendar.component(.weekday, from: month) - 1
        let count = Cal.daysInMonth(month)
        let blocks = app.store.blocks(from: month, to: Cal.adding(months: 1, to: month))
        let byDay = Dictionary(grouping: blocks, by: \.day)
        ScrollView {
            VStack(spacing: 16) {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(["日", "月", "火", "水", "木", "金", "土"], id: \.self) {
                        Text($0).font(.caption).foregroundStyle(Palette.secondary)
                    }
                    // 日付の番号（0から）と重ならないように、空きマスはマイナスの番号にする
                    ForEach(-leading..<0, id: \.self) { _ in Color.clear.frame(height: 56) }
                    ForEach(0..<count, id: \.self) { index in
                        let day = Cal.adding(days: index, to: month)
                        MonthCell(day: day, stats: app.store.stats(byDay[day] ?? [], now: now),
                                  planCount: byDay[day]?.count ?? 0, isToday: Cal.isSameDay(day, now)) { onSelect(day) }
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("calendar")) } action: { frames[day] = $0 }
                    }
                }
                summary(app.store.stats(blocks, now: now))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
            guard abs(value.translation.width) > 80, abs(value.translation.width) > abs(value.translation.height) * 2 else { return }
            onMove(value.translation.width < 0 ? 1 : -1)
        })
    }

    @ViewBuilder
    private func summary(_ stats: PlanStats) -> some View {
        if let percent = stats.percent {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Fmt.month(month))のここまで").font(.footnote).foregroundStyle(Palette.secondary)
                Text("予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) をできています")
                    .font(.title2.bold().monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .card()
        }
    }
}

private struct MonthCell: View {
    let day: Date
    let stats: PlanStats
    let planCount: Int
    let isToday: Bool
    let action: () -> Void

    var body: some View {
        let isOver = stats.over >= 60
        Button(action: action) {
            VStack(spacing: 6) {
                Text("\(Cal.calendar.component(.day, from: day))").font(.headline.monospacedDigit())
                    .foregroundStyle(isToday ? .white : .primary)
                ZStack(alignment: .leading) {
                    if stats.planned > 0 {
                        Capsule().fill(Palette.line)
                        Capsule().fill(isOver ? Palette.over : (isToday ? .white : Palette.actual))
                            .frame(width: 24 * min(1, stats.achieved / stats.planned))
                    } else if planCount > 0 {
                        // これからの予定がある日は点だけ
                        Circle().fill(isToday ? .white : Palette.planDash).frame(width: 4).frame(width: 24)
                    }
                }
                .frame(width: 24, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isToday ? Palette.actual : .clear, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(MonthCellStyle())
        .accessibilityLabel(label(isOver: isOver))
        .accessibilityIdentifier("month-\(Cal.calendar.component(.day, from: day))")
    }

    private func label(isOver: Bool) -> String {
        var parts = [Fmt.dayWithWeekday(day)]
        if planCount > 0 { parts.append("予定\(planCount)件") }
        if let percent = stats.percent { parts.append("\(percent)%できた") }
        if isOver { parts.append("\(Fmt.duration(stats.over))のびた") }
        return parts.joined(separator: "、")
    }
}

private struct MonthCellStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.5), value: configuration.isPressed)
    }
}
