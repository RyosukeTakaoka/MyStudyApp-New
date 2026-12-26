import SwiftUI

struct TodayView: View {
    var body: some View {
        AdaptiveSplit { TodayMain() } side: { SidePanel(isBesideToday: true) }
    }
}

private struct TodayMain: View {
    @Environment(AppModel.self) private var app
    @Environment(\.reducesMotion) private var reduceMotion
    /// 開いた時の動きが終わった形かどうか
    @State private var isShown = false
    @State private var editor: EditorTarget?
    @State private var isShowingGoal = false
    @State private var isChoosingPlace = false
    @State private var isCopied = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let now = AppClock.now
            let day = app.todayDay
            let isToday = Cal.isSameDay(day, now)
            let blocks = app.store.blocks(on: day)
            VStack(spacing: 0) {
                dayBar(day, isToday: isToday)
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if isToday {
                            if blocks.timed.isEmpty { Text("今日").font(.largeTitle.bold()) } else { hero(blocks, now: now) }
                            if blocks.isEmpty { emptyState } else { NowNextCard(blocks: blocks.timed, now: now) }
                        } else {
                            otherDay(day, blocks: blocks, now: now)
                        }
                        if !blocks.timed.isEmpty { list(blocks.timed, isToday: isToday, now: now) }
                        tasks(blocks.tasks, day: day, isToday: isToday, now: now)
                        if !blocks.isEmpty, day <= now { reviewLink(day) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .id(day)
            }
        }
        .onChange(of: app.todayOpening, initial: true) { old, new in
            switch new {
            case .logo: hide()
            case .morning: if reduceMotion { isShown = true }
            // まとめのシートが下がるのを、少しだけ待つ
            case .ready: show(after: old == .morning ? 0.4 : 0)
            }
        }
        // まとめが何かの理由で出なかった時も、「今日」をかくしたままにしない
        .task(id: app.isRevealFinished) {
            guard app.isRevealFinished, (try? await Task.sleep(for: .seconds(4))) != nil, app.summary == nil else { return }
            show()
        }
        .sheet(item: $editor) { BlockEditor(target: $0) }
        .sheet(isPresented: $isShowingGoal) { GoalSheet() }
        .sheet(isPresented: $isChoosingPlace) { CalendarSheet() }
    }

    // MARK: 日付のならび

    private func dayBar(_ day: Date, isToday: Bool) -> some View {
        HStack(spacing: 8) {
            IconButton(symbol: "chevron.left", label: "前の日") { app.todayDay = Cal.adding(days: -1, to: day) }
            Button { app.todayDay = Cal.startOfDay(AppClock.now) } label: {
                VStack(spacing: 0) {
                    Text(Fmt.dayWithWeekday(day)).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(isToday ? "今日" : "今日へもどる").font(.caption)
                        .foregroundStyle(isToday ? Palette.secondary : Palette.actualText)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isToday ? "\(Fmt.dayWithWeekday(day))、今日" : "\(Fmt.dayWithWeekday(day))。今日へもどる")
            .accessibilityAddTraits(isToday ? .isHeader : .isButton)
            .accessibilityIdentifier("todayDate")
            IconButton(symbol: "chevron.right", label: "次の日") { app.todayDay = Cal.adding(days: 1, to: day) }
            IconButton(symbol: "plus", label: "予定を追加") { editor = .new(day: day) }
            Menu {
                Button("1日のまとめ", systemImage: "list.bullet.clipboard") {
                    app.summary = SummaryTarget(day: Cal.startOfDay(AppClock.now))
                }
                Button("目標", systemImage: "flag") { isShowingGoal = true }
                Button("使い方", systemImage: "questionmark.circle") { app.isShowingGuide = true }
                Button("設定", systemImage: "gearshape") { app.tab = .settings }
            } label: {
                IconCircle(symbol: "ellipsis")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("メニュー")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: 開いた時の動き

    /// 動くのは、その日にアプリを開いた最初の1回だけ
    private func show(after delay: Double = 0) {
        guard !isShown else { return }
        if app.didPlayToday || reduceMotion {
            isShown = true
        } else {
            app.didPlayToday = true
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { isShown = true }
        }
    }

    /// ロゴの裏で、動く前の形にもどす
    private func hide() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isShown = false }
    }

    // MARK: 終わる時刻

    @ViewBuilder
    private func hero(_ blocks: [PlanBlock], now: Date) -> some View {
        if let end = app.projectedEnd(now: now) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("今日の終わり").font(.subheadline).foregroundStyle(Palette.secondary)
                    Spacer()
                    Button { isShowingGoal = true } label: { focusLine(now: now).frame(minHeight: 28).contentShape(.rect.inset(by: -8)) }
                        .buttonStyle(.plain)
                        .accessibilityHint("目標を変える")
                        .accessibilityIdentifier("focusTime")
                }
                RollingText(text: Fmt.time(end), isRolled: isShown, symbolColor: Palette.actualBright)
                    // まとめの裏で待っている間は、回る前の数字を見せない
                    .opacity(isShown ? 1 : 0)
                    .animation(opening(.easeOut(duration: 0.2), delay: 0), value: isShown)
                    .accessibilityIdentifier("endTime")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { ending(end, now: now) }
                    VStack(alignment: .leading, spacing: 4) { ending(end, now: now) }
                }
            }
            strip(blocks.timed, end: end, now: now)
            let missed = app.missedCount(now: now)
            if missed > 0 {
                Text("時間がすぎた予定が\(missed)つあります。この時刻には入れていません。")
                    .font(.footnote).foregroundStyle(Palette.secondary)
                    .padding(.top, -8)
            }
        }
    }

    private func focusLine(now: Date) -> some View {
        let goal = app.settings.focusGoal(on: now)
        let done = app.focusTime(on: now, now: now)
        return Text("集中 \(Fmt.clockLength(done)) / \(Fmt.clockLength(goal))")
            .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
            .accessibilityLabel("集中した時間\(Fmt.duration(done))、目標\(Fmt.duration(goal))")
    }

    @ViewBuilder
    private func ending(_ end: Date, now: Date) -> some View {
        Text(end <= now ? "に終わりました" : "に終わります").font(.title2.weight(.semibold))
        let late = app.lateness(now: now)
        if late > 0 {
            Button { isShowingGoal = true } label: { LateChip(text: "目標より\(Fmt.duration(late))おそい") }
                .buttonStyle(.plain)
                .accessibilityHint("目標を変える")
        }
    }

    /// 今日ではない日は、その日の終わりか、できた割合だけを出す
    @ViewBuilder
    private func otherDay(_ day: Date, blocks: [PlanBlock], now: Date) -> some View {
        if day < now, let percent = app.store.stats(blocks, now: now).percent {
            Text("予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) を\nできました").font(.title.bold().monospacedDigit())
        } else if day > now, let end = app.endTime(on: day) {
            VStack(alignment: .leading, spacing: 4) {
                Text("この日の終わり").font(.subheadline).foregroundStyle(Palette.secondary)
                RollingText(text: Fmt.time(end), symbolColor: Palette.actualBright)
                Text("に終わる予定です").font(.title2.weight(.semibold))
            }
        } else if blocks.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("この日の予定はありません").font(.headline)
                Button("予定を追加", systemImage: "plus") { editor = .new(day: day) }.buttonStyle(PillButtonStyle(isQuiet: true))
            }
            .padding(16)
            .card(24)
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
            .foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// できた分は青、のびた分はオレンジ、これからの分はグレー
    private func stripPieces(_ blocks: [PlanBlock], now: Date) -> [(length: Double, color: Color)] {
        blocks.flatMap { block -> [(length: Double, color: Color)] in
            let actual = block.actualDuration(at: now)
            guard actual > 0 else { return [(block.plannedDuration, block.isDone ? Palette.actual : Palette.line)] }
            var pieces = [(length: min(actual, block.plannedDuration), color: Palette.actual)]
            let over = block.over(at: now)
            if over >= 60 { pieces.append((over, Palette.over)) }
            if !block.isDone, actual < block.plannedDuration {
                pieces.append((block.plannedDuration - actual, Palette.line))
            }
            return pieces
        }
    }

    // MARK: 予定の一覧

    private func list(_ blocks: [PlanBlock], isToday: Bool = true, now: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                PlanRow(block: block, status: status(of: block, now: now), now: now, canHold: isToday) {
                    editor = .existing(block)
                } onHold: {
                    app.startByHolding(block)
                } onToggle: {
                    app.toggleDone(block)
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

    private func status(of block: PlanBlock, now: Date) -> PlanRow.Status {
        if block.isActive { return block.isPaused ? .paused : .running }
        guard app.activeBlocks.isEmpty else { return .normal }
        return !block.isTimeless && !block.isDone && block.start <= now && now < block.end ? .current : .normal
    }

    // MARK: 時刻のない「やること」

    private func tasks(_ blocks: [PlanBlock], day: Date, isToday: Bool, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("やること（時刻なし）").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                Spacer()
                Button("追加", systemImage: "plus") { editor = .newTask(day: day) }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityLabel("時刻なしのやることを追加")
                    .accessibilityIdentifier("addTask")
            }
            .padding(.horizontal, 4)
            if !blocks.isEmpty { list(blocks, isToday: isToday, now: now) }
        }
    }

    private func reviewLink(_ day: Date) -> some View {
        Button {
            app.reviewDay = day
            app.reviewMode = .day
            app.tab = .review
        } label: {
            HStack {
                Text("この日のふりかえり").font(.body)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(.rect)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dayReviewLink")
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今日の予定はまだありません").font(.headline)
                Text("予定が入ると、1日が終わる時刻がここに大きく出ます。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
            }
            if !app.settings.calendarOn {
                Button("iPhoneのカレンダーの予定を入れる", systemImage: "calendar") {
                    isChoosingPlace = true
                }
                .buttonStyle(PillButtonStyle())
            }
            if app.connector.account != nil {
                Button(isCopied ? "コピーしました。AIに貼ってください" : "AIにたのむ文をコピー", systemImage: isCopied ? "checkmark" : "sparkles") {
                    UIPasteboard.general.string = FirstWords.text(app)
                    isCopied = true
                }
                .buttonStyle(PillButtonStyle(isQuiet: true))
                .accessibilityIdentifier("copyFirstWords")
            }
            Button("予定を追加", systemImage: "plus") { editor = .new(day: AppClock.now) }
                .buttonStyle(PillButtonStyle(isQuiet: true))
        }
        .padding(16)
        .card(24)
    }

    private func opening(_ animation: Animation, delay: Double) -> Animation? {
        reduceMotion ? nil : animation.delay(delay)
    }
}

