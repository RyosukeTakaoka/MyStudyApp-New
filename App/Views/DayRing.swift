import SwiftUI
import UIKit

/// 24時間の円。外側の太い輪が実際、内側の細い輪が予定。なぞると、その時刻に何をしていたかが出る。
struct DayRing: View {
    let day: Date
    let blocks: [PlanBlock]
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// なぞっている時刻（0時からの分）。指を離しても残す。nil なら、なぞっていない。
    @State private var finger: Double?
    @State private var isOnPlan = false
    @State private var nowTaps = 0

    private struct Hit {
        var actuals: [RingSegment] = []
        var plan: RingSegment?
        var key: String { (actuals.map(\.id) + [plan?.id].compactMap { $0 }).map(\.uuidString).joined() }
    }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = AppClock.now
            let isToday = Cal.isSameDay(day, now)
            let nowMinute = isToday ? now.timeIntervalSince(day) / 60 : nil
            let plans = planSegments
            let actuals = actualSegments(now: now)
            let hit = finger.map { find($0, plans: plans, actuals: actuals) }
            VStack(spacing: 12) {
                readout(finger ?? nowMinute, plans: plans, actuals: actuals, isToday: isToday)
                chart(plans: plans, actuals: actuals, hit: hit, now: now, nowMinute: nowMinute)
                    .frame(maxWidth: 380)
                    .frame(maxWidth: .infinity)
                legend(isToday: isToday)
            }
            // 区切りが変わったら、軽くふるえる
            .sensoryFeedback(.selection, trigger: hit?.key) { _, new in new != nil }
        }
        .padding(16)
        .card()
        .onChange(of: day) { finger = nil }
    }

    // MARK: 区間

    private var planSegments: [RingSegment] {
        blocks.timed.compactMap { block in
            RingMath.clipped(block.start, block.end, to: day).map {
                RingSegment(id: block.id, title: block.title, tint: app.labels.label(for: block).tint, start: $0.start, end: $0.end)
            }
        }
    }

    private func actualSegments(now: Date) -> [RingSegment] {
        let sessions = blocks.flatMap { block in block.sessions.map { (block: block, session: $0) } }
        let lanes = ScheduleEngine.lanes(sessions.map { Slot(id: $0.session.id, start: $0.session.start, end: max($0.session.end ?? now, $0.session.start), isPending: false) })
        return sessions.compactMap { item in
            RingMath.clipped(item.session.start, item.session.end ?? now, to: day).map {
                RingSegment(id: item.session.id, title: item.block.title, tint: app.labels.label(for: item.block).tint,
                            start: $0.start, end: $0.end, lane: lanes[item.session.id]?.lane ?? 0)
            }
        }
        .sorted { $0.start < $1.start }
    }

    private func find(_ minute: Double, plans: [RingSegment], actuals: [RingSegment]) -> Hit {
        func contains(_ segment: RingSegment) -> Bool { segment.start <= minute && minute < segment.end }
        return Hit(actuals: actuals.filter(contains).sorted { $0.lane < $1.lane }, plan: plans.first(where: contains))
    }

    // MARK: 円の上の文字（いつも同じ行数にして、なぞっても円が動かないようにする）

    private func readout(_ minute: Double?, plans: [RingSegment], actuals: [RingSegment], isToday: Bool) -> some View {
        let hit = minute.map { find($0, plans: plans, actuals: actuals) }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(minute.map(RingMath.clock) ?? "--:--")
                    .font(.system(size: 30, weight: .bold).monospacedDigit())
                    .foregroundStyle(minute == nil ? Palette.secondary : .primary)
                    .accessibilityIdentifier("ringTime")
                if finger == nil, isToday {
                    Text("いま").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.over)
                }
                Spacer(minLength: 0)
                if finger != nil {
                    Button(isToday ? "いまに戻す" : "元に戻す", systemImage: "arrow.counterclockwise") { release() }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(Palette.fill, in: .capsule)
                        .contentShape(.capsule.inset(by: -5))
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ringReset")
                } else {
                    Text("円をなぞると時刻が動きます").font(.caption).foregroundStyle(Palette.secondary)
                }
            }
            .frame(minHeight: 44)
            line("実際", hit?.actuals.first, more: max(0, (hit?.actuals.count ?? 0) - 1), empty: minute == nil ? "—" : "なし")
            line("予定", hit?.plan, more: 0, empty: minute == nil ? "—" : "なし")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ name: String, _ segment: RingSegment?, more: Int, empty: String) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
            if let segment {
                Circle().fill(segment.tint.color).frame(width: 8, height: 8)
                Text(segment.title + (more > 0 ? " ほか\(more)件" : "")).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text("\(RingMath.clock(segment.start))〜\(RingMath.clock(segment.end))・\(Fmt.duration(minutes: segment.minutes))")
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary).layoutPriority(1)
            } else {
                Text(empty).font(.subheadline).foregroundStyle(Palette.secondary)
                Spacer(minLength: 0)
            }
        }
        .lineLimit(1)
        .frame(minHeight: 22)
        .accessibilityElement(children: .combine)
    }

    private func legend(isToday: Bool) -> some View {
        HStack(spacing: 16) {
            Text("外 実際").foregroundStyle(.primary)
            Text("内 予定").foregroundStyle(Palette.secondary)
            Button {
                app.reviewDay = Cal.startOfDay(AppClock.now)
                nowTaps += 1
                release()
            } label: {
                Text("線 いま").fontWeight(.semibold).foregroundStyle(Palette.over)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Palette.fill, in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("いまの時刻へ")
            .sensoryFeedback(.impact, trigger: nowTaps)
        }
        .font(.caption)
    }

    private func release() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { finger = nil }
    }

    // MARK: 円

    private func chart(plans: [RingSegment], actuals: [RingSegment], hit: Hit?, now: Date, nowMinute: Double?) -> some View {
        let laneCount = (actuals.map(\.lane).max() ?? 0) + 1
        let selected = isOnPlan ? (hit?.plan?.id ?? hit?.actuals.first?.id) : (hit?.actuals.first?.id ?? hit?.plan?.id)
        let focus = app.focusTime(on: day, now: now)
        return GeometryReader { geo in
            let ring = RingLayout(size: geo.size, laneCount: laneCount)
            let knob = finger.map { ring.point(ring.outer + 6, $0) }
            ZStack {
                Canvas { context, _ in draw(context, ring: ring, plans: plans, actuals: actuals, selected: selected, nowMinute: nowMinute) }
                // なぞっている間は、まん中にも時刻と名前を出す
                VStack(spacing: 2) {
                    Text(finger == nil ? Fmt.dayWithWeekday(day) : isOnPlan ? "予定" : "実際").font(.caption.weight(.semibold))
                    Text(finger.map(RingMath.clock) ?? Fmt.duration(focus)).font(.title3.bold().monospacedDigit())
                    Text(finger == nil ? "集中した時間" : (isOnPlan ? hit?.plan?.title : hit?.actuals.first?.title) ?? "なし")
                        .font(.caption2).foregroundStyle(Palette.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: ring.planInner * 1.6)
                if let finger, let knob {
                    Path { path in
                        path.move(to: ring.point(ring.planInner * 0.8, finger))
                        path.addLine(to: knob)
                    }
                    .stroke(Color.primary.opacity(0.8), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    Circle().fill(Color.primary).frame(width: 14, height: 14).position(knob)
                }
                RingTouch(knob: knob, accepts: { point in
                    let radius = ring.radius(of: point)
                    return radius > ring.planInner * 0.6 && radius < ring.outer + 22
                }, onMove: { point in
                    let radius = ring.radius(of: point)
                    // まん中の近くは向きが決まらない
                    guard radius > 12 else { return }
                    isOnPlan = radius < ring.inner - 2
                    finger = min(ring.minute(at: point), 1439)
                })
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Fmt.dayWithWeekday(day))の24時間。集中した時間は\(Fmt.duration(focus))")
        .accessibilityValue(finger.map { minute in
            let hit = find(minute, plans: plans, actuals: actuals)
            return "\(RingMath.clock(minute))、実際 \(hit.actuals.first?.title ?? "なし")、予定 \(hit.plan?.title ?? "なし")"
        } ?? "")
        // VoiceOver では、上下のスワイプで15分ずつ動かす
        .accessibilityAdjustableAction { direction in
            finger = min(max((finger ?? nowMinute ?? 0) + (direction == .increment ? 15 : -15), 0), 1439)
        }
        .accessibilityIdentifier("dayRing")
    }

    private func draw(_ context: GraphicsContext, ring: RingLayout, plans: [RingSegment], actuals: [RingSegment], selected: UUID?, nowMinute: Double?) {
        context.fill(ring.band(ring.inner, ring.outer, 0, 1440), with: .color(Palette.line))
        context.fill(ring.band(ring.planInner, ring.planOuter, 0, 1440), with: .color(Palette.line))

        for segment in plans {
            let isSelected = segment.id == selected
            let path = ring.band(ring.planInner, ring.planOuter, segment.start, segment.end)
            context.fill(path, with: .color(segment.tint.color.opacity(isSelected ? 0.7 : selected == nil ? 0.5 : 0.25)))
            context.stroke(path, with: .color(isSelected ? .primary : Palette.card), lineWidth: isSelected ? 2.5 : 1)
        }
        for hour in 0..<24 {
            var path = Path()
            path.move(to: ring.point(ring.planInner, Double(hour * 60)))
            path.addLine(to: ring.point(ring.outer, Double(hour * 60)))
            context.stroke(path, with: .color(Palette.secondary.opacity(hour % 6 == 0 ? 0.4 : 0.18)), lineWidth: hour % 6 == 0 ? 1 : 0.5)
        }
        for segment in actuals {
            let isSelected = segment.id == selected
            let radii = ring.lane(segment.lane)
            let path = ring.band(radii.inner, radii.outer, segment.start, segment.end)
            context.fill(path, with: .color(segment.tint.solid.opacity(selected == nil || isSelected ? 1 : 0.4)))
            context.stroke(path, with: .color(isSelected ? .primary : Palette.card), lineWidth: isSelected ? 2.5 : 1.5)
            // 輪の太さに入る文字数だけ書く
            let letters = min(6, Int((radii.outer - radii.inner - 4) / 12))
            if segment.end - segment.start >= 45, letters >= 2 {
                context.draw(Text(String(segment.title.prefix(letters))).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white),
                             at: ring.point((radii.inner + radii.outer) / 2, (segment.start + segment.end) / 2))
            }
        }
        if let nowMinute {
            var path = Path()
            path.move(to: ring.point(ring.planInner * 0.8, nowMinute))
            path.addLine(to: ring.point(ring.outer + 5, nowMinute))
            context.stroke(path, with: .color(Palette.over), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        for hour in 1...24 {
            context.draw(Text("\(hour)").font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.secondary),
                         at: ring.point(ring.outer + 12, Double(hour * 60)))
        }
    }
}

/// 円のどこに何を描くか。描く時と、指の場所を時刻に直す時で、同じ計算を使う。
private struct RingLayout {
    let center: CGPoint
    let outer: CGFloat
    let inner: CGFloat
    let planOuter: CGFloat
    let planInner: CGFloat
    private let laneWidth: CGFloat

    init(size: CGSize, laneCount: Int) {
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        // 外側に、時刻の数字の分をあける
        outer = max(40, min(size.width, size.height) / 2 - 22)
        planInner = outer * 0.48
        planOuter = planInner + (outer - planInner) * 0.28
        inner = planOuter + 3
        laneWidth = (outer - inner) / CGFloat(max(1, laneCount))
    }

    func point(_ radius: CGFloat, _ minute: Double) -> CGPoint {
        let angle = Self.angle(minute).radians
        return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    func radius(of point: CGPoint) -> CGFloat { hypot(point.x - center.x, point.y - center.y) }

    func minute(at point: CGPoint) -> Double { RingMath.minute(dx: point.x - center.x, dy: point.y - center.y) }

    func lane(_ index: Int) -> (inner: CGFloat, outer: CGFloat) {
        let edge = outer - CGFloat(index) * laneWidth
        return (edge - laneWidth, edge)
    }

    func band(_ inner: CGFloat, _ outer: CGFloat, _ from: Double, _ to: Double) -> Path {
        Path { path in
            path.addArc(center: center, radius: outer, startAngle: Self.angle(from), endAngle: Self.angle(to), clockwise: false)
            path.addArc(center: center, radius: inner, startAngle: Self.angle(to), endAngle: Self.angle(from), clockwise: true)
            path.closeSubpath()
        }
    }

    /// 上が0時、時計回り
    private static func angle(_ minute: Double) -> Angle { .degrees(minute / 1440 * 360 - 90) }
}

/// 円の上の指を受けとる、透明な部品。円は上下に動く画面の中にあるので、上下にはらった時は画面にゆずる。
/// 時刻が動くのは、輪をタップした時・少し止めてから動かした時・横に動かした時・針の先のまるをつかんだ時。
private struct RingTouch: UIViewRepresentable {
    let knob: CGPoint?
    let accepts: (CGPoint) -> Bool
    let onMove: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let action = #selector(Coordinator.handle(_:))
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: action)
        press.minimumPressDuration = 0.15
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: action)
        pan.maximumNumberOfTouches = 1
        for gesture in [press, pan, UITapGestureRecognizer(target: context.coordinator, action: action)] {
            gesture.delegate = context.coordinator
            view.addGestureRecognizer(gesture)
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.parent = self }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: RingTouch

        init(_ parent: RingTouch) { self.parent = parent }

        @objc func handle(_ gesture: UIGestureRecognizer) {
            switch gesture.state {
            case .began, .changed, .ended: parent.onMove(gesture.location(in: gesture.view))
            default: break
            }
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            parent.accepts(touch.location(in: gesture.view))
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let moved = pan.translation(in: pan.view)
            if abs(moved.x) > abs(moved.y) { return true }
            guard let knob = parent.knob else { return false }
            let place = pan.location(in: pan.view)
            return hypot(place.x - moved.x - knob.x, place.y - moved.y - knob.y) < 30
        }

        /// 画面のスクロールは、上の動きが「自分ではない」と決まるまで待つ
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            gesture is UIPanGestureRecognizer && other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
