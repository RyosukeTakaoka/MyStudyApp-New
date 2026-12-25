import SwiftUI

/// 5 おつかれさま：予定のかけらがうず巻いて輪になり、紙ふぶきがはじける。動くのは1日に1回だけ。
struct WrapView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt: Date?
    @State private var isBig = false
    @State private var isGreeting = false
    @State private var isDetail = false
    @State private var burst = false

    private let greeting = Array("おつかれさまでした")

    var body: some View {
        let now = AppClock.now
        let blocks = app.todayBlocks
        let stats = app.store.stats(blocks, now: now)
        let percent = stats.percent ?? 0
        ScrollView {
            VStack(spacing: 24) {
                HStack {
                    Text("\(Fmt.dayWithWeekday(now)) \(Fmt.time(now))")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.tertiary)
                    Spacer()
                    IconButton(symbol: "xmark", label: "とじる") { dismiss() }
                }
                ring(percent: percent, over: stats)
                HStack(spacing: 0) {
                    ForEach(greeting.indices, id: \.self) { index in
                        Text(String(greeting[index]))
                            .opacity(isGreeting ? 1 : 0)
                            .offset(y: isGreeting ? 0 : 24)
                            .animation(motion(.spring(response: 0.4, dampingFraction: 0.5), delay: Double(index) * 0.06), value: isGreeting)
                    }
                }
                .font(.largeTitle.bold())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("おつかれさまでした")
                .accessibilityAddTraits(.isHeader)

                HStack(alignment: .top, spacing: 12) {
                    figure("実際", Fmt.duration(stats.actual))
                    figure("のびた", stats.over >= 60 ? Fmt.over(stats.over) : "なし", color: stats.over >= 60 ? Palette.over : .white)
                    figure("いちばん", longest(blocks, now: now))
                }
                .opacity(isDetail ? 1 : 0)
                .offset(y: isDetail ? 0 : 12)
                Button("今週のふりかえりを見る") {
                    app.tab = .review
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(background: Palette.card))
                .opacity(isDetail ? 1 : 0)
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .sensoryFeedback(.success, trigger: burst)
        .onAppear(perform: play)
    }

    private func play() {
        guard !isBig else { return }
        let playsMotion = !reduceMotion && !app.hasWrappedToday
        app.settings.lastWrapDay = AppClock.now
        guard playsMotion else {
            isBig = true
            isGreeting = true
            isDetail = true
            return
        }
        startedAt = Date().addingTimeInterval(0.3)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.5).delay(3)) { isBig = true }
        withAnimation(.easeOut(duration: 0.6).delay(4.4)) { isDetail = true }
        Task {
            try? await Task.sleep(for: .seconds(3))
            burst = true
            try? await Task.sleep(for: .seconds(0.5))
            isGreeting = true
            try? await Task.sleep(for: .seconds(2.5))
            startedAt = nil
        }
    }

    private func motion(_ animation: Animation, delay: Double) -> Animation? {
        startedAt == nil ? nil : animation.delay(delay)
    }

    private func ring(percent: Int, over stats: PlanStats) -> some View {
        ZStack {
            TimelineView(.animation(paused: startedAt == nil)) { timeline in
                let time = startedAt.map { timeline.date.timeIntervalSince($0) } ?? 99
                Canvas { context, size in
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    drawDashes(context, percent: percent, stats: stats, time: time)
                    drawConfetti(context, time: time)
                }
            }
            // 輪の外から飛んでくるかけらが切れないように、描く範囲だけ広げる
            .padding(-240)
            .allowsHitTesting(false)
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("\(percent)").font(.system(size: 56, weight: .bold).monospacedDigit())
                    Text("%").font(.title2.bold())
                }
                Text("予定のうちできた").font(.subheadline).foregroundStyle(Palette.tertiary)
            }
            .scaleEffect(isBig ? 1 : 0.3)
            .opacity(isBig ? 1 : 0)
        }
        .frame(width: 260, height: 260)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("予定の\(percent)%をできました")
    }

    private static let count = 30

    private func drawDashes(_ context: GraphicsContext, percent: Int, stats: PlanStats, time: Double) {
        let filled = Int((Double(percent) / 100 * Double(Self.count)).rounded())
        let overShare = stats.actual > 0 ? stats.over / stats.actual : 0
        let orange = stats.over >= 60 ? max(1, Int((overShare * Double(filled)).rounded())) : 0
        let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.25, y: 1))
        // 集まったあと、くるっと回って止まる
        let spin: Double = switch time {
        case ..<2.3: -30
        case ..<2.8: -30 + 38 * UnitCurve.easeInOut.value(at: (time - 2.3) / 0.5)
        case ..<3.2: 8 - 8 * UnitCurve.easeInOut.value(at: (time - 2.8) / 0.4)
        default: 0
        }
        for index in 0..<Self.count {
            let angle = Double(index) * 360 / Double(Self.count)
            var layer = context
            guard index < filled else {
                layer.rotate(by: .degrees(angle + spin))
                layer.fill(Path(roundedRect: CGRect(x: -5, y: -120, width: 10, height: 22), cornerRadius: 5), with: .color(Palette.track))
                continue
            }
            let local = max(0, min(1, (time - Double(index) * 0.025) / 2))
            let progress = curve.value(at: local)
            layer.opacity = min(1, local * 5)
            layer.rotate(by: .degrees(angle + spin - 540 * (1 - progress)))
            layer.translateBy(x: 0, y: -109 - 220 * (1 - progress))
            let scale = 1 + 0.6 * (1 - progress)
            layer.scaleBy(x: scale, y: scale)
            let isOrange = index >= filled / 3 && index < filled / 3 + orange
            layer.fill(Path(roundedRect: CGRect(x: -5, y: -11, width: 10, height: 22), cornerRadius: 5),
                       with: .color(isOrange ? Palette.over : Palette.actual))
        }
    }

    private static let confettiColors = [Palette.actual, Palette.actualText, Palette.over, Color.white]
    /// 向き・飛ぶ距離・回り方
    private static let confetti: [(angle: Double, distance: Double, turn: Double)] = [
        (120, 169, -148), (202, 180, -121), (46, 154, -190), (205, 185, -52), (30, 164, 66), (274, 173, -59),
        (88, 156, -66), (109, 151, 128), (133, 167, -101), (84, 169, -52), (321, 196, -10), (44, 188, -28),
        (343, 174, 59), (150, 161, -74), (242, 167, -155), (280, 169, -197), (12, 190, 90), (300, 158, 120),
        (170, 176, 45), (225, 192, 140), (65, 199, -80), (355, 155, 20), (258, 187, -35), (185, 150, 75),
    ]

    private func drawConfetti(_ context: GraphicsContext, time: Double) {
        let local = (time - 2.7) / 2
        guard local > 0, local < 1 else { return }
        let out = 1 - pow(1 - local, 3)
        for (index, piece) in Self.confetti.enumerated() {
            var layer = context
            layer.opacity = local < 0.6 ? 1 : (1 - local) / 0.4
            // 最後は少しだけ下へ落ちる
            layer.translateBy(x: 0, y: 60 * local * local)
            layer.rotate(by: .degrees(piece.angle))
            layer.translateBy(x: 0, y: -piece.distance * out)
            layer.rotate(by: .degrees(piece.turn * out))
            layer.fill(Path(roundedRect: CGRect(x: -3, y: -5, width: 6, height: 10), cornerRadius: 2),
                       with: .color(Self.confettiColors[index % Self.confettiColors.count]))
        }
    }

    private func figure(_ title: String, _ value: String, color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.footnote).foregroundStyle(Palette.tertiary)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func longest(_ blocks: [PlanBlock], now: Date) -> String {
        blocks.filter { !$0.sessions.isEmpty }.max { $0.actualDuration(at: now) < $1.actualDuration(at: now) }?.title ?? "—"
    }
}
