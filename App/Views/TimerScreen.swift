import SwiftUI

/// 4 アイランド：「はじめる」を押すと、カードが青いしずくになって画面の上へ吸いこまれる。
struct TimerScreen: View {
    let block: PlanBlock
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case ready, launching, running }
    @State private var phase: Phase = .ready
    @State private var launchedAt = Date.distantPast
    @State private var buttonFrame: CGRect = .zero
    @State private var isButtonSmall = false
    @State private var isCardGone = false
    @State private var isContentUp = false
    @State private var isRingDrawn = false
    @State private var isIslandOpen = false

    var body: some View {
        GeometryReader { geo in
            let island = IslandPlace(safeTop: geo.safeAreaInsets.top, width: geo.size.width)
            ZStack(alignment: .top) {
                Palette.timerBackground
                if phase != .ready {
                    running(topInset: max(geo.safeAreaInsets.top, island.center.y + 26))
                }
                if phase != .running {
                    readyCard.frame(maxHeight: .infinity)
                }
                if phase == .launching {
                    DropletFlight(startedAt: launchedAt, from: CGPoint(x: buttonFrame.midX, y: buttonFrame.midY), to: island.center)
                }
                islandCapsule(island)
                closeButton(top: geo.safeAreaInsets.top, below: island)
            }
            .ignoresSafeArea()
        }
        .background(Palette.timerBackground)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            if app.activeBlock?.id == block.id { showRunning() }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: isIslandOpen) { _, open in open && phase == .launching }
    }

    private func closeButton(top: CGFloat, below island: IslandPlace) -> some View {
        HStack {
            IconButton(symbol: "chevron.down", label: "とじる") { dismiss() }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, max(top, island.center.y + 26))
    }

    // MARK: はじめる前

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("つぎの予定").font(.footnote).foregroundStyle(Palette.tertiary)
                Text(block.title).font(.title2.bold())
                Text("\(Fmt.range(block.start, block.end))・\(Fmt.duration(block.plannedDuration))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            Button(action: launch) {
                Text("はじめる")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .opacity(isButtonSmall ? 0 : 1)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxWidth: isButtonSmall ? 50 : .infinity)
                    .frame(height: 50)
                    .background(Palette.actual, in: .capsule)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .opacity(phase == .launching && isCardGone ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { buttonFrame = $0 }
            .accessibilityIdentifier("startTimer")
        }
        .padding(20)
        .frame(maxWidth: 420)
        .background(Palette.track, in: .rect(cornerRadius: 24))
        .padding(.horizontal, 16)
        .opacity(isCardGone ? 0 : 1)
        .scaleEffect(isCardGone ? 0.92 : 1)
        .offset(y: isCardGone ? 24 : 0)
    }

    private func launch() {
        guard phase == .ready else { return }
        app.startTimer(block)
        guard !reduceMotion else {
            showRunning()
            return
        }
        phase = .launching
        launchedAt = Date().addingTimeInterval(0.25)
        withAnimation(.timingCurve(0.6, 0, 0.2, 1, duration: 0.28)) { isButtonSmall = true }
        withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: 0.35).delay(0.2)) { isCardGone = true }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.25 + DropletFlight.duration * 0.9)) { isIslandOpen = true }
        withAnimation(.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.7).delay(1.25)) { isContentUp = true }
        withAnimation(.timingCurve(0.25, 0.8, 0.3, 1, duration: 1.2).delay(1.4)) { isRingDrawn = true }
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            phase = .running
        }
    }

    private func showRunning() {
        phase = .running
        isContentUp = true
        isRingDrawn = true
        isIslandOpen = true
    }

    // MARK: 計っている間

    private func running(topInset: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: app.isPaused ? 60 : 1)) { _ in
            let now = AppClock.now
            let remaining = app.remaining(at: now)
            let isOver = remaining < 0
            let fraction = block.plannedDuration > 0 ? max(0, min(1, remaining / block.plannedDuration)) : 0
            ScrollView {
                VStack(spacing: 32) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.isPaused ? "一時停止中" : "いまの予定").font(.subheadline).foregroundStyle(Palette.tertiary)
                        Text(block.title).font(.largeTitle.bold()).lineLimit(2).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ZStack {
                        Circle().stroke(Palette.track, lineWidth: 12)
                        Circle()
                            .trim(from: 0, to: isRingDrawn ? (isOver ? 1 : fraction) : 0)
                            .stroke(isOver ? Palette.over : Palette.actual, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 4) {
                            Text((isOver ? "+" : "") + Fmt.countdown(remaining))
                                .font(.system(size: 56, weight: .bold).monospacedDigit())
                                .foregroundStyle(isOver ? Palette.over : .white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .accessibilityIdentifier("countdown")
                            Text(isOver ? "予定よりのびています" : "\(Fmt.time(now.addingTimeInterval(remaining))) まで")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.tertiary)
                        }
                        .padding(.horizontal, 20)
                    }
                    .frame(width: 240, height: 240)

                    if let end = app.projectedEnd(now: now) {
                        Text("このままなら \(Fmt.time(end)) に終わります")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                    }
                    HStack(spacing: 12) {
                        Button(app.isPaused ? "つづける" : "一時停止") { app.togglePause() }
                            .buttonStyle(PillButtonStyle(background: Palette.track))
                        Button("おわる", action: finish).buttonStyle(PillButtonStyle())
                            .accessibilityIdentifier("finishTimer")
                    }
                    if app.settings.focusHintOn {
                        Label("コントロールセンターで集中モードをオンにすると、通知が静かになります。", systemImage: "moon.fill")
                            .font(.footnote).foregroundStyle(Palette.secondary)
                    }
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 16)
                .padding(.top, topInset + 60)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .opacity(isContentUp ? 1 : 0)
        .offset(y: isContentUp ? 0 : 40)
    }

    private func finish() {
        app.finishTimer()
        let shouldWrap = app.canWrap() && !app.hasWrappedToday
        dismiss()
        guard shouldWrap else { return }
        // タイマーの画面が閉じきってから「おつかれさまでした」を出す
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            app.isShowingWrap = true
        }
    }

    // MARK: 画面の上の黒いカプセル

    /// 本物のダイナミックアイランドは、アプリを開いている間は出ない。
    /// なので同じ場所に同じ形を描いて、左右に輪と残り時間を出す。
    private func islandCapsule(_ island: IslandPlace) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = app.remaining(at: AppClock.now)
            let isOver = remaining < 0
            Capsule()
                .fill(.black)
                .overlay {
                    HStack {
                        ZStack {
                            Circle().stroke(Palette.runningTrack, lineWidth: 3)
                            Circle()
                                .trim(from: 0, to: isOver ? 1 : remaining / max(block.plannedDuration, 1))
                                .stroke(isOver ? Palette.over : Palette.actualBright, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 16, height: 16)
                        Spacer()
                        Text((isOver ? "+" : "") + Fmt.countdown(remaining))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isOver ? Palette.over : Palette.actualText)
                            .fixedSize()
                    }
                    .padding(.horizontal, 12)
                    .opacity(isIslandOpen ? 1 : 0)
                }
                .frame(width: isIslandOpen ? 262 : 126, height: 37)
                .opacity(island.isHardware || isIslandOpen ? 1 : 0)
        }
        .position(island.center)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// ダイナミックアイランドの場所。ない機種では、安全な範囲のすぐ下に同じ形を出す。
