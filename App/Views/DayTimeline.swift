import SwiftUI
import UIKit

/// 少し押さえてから動かす指の動き。すぐ動かした時はスクロールになる。
struct HoldDragGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onBegan: () -> Void
    let onMoved: (CGFloat) -> Void
    let onEnded: () -> Void

    final class Coordinator { var startY: CGFloat = 0 }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.18
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let y = recognizer.location(in: nil).y
        switch recognizer.state {
        case .began:
            context.coordinator.startY = y
            onBegan()
        case .changed:
            onMoved(y - context.coordinator.startY)
        case .ended, .cancelled, .failed:
            onEnded()
        default:
            break
        }
    }
}

/// 日の画面。左に予定、右に実際。予定を指でずらすと、うしろの予定が押される。
struct DayTimeline: View {
    let day: Date
    let onEdit: (PlanBlock) -> Void

    private struct Drag {
        let id: UUID
        var offset: CGFloat = 0
        var delta: TimeInterval = 0
    }
    private struct LastShift {
        let blockIDs: [UUID]
        let delta: TimeInterval
    }

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: Drag?
    @State private var lastShift: LastShift?
    /// 開いた時に、実際の時間が上からたまる動きが済んだか
    @State private var isInked = false

    private let hourHeight: CGFloat = 120
    private let labelWidth: CGFloat = 68

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let now = AppClock.now
            let blocks = app.store.blocks(on: day)
            let hours = hourRange(blocks, now: now)
            let hasActual = blocks.contains { !$0.sessions.isEmpty }
            VStack(spacing: 0) {
                if hasActual { columnTitles }
                ScrollViewReader { proxy in
                    ScrollView {
                        GeometryReader { geo in
                            timeline(blocks, hours: hours, hasActual: hasActual, width: geo.size.width, now: now)
                        }
                        .frame(height: CGFloat(hours.count) * hourHeight + 16)
                        .overlay(alignment: .top) { anchors(hours) }
                        .padding(.top, 8)
                    }
                    .onAppear { proxy.scrollTo("top-\(firstVisibleHour(blocks, now: now, hours: hours))", anchor: .top) }
                    .safeAreaInset(edge: .bottom) { statusCard(blocks, now: now) }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: drag?.delta) { _, new in new != nil }
        .onAppear(perform: playInk)
    }

    private var columnTitles: some View {
        HStack(spacing: 8) {
            Text("予定").frame(maxWidth: .infinity, alignment: .leading)
            Text("実際").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Palette.secondary)
        .padding(.leading, labelWidth + 8)
        .padding(.trailing, 16)
        .padding(.bottom, 4)
    }

    // MARK: 時間の計算

    private func hourRange(_ blocks: [PlanBlock], now: Date) -> Range<Int> {
        let first = blocks.map { Int($0.start.timeIntervalSince(day) / 3600) }.min() ?? 8
        let last = blocks.map { Int(($0.end.timeIntervalSince(day) / 3600).rounded(.up)) }.max() ?? 22
        // ずらして夜おそくなった分も見えるように、最後は27時まで広げる
        return max(0, min(first - 1, 7))..<min(28, max(last + 1, 24))
    }

    private func firstVisibleHour(_ blocks: [PlanBlock], now: Date, hours: Range<Int>) -> Int {
        let target = Cal.isSameDay(day, now) ? now : (blocks.first?.start ?? Cal.time(9 * 60, on: day))
        return max(hours.lowerBound, min(Int(target.timeIntervalSince(day) / 3600) - 1, hours.upperBound - 1))
    }

    private func y(_ date: Date, _ hours: Range<Int>) -> CGFloat {
        CGFloat(date.timeIntervalSince(day) / 3600 - Double(hours.lowerBound)) * hourHeight
    }

    private func height(_ duration: TimeInterval) -> CGFloat {
        max(24, CGFloat(duration / 3600) * hourHeight)
    }

    private func anchors(_ hours: Range<Int>) -> some View {
        VStack(spacing: 0) {
            ForEach(hours, id: \.self) { Color.clear.frame(height: hourHeight).id("top-\($0)") }
        }
        .allowsHitTesting(false)
    }

    // MARK: 中身