/// タイマーと、今・次の予定
private struct NowNextCard: View {
    let blocks: [PlanBlock]
    let now: Date
    @Environment(AppModel.self) private var app

    var body: some View {
        let active = app.activeBlocks
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if active.count > 1 {
                    Text("\(active.count)つ同時に動いています").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                        .accessibilityIdentifier("timerCount")
                }
                ForEach(active) { block in
                    Button { app.timerBlock = block } label: { running(block, isSmall: active.count > 1).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityHint("タイマーをひらく")
                    TimerActionButtons(block: block, isSmall: active.count > 1) {
                        if app.canWrap(), !app.hasWrappedToday { app.isShowingWrap = true }
                    }
                    if active.count > 1, block.id != active.last?.id { Palette.line.frame(height: 1) }
                }
                if let next = app.nextBlock(now: now) {
                    Palette.line.frame(height: 1)
                    HStack(spacing: 8) {
                        line(next.start <= now ? "いま" : "つぎ", next)
                        Button("はじめる") { app.timerBlock = next }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.actualText)
                            .frame(minWidth: 56, minHeight: 44)
                            .contentShape(.rect)
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(next.title)のタイマーも同時にはじめる")
                            .accessibilityIdentifier("startAnother")
                    }
                }
            }
            .padding(16)
            .card()
        } else if let target = app.nextBlock(now: now) {
            let isNow = target.start <= now
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    line(isNow ? "いま" : "つぎ", target)
                    if isNow, let next = following(target.start) { line("つぎ", next) }
                }
                Button("タイマーをはじめる", systemImage: "timer") { app.timerBlock = target }.buttonStyle(PillButtonStyle())
            }
            .padding(16)
            .card()
        } else if app.canWrap(now: now) {
            Button(app.hasWrappedToday ? "今日のおつかれさまを見る" : "1日を終える") { app.isShowingWrap = true }
                .buttonStyle(PillButtonStyle())
        }
    }

    private func running(_ block: PlanBlock, isSmall: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: block.isPaused ? 60 : 1)) { _ in
            let now = AppClock.now
            let elapsed = block.actualDuration(at: now)
            let isOver = block.over(at: now) > 0
            let before = block.sessions.filter { $0.end != nil }.reduce(0) { $0 + ($1.end ?? $1.start).timeIntervalSince($1.start) }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(block.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if block.isPaused { StatusTag(text: "一時停止中") } else { LabelTag(label: app.labels.label(for: block)) }
                }
                Text(Fmt.elapsed(elapsed))
                    .font(.system(size: isSmall ? 30 : 44, weight: .bold).monospacedDigit())
                    .foregroundStyle(isOver ? Palette.over : block.isPaused ? Palette.secondary : .primary)
                if block.hasLength {
                    ProgressView(value: min(elapsed, block.plannedDuration), total: block.plannedDuration)
                        .tint(isOver ? Palette.over : block.isPaused ? Palette.planDash : Palette.actual)
                    HStack {
                        Text("予定 \(Fmt.duration(block.plannedDuration))")
                        Spacer()
                        Text(isOver ? "\(Fmt.duration(block.over(at: now))) のびています" : "あと \(Fmt.duration(block.remaining(at: now)))")
                            .foregroundStyle(isOver ? Palette.over : Palette.secondary)
                    }
                    .font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                }
                if before >= 60, !block.isPaused || block.sessions.count > 1 {
                    Text("前回までの記録 \(Fmt.duration(before)) をふくむ").font(.caption).foregroundStyle(Palette.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: String, _ block: PlanBlock) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.footnote).foregroundStyle(Palette.secondary).frame(width: 28, alignment: .leading)
            Circle().fill(app.labels.label(for: block).tint.color).frame(width: 10, height: 10)
            Text(block.title).font(label == "いま" ? .headline : .body).lineLimit(1)
            Spacer(minLength: 0)
            Text(Fmt.range(block.start, block.end)).font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func following(_ start: Date) -> PlanBlock? {
        blocks.first { $0.isPending && $0.start > start && $0.end > now }
    }
}

/// 「今日」から開く、カレンダーの出し方をえらぶ画面
private struct CalendarSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            ScrollView { CalendarChoicePage().padding(.top, 32).frame(maxWidth: .infinity, alignment: .leading) }
                .scrollBounceBehavior(.basedOnSize)
            Button("きめる") { dismiss() }.buttonStyle(PillButtonStyle()).accessibilityIdentifier("calendarDone")
        }
        .padding(16)
        .background(Palette.background)
        .countsAsOpenSheet()
    }
}
