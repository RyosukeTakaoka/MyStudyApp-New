import SwiftUI

struct TodayView: View {
    var body: some View {
        AdaptiveSplit { TodayMain() } side: { SidePanel(showsEndTime: false) }
    }
}

private struct TodayMain: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 開いた時の動きが終わった形かどうか
    @State private var isShown = false
    @State private var editor: EditorTarget?
    @State private var isShowingSettings = false
    @State private var isCalendarDenied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let now = AppClock.now
            let blocks = app.store.blocks(on: now)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(blocks, now: now)
                    if blocks.isEmpty {
                        emptyState
                    } else {
                        if let end = app.projectedEnd(now: now) { strip(blocks, end: end, now: now) }
                        list(blocks, now: now)
                        mainButton(now: now)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .onChange(of: app.isRevealFinished, initial: true) { _, finished in
            guard finished, !isShown else { return }
            // 動くのはアプリを開いた最初の1回だけ
            if app.didPlayToday || reduceMotion {
                isShown = true
            } else {
                app.didPlayToday = true
                DispatchQueue.main.async { isShown = true }
            }
        }
        .sheet(item: $editor) { BlockEditor(target: $0) }
        .sheet(isPresented: $isShowingSettings) { SettingsView() }
        .alert("カレンダーを読めませんでした", isPresented: $isCalendarDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリの「カレンダー」で、フルアクセスを許可してください。")
        }
    }

    // MARK: 終わる時刻

    private func header(_ blocks: [PlanBlock], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(Fmt.dayWithWeekday(now)).font(.subheadline).foregroundStyle(Palette.tertiary)
                Spacer()
                IconButton(symbol: "plus", label: "予定を追加") { editor = .new(day: now) }
                IconButton(symbol: "gearshape", label: "設定") { isShowingSettings = true }
            }
            if let end = app.projectedEnd(now: now) {
                RollingText(text: Fmt.time(end), isRolled: isShown, symbolColor: Palette.actualBright)
                    .accessibilityIdentifier("endTime")
                Text(end <= now ? "に終わりました" : "に終わります").font(.title2.weight(.semibold))
                goalLine(end: end)
            } else {
                Text("今日").font(.largeTitle.bold())
            }
        }
    }

    @ViewBuilder
    private func goalLine(end: Date) -> some View {
        let late = end.timeIntervalSince(app.settings.goal(on: AppClock.now))
        if late > 0 {
            Text("終えたい時刻より \(Fmt.duration(late)) おそい")
                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.over)
        }
    }

    // MARK: 今日の帯

    private func strip(_ blocks: [PlanBlock], end: Date, now: Date) -> some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let pieces = stripPieces(blocks, now: now)
                let total = pieces.reduce(0) { $0 + $1.length }
                let width = geo.size.width - CGFloat(max(0, pieces.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(pieces.indices, id: \.self) { index in
                        Rectangle()
                            .fill(pieces[index].color)
                            .frame(width: max(2, width * pieces[index].length / max(total, 1)))
                            .scaleEffect(x: isShown ? 1 : 0, anchor: .leading)
                            .animation(opening(.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.6), delay: 0.9 + 0.06 * Double(index)), value: isShown)
                    }
                }
            }
            .frame(height: 12)
            .background(Palette.card)
            .clipShape(.rect(cornerRadius: 6))
            HStack {
                Text(blocks.first.map { Fmt.time($0.start) } ?? "")
                Spacer()
                if end > now { Text("あと \(Fmt.duration(end.timeIntervalSince(now)))") }
                Spacer()
                Text(Fmt.time(end))
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(Palette.tertiary)
        }
        .accessibilityElement(children: .combine)
    }

    /// できた分は青、のびた分はオレンジ、これからの分はグレー
    private func stripPieces(_ blocks: [PlanBlock], now: Date) -> [(length: Double, color: Color)] {
        blocks.flatMap { block -> [(length: Double, color: Color)] in
            let actual = block.actualDuration(at: now)
            guard actual > 0 else { return [(block.plannedDuration, Palette.pending)] }
            var pieces = [(length: min(actual, block.plannedDuration), color: Palette.actual)]
            let over = block.over(at: now)
            if over >= 60 { pieces.append((over, Palette.over)) }
            if !block.isDone, actual < block.plannedDuration {
                pieces.append((block.plannedDuration - actual, Palette.pending))
            }
            return pieces
        }
    }

    // MARK: 予定の一覧

    private func list(_ blocks: [PlanBlock], now: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                Button { editor = .existing(block) } label: {
                    PlanRow(block: block, isActive: app.activeBlock?.id == block.id, now: now)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if block.isPending { Button("タイマーをはじめる", systemImage: "timer") { app.timerBlock = block } }
                    if block.isPending, block.start <= now {
                        Button("予定どおりできた", systemImage: "checkmark") { app.store.recordAsPlanned(block) }
                    }
                }
                .overlay(alignment: .bottom) {
                    if index < blocks.count - 1 { Palette.line.frame(height: 1) }
                }
                .opacity(isShown ? 1 : 0)
                .offset(y: isShown ? 0 : -16)
                .animation(opening(.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.5), delay: 1 + 0.06 * Double(min(index, 8))), value: isShown)
            }
        }
        .card()
        .clipShape(.rect(cornerRadius: 16))
    }

    @ViewBuilder
    private func mainButton(now: Date) -> some View {
        if let active = app.activeBlock {
            Button("タイマーをひらく", systemImage: "timer") { app.timerBlock = active }.buttonStyle(PillButtonStyle())
        } else if let next = app.nextBlock(now: now) {
            Button("タイマーをはじめる", systemImage: "timer") { app.timerBlock = next }.buttonStyle(PillButtonStyle())
        } else if app.canWrap(now: now) {
            Button(app.hasWrappedToday ? "今日のまとめを見る" : "1日を終える") { app.isShowingWrap = true }
                .buttonStyle(PillButtonStyle())
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今日の予定はまだありません").font(.headline)
                Text("予定が入ると、1日が終わる時刻がここに大きく出ます。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
            }
            if !app.settings.calendarOn {
                Button("iPhoneのカレンダーから読みこむ", systemImage: "calendar") {
                    Task { isCalendarDenied = await !app.setCalendar(true) }
                }
                .buttonStyle(PillButtonStyle())
            }
            Button("予定を追加", systemImage: "plus") { editor = .new(day: AppClock.now) }
                .buttonStyle(PillButtonStyle(background: Palette.line))
        }
        .padding(16)
        .card(24)
    }

    private func opening(_ animation: Animation, delay: Double) -> Animation? {
        reduceMotion ? nil : animation.delay(delay)
    }
}

struct PlanRow: View {
    let block: PlanBlock
    var isActive = false
    let now: Date

    var body: some View {
        let actual = block.actualDuration(at: now)
        let over = block.over(at: now)
        HStack(spacing: 12) {
            Text(Fmt.time(block.start))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(isActive ? Palette.actualText : Palette.tertiary)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(block.title).font(isActive ? .headline : .body).lineLimit(2)
                if isActive {
                    ProgressView(value: min(actual, block.plannedDuration), total: max(block.plannedDuration, 1))
                        .tint(Palette.actualBright)
                }
            }
            Spacer(minLength: 0)
            if over >= 60 {
                OverChip(text: Fmt.over(over))
            } else if block.isDone {
                Text("できた").font(.footnote.weight(.semibold)).foregroundStyle(Palette.actualBright)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .background(isActive ? Palette.runningRow : .clear)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