    @ViewBuilder
    private func timeline(_ blocks: [PlanBlock], hours: Range<Int>, hasActual: Bool, width: CGFloat, now: Date) -> some View {
        let area = width - labelWidth - 16
        let planWidth = hasActual ? (area - 8) / 2 : area
        let slots = blocks.map(\.slot)
        let lanes = ScheduleEngine.lanes(slots)
        let followers = drag.map { ScheduleEngine.followers(of: $0.id, in: slots) } ?? []

        ZStack(alignment: .topLeading) {
            ForEach(hours, id: \.self) { hour in
                HStack(spacing: 8) {
                    Text("\(hour % 24):00")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 52, alignment: .trailing)
                    Palette.line.frame(height: 1)
                }
                .padding(.trailing, 16)
                .frame(height: 14)
                .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight - 7)
                .accessibilityHidden(true)
            }
            ForEach(blocks) { block in
                let lane = lanes[block.id] ?? (0, 1)
                let laneWidth = (planWidth - CGFloat(lane.count - 1) * 4) / CGFloat(lane.count)
                planBlock(block, blocks: blocks, followerIndex: followers.firstIndex(of: block.id))
                    .frame(width: laneWidth, height: height(block.plannedDuration))
                    .offset(x: labelWidth + CGFloat(lane.lane) * (laneWidth + 4),
                            y: y(block.start, hours) + dragOffset(block, isFollower: followers.contains(block.id)))
                    .animation(pushAnimation(followers.firstIndex(of: block.id)), value: drag?.delta)
                    .zIndex(drag?.id == block.id ? 2 : 0)
            }
            if hasActual {
                actuals(blocks, hours: hours, x: labelWidth + planWidth + 8, width: planWidth, now: now)
            }
            if let drag, let block = blocks.first(where: { $0.id == drag.id }), drag.delta != 0 {
                Capsule()
                    .fill(Palette.actualBright)
                    .frame(width: area + 8, height: 3)
                    .shadow(color: Palette.actualBright, radius: 6)
                    .offset(x: labelWidth - 8, y: y(block.start.addingTimeInterval(drag.delta), hours) - 1.5)
                    .allowsHitTesting(false)
            }
            if Cal.isSameDay(day, now) {
                nowLine.offset(y: y(now, hours) - 6 - (isInked ? 0 : 60))
                    .animation(ink(duration: 2.2, delay: 0.4), value: isInked)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    private var nowLine: some View {
        HStack(spacing: 0) {
            Circle().frame(width: 12, height: 12)
            Rectangle().frame(height: 2)
        }
        .foregroundStyle(Palette.over)
        .padding(.leading, 50)
        .padding(.trailing, 16)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func planBlock(_ block: PlanBlock, blocks: [PlanBlock], followerIndex: Int?) -> some View {
        let isLifted = drag?.id == block.id
        let moves = isLifted || followerIndex != nil
        let start = block.start.addingTimeInterval(moves ? drag?.delta ?? 0 : 0)
        let blockHeight = height(block.plannedDuration)
        return VStack(alignment: .leading, spacing: 0) {
            Text(block.title).font(.footnote.weight(.semibold)).lineLimit(blockHeight < 60 ? 1 : 2)
            if blockHeight >= 48 {
                Text(Fmt.range(start, start.addingTimeInterval(block.plannedDuration)))
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, blockHeight < 32 ? 2 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(
                isLifted ? Palette.actualBright : Palette.planDash,
                style: StrokeStyle(lineWidth: isLifted ? 2 : 1.5, dash: isLifted ? [] : [4, 4])
            )
        }
        .clipShape(.rect(cornerRadius: 10))
        .opacity(block.isPending ? 1 : 0.7)
        .shadow(color: Palette.actual.opacity(isLifted ? 0.45 : 0), radius: 16, y: 12)
        .scaleEffect(isLifted && !reduceMotion ? 1.03 : 1)
        // 短い予定でも44ptで押せるように、さわれる範囲だけ広げる
        .contentShape(Rectangle().inset(by: min(0, (blockHeight - 44) / 2)))
        .onTapGesture { onEdit(block) }
        .gesture(
            HoldDragGesture(
                isEnabled: block.isPending,
                onBegan: { withAnimation(.snappy(duration: 0.2)) { drag = Drag(id: block.id) } },
                onMoved: { moved($0, block: block, blocks: blocks) },
                onEnded: { drop(block, blocks: blocks) }
            )
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("plan-\(block.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(block.isPending ? "上下にスワイプすると15分ずつずらせます" : "")
        .accessibilityAdjustableAction { direction in
            guard block.isPending else { return }
            let raw = direction == .increment ? ScheduleEngine.step : -ScheduleEngine.step
            commit(block, delta: snapped(raw, block: block, blocks: blocks), blocks: blocks)
        }
    }

    // MARK: 2 ずらす

    private func dragOffset(_ block: PlanBlock, isFollower: Bool) -> CGFloat {
        guard let drag else { return 0 }
        if drag.id == block.id { return drag.offset }
        return isFollower ? CGFloat(drag.delta / 3600) * hourHeight : 0
    }

    /// うしろの予定は、近い順に少しずつ遅れて押される
    private func pushAnimation(_ index: Int?) -> Animation? {
        guard let index, !reduceMotion else { return nil }
        return .spring(response: 0.35, dampingFraction: 0.6).delay(Double(min(index, 5)) * 0.09)
    }

    private func snapped(_ raw: TimeInterval, block: PlanBlock, blocks: [PlanBlock]) -> TimeInterval {
        ScheduleEngine.snappedDelta(raw, moving: block.id, in: blocks.map(\.slot),
                                    dayStart: day, dayLimit: day.addingTimeInterval(27 * 3600))
    }

    private func moved(_ offset: CGFloat, block: PlanBlock, blocks: [PlanBlock]) {
        guard drag?.id == block.id else { return }
        let delta = snapped(TimeInterval(offset / hourHeight) * 3600, block: block, blocks: blocks)
        // 指に近い15分の位置へ寄せると、カチッと合う感じになる
        let target = CGFloat(delta / 3600) * hourHeight
        drag?.offset = target + max(-12, min(12, offset - target)) * 0.35
        if drag?.delta != delta { drag?.delta = delta }
    }

    private func drop(_ block: PlanBlock, blocks: [PlanBlock]) {
        guard let drag, drag.id == block.id else { return }
        commit(block, delta: drag.delta, blocks: blocks)
    }

    private func commit(_ block: PlanBlock, delta: TimeInterval, blocks: [PlanBlock]) {
        let ids = [block.id] + ScheduleEngine.followers(of: block.id, in: blocks.map(\.slot))
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7)) {
            drag = nil
            if delta != 0 {
                app.shift(block, by: delta)
                lastShift = LastShift(blockIDs: ids, delta: delta)
            }
        }
    }

    private func undo(_ shift: LastShift, blocks: [PlanBlock]) {
        let starts = blocks.filter { shift.blockIDs.contains($0.id) && $0.isPending }
            .map { ($0.id, $0.start.addingTimeInterval(-shift.delta)) }
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7)) {
            app.store.move(Dictionary(uniqueKeysWithValues: starts), in: blocks)
            app.refreshLiveActivity()
            lastShift = nil
        }
    }

    // MARK: 3 予定と実際

    @ViewBuilder
    private func actuals(_ blocks: [PlanBlock], hours: Range<Int>, x: CGFloat, width: CGFloat, now: Date) -> some View {
        let pieces = actualPieces(blocks, now: now)
        ForEach(Array(pieces.enumerated()), id: \.element.id) { index, piece in
            VStack(alignment: .leading, spacing: 0) {
                if piece.isOver {
                    Text(Fmt.over(piece.end.timeIntervalSince(piece.start))).font(.caption.weight(.semibold).monospacedDigit())
                } else {
                    Text(piece.title).font(.footnote.weight(.semibold)).lineLimit(1)
                    if height(piece.end.timeIntervalSince(piece.start)) >= 48 {
                        Text(piece.isRunning ? "\(Fmt.time(piece.start))〜いま" : Fmt.range(piece.start, piece.end))
                            .font(.caption.monospacedDigit()).foregroundStyle(Palette.onActual)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, piece.isOver ? 2 : 6)
            .foregroundStyle(piece.isOver ? Palette.onOver : .white)
            .frame(width: width, height: max(6, CGFloat(piece.end.timeIntervalSince(piece.start) / 3600) * hourHeight), alignment: .topLeading)
            .background(piece.isOver ? Palette.over : Palette.actual)
            .clipShape(.rect(topLeadingRadius: piece.joinsAbove ? 0 : 10, bottomLeadingRadius: piece.joinsBelow ? 0 : 10,
                             bottomTrailingRadius: piece.joinsBelow ? 0 : 10, topTrailingRadius: piece.joinsAbove ? 0 : 10))
            .scaleEffect(y: isInked ? 1 : 0, anchor: .top)
            .animation(ink(duration: 0.7, delay: 0.35 * Double(min(index, 5))), value: isInked)
            .offset(x: x, y: y(piece.start, hours))
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
    }

    private struct ActualPiece: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isOver: Bool
        let isRunning: Bool
        var joinsAbove = false
        var joinsBelow = false
    }

    /// 予定の長さまでは青、それをこえた分はオレンジに分ける
    private func actualPieces(_ blocks: [PlanBlock], now: Date) -> [ActualPiece] {
        blocks.flatMap { block -> [ActualPiece] in
            var budget = block.plannedDuration
            return block.sessions.sorted { $0.start < $1.start }.flatMap { session -> [ActualPiece] in
                let end = session.end ?? now
                let length = max(0, end.timeIntervalSince(session.start))
                let inPlan = min(length, max(0, budget))
                budget -= length
                let border = session.start.addingTimeInterval(inPlan)
                let hasOver = length - inPlan >= 60
                var pieces: [ActualPiece] = []
                if inPlan > 0 {
                    pieces.append(ActualPiece(id: "\(session.id)-plan", title: block.title, start: session.start, end: border,
                                              isOver: false, isRunning: session.end == nil && !hasOver, joinsBelow: hasOver))
                }
                if hasOver {
                    pieces.append(ActualPiece(id: "\(session.id)-over", title: block.title, start: border, end: end,
                                              isOver: true, isRunning: session.end == nil, joinsAbove: inPlan > 0))
                }
                return pieces
            }
        }
    }

    private func playInk() {
        guard !isInked else { return }
        if app.didPlayPlanActual || reduceMotion || !Cal.isSameDay(day, AppClock.now) {
            isInked = true
        } else {
            app.didPlayPlanActual = true
            DispatchQueue.main.async { isInked = true }
        }
    }

    private func ink(duration: Double, delay: Double) -> Animation? {
        reduceMotion ? nil : .timingCurve(0.25, 0.8, 0.3, 1, duration: duration).delay(delay)
    }

    // MARK: 下のカード

    @ViewBuilder
    private func statusCard(_ blocks: [PlanBlock], now: Date) -> some View {
        let delta = drag?.delta ?? lastShift?.delta ?? 0
        if delta != 0, let end = previewEnd(blocks) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(delta > 0 ? "うしろの予定も\(Fmt.duration(delta))ずれました" : "\(Fmt.duration(-delta))早まりました")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                    HStack(spacing: 4) {
                        RollingText(text: Fmt.time(end), size: 17, height: 22).accessibilityIdentifier("shiftedEnd")
                        Text("に終わります").font(.headline)
                    }
                }
                Spacer(minLength: 0)
                if drag == nil, let lastShift {
                    Button("もどす") { undo(lastShift, blocks: blocks) }
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
                if delta > 0 { OverChip(text: Fmt.over(delta)) }
            }
            .statusCardStyle()
        } else if let percent = app.store.stats(blocks, now: now).percent {
            VStack(alignment: .leading, spacing: 2) {
                Text(Cal.isSameDay(day, now) ? "ここまでのぶん" : Fmt.dayWithWeekday(day))
                    .font(.footnote).foregroundStyle(Palette.secondary)
                HStack(spacing: 4) {
                    Text("予定の")
                    RollingText(text: "\(percent)%", size: 22, height: 28, isRolled: isInked).foregroundStyle(Palette.actualText)
                    Text("をできています")
                }
                .font(.title2.bold())
                .minimumScaleFactor(0.8)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .statusCardStyle()
        } else if let end = app.endTime(on: day) {
            VStack(alignment: .leading, spacing: 2) {
                Text("予定を少し押さえて、上下にずらせます").font(.footnote).foregroundStyle(Palette.secondary)
                Text("\(Fmt.time(end)) に終わります").font(.headline.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .statusCardStyle()
        }
    }

    /// 指を離す前から、終わる時刻がどう変わるかを見せる
    private func previewEnd(_ blocks: [PlanBlock]) -> Date? {
        guard let drag else { return app.endTime(on: day) }
        let slots = blocks.map(\.slot)
        let starts = ScheduleEngine.shift(drag.id, by: drag.delta, in: slots)
        return slots.map { (starts[$0.id] ?? $0.start).addingTimeInterval($0.duration) }.max()
    }
}

private extension View {
    func statusCardStyle() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Palette.card, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.line) }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
    }
}