private struct IslandPlace {
    let center: CGPoint
    let isHardware: Bool

    init(safeTop: CGFloat, width: CGFloat) {
        isHardware = UIDevice.current.userInterfaceIdiom == .phone && safeTop >= 55
        center = CGPoint(x: width / 2, y: isHardware ? safeTop / 2 : safeTop + 24)
    }
}

/// 青いしずくが上がってアイランドにくっつく動き。にじませてから境目を立てると、水のようにつながって見える。
private struct DropletFlight: View {
    static let duration = 0.95
    let startedAt: Date
    let from: CGPoint
    let to: CGPoint

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSince(startedAt) / Self.duration
            Canvas { context, _ in
                guard time < 1.25 else { return }
                context.addFilter(.alphaThreshold(min: 0.5, color: Palette.actual))
                context.addFilter(.blur(radius: 7))
                context.drawLayer { layer in
                    layer.fill(Capsule().path(in: CGRect(x: to.x - 60, y: to.y - 16, width: 120, height: 32)), with: .color(.white))
                    drop(in: layer, size: 50, time: time)
                    drop(in: layer, size: 34, time: time - 0.06)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drop(in layer: GraphicsContext, size: CGFloat, time: Double) {
        let clamped = max(0, min(1, time))
        let progress = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.5, y: 0), endControlPoint: UnitPoint(x: 0.3, y: 1)).value(at: clamped)
        let y = from.y + (to.y - from.y) * progress
        // 速い時は縦にのび、着いたら小さくなって吸いこまれる
        let stretch = sin(clamped * .pi)
        let shrink = time > 1 ? max(0, 1 - (time - 1) * 5) : 1
        let width = size * (1 - 0.25 * stretch) * shrink
        let height = size * (1 + 0.4 * stretch) * shrink
        layer.fill(Ellipse().path(in: CGRect(x: from.x - width / 2, y: y - height / 2, width: width, height: height)), with: .color(.white))
    }
}
