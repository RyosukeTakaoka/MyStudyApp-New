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
        let y = recognizer.location(in: recognizer.view?.window).y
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
    @Environment(\.reducesMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }
    @State private var drag: Drag?
    @State private var lastShift: LastShift?
    /// 開いた時に、実際の時間が上からたまる動きが済んだか
    @State private var isInked = false

    /// 1時間の高さ。2本の指で広げたり縮めたりできる。まだ変えていなければ nil。
    @State private var zoomedHeight: CGFloat?
    /// 2本の指でさわっている間は、予定を押したり、ずらしたりしない
    @State private var isZooming = false
    private var hourHeight: CGFloat { zoomedHeight ?? app.settings.hourHeight }
    private let labelWidth: CGFloat = 60
    /// 短い予定も、これより低くはしない
    private static let minimumHeight: CGFloat = 20

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let now = AppClock.now
            let everything = app.store.blocks(on: day)
            let blocks = everything.timed
            let hours = hourRange(everything, now: now)
            // 終わった時間は左右の2列、これからの予定は横いっぱいに出す
            let splitUntil = splitUntil(everything, now: now)
            VStack(spacing: 0) {
                TaskChips(tasks: everything.tasks, onEdit: onEdit)
                if splitUntil > day { columnTitles }
                ScrollViewReader { proxy in
                    ScrollView {
                        GeometryReader { geo in
                            timeline(blocks, everything: everything, hours: hours, splitUntil: splitUntil, width: geo.size.width, now: now)
                        }
                        .frame(height: CGFloat(hours.count) * hourHeight + 16)
                        .overlay(alignment: .top) { anchors(hours) }
                        .background {
                            TimelineZoom(hourHeight: Binding(get: { hourHeight }, set: { zoomedHeight = $0 }), range: 48...320, onChange: zoom)
                        }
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

    private func zoom(_ isOn: Bool) {
        if isOn {
            // 押さえていた予定があれば、動かさずに元へもどす
            drag = nil
            isZooming = true
        } else {
            app.settings.hourHeight = hourHeight
            // 残った指を離した時に、その下の予定が開かないように、少しだけ待つ
            Task {
                try? await Task.sleep(for: .seconds(0.3))
                isZooming = false
            }
        }
    }

    private var columnTitles: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 0) { Palette.secondary.frame(width: 4); Palette.plan }.frame(width: 14, height: 14).clipShape(.rect(cornerRadius: 4))
                Text("予定")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(Palette.secondary).frame(width: 14, height: 14)
                Text("実際")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Palette.secondary)
        .padding(.leading, labelWidth)
        .padding(.trailing, 16)
        .padding(.bottom, 4)
    }

    /// ここより前に始まる予定は、左の列に置く。過ぎた日は全部、これからの日は無し。
    private func splitUntil(_ blocks: [PlanBlock], now: Date) -> Date {
        var last = blocks.flatMap(\.sessions).map { $0.end ?? now }.max() ?? day
        for active in app.activeBlocks where active.day == day { last = max(last, now.addingTimeInterval(max(0, active.remaining(at: now)))) }
        if Cal.isSameDay(day, now) { return max(now, last) }
        return day < now ? .distantFuture : last
    }

    // MARK: 時間の計算

    private func hourRange(_ blocks: [PlanBlock], now: Date) -> Range<Int> {
        let starts = blocks.timed.map(\.start) + blocks.flatMap(\.sessions).map(\.start)
        let ends = blocks.timed.map(\.end) + blocks.flatMap(\.sessions).map { $0.end ?? now }
        let first = starts.map { Int($0.timeIntervalSince(day) / 3600) }.min() ?? 8
        let last = ends.map { Int(($0.timeIntervalSince(day) / 3600).rounded(.up)) }.max() ?? 22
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
        max(Self.minimumHeight, CGFloat(duration / 3600) * hourHeight - 2)
    }

    private func anchors(_ hours: Range<Int>) -> some View {
        VStack(spacing: 0) {
            // 線より少し上で止めて、時刻の文字が切れないようにする
            ForEach(hours, id: \.self) { Color.clear.frame(height: hourHeight - ($0 == hours.lowerBound ? 10 : 0)).id("top-\($0)") }
        }
        .allowsHitTesting(false)
    }

    // MARK: 中身

    @ViewBuilder
    private func timeline(_ blocks: [PlanBlock], everything: [PlanBlock], hours: Range<Int>, splitUntil: Date, width: CGFloat, now: Date) -> some View {
        let area = width - labelWidth - 16
        let half = (area - 8) / 2
        let slots = blocks.map(\.slot)
        // 短い予定は、見た目の高さで重なりをくらべる。となりとぶつかる時は、横にならべる。
        let shortest = TimeInterval(Self.minimumHeight / hourHeight) * 3600
        let lanes = ScheduleEngine.lanes(slots, shortest: shortest)
        let followers = drag.map { ScheduleEngine.followers(of: $0.id, in: slots) } ?? []

        ZStack(alignment: .topLeading) {
            ForEach(hours, id: \.self) { hour in
                HStack(spacing: 8) {
                    Text("\(hour % 24):00")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 44, alignment: .trailing)
                    Palette.line.frame(height: 1)
                }
                .padding(.trailing, 16)
                .frame(height: 14)
                .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight - 7)
                .accessibilityHidden(true)
            }
            ForEach(blocks) { block in
                let lane = lanes[block.id] ?? (0, 1)
                let planWidth = block.start < splitUntil ? half : area
                let laneWidth = (planWidth - CGFloat(lane.count - 1) * 4) / CGFloat(lane.count)
                planBlock(block, blocks: blocks, width: laneWidth, followerIndex: followers.firstIndex(of: block.id))
                    .frame(width: laneWidth, height: height(block.plannedDuration))
                    .offset(x: labelWidth + CGFloat(lane.lane) * (laneWidth + 4),
                            y: y(block.start, hours) + dragOffset(block, isFollower: followers.contains(block.id)))
                    .animation(pushAnimation(followers.firstIndex(of: block.id)), value: drag?.delta)
                    .zIndex(drag?.id == block.id ? 2 : 0)
            }
            actuals(everything, hours: hours, x: labelWidth + half + 8, width: half, now: now)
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
        .padding(.leading, 46)
        .padding(.trailing, 16)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 低い予定でも指で押しやすいように、上下に広げる分。となりの予定にはかぶせない。
    private func touchMargin(of block: PlanBlock, blocks: [PlanBlock], height: CGFloat) -> CGFloat {
        guard height < 44 else { return 0 }
        func top(_ other: PlanBlock) -> CGFloat { CGFloat(other.start.timeIntervalSince(block.start) / 3600) * hourHeight }
        let gaps = blocks.filter { $0.id != block.id }.map { max(top($0) - height, -(top($0) + max(Self.minimumHeight, CGFloat($0.plannedDuration / 3600) * hourHeight))) }
        return max(0, min((44 - height) / 2, (gaps.min() ?? 44) / 2))
    }

    private func planBlock(_ block: PlanBlock, blocks: [PlanBlock], width: CGFloat, followerIndex: Int?) -> some View {
        let isLifted = drag?.id == block.id
        let moves = isLifted || followerIndex != nil
        let start = block.start.addingTimeInterval(moves ? drag?.delta ?? 0 : 0)
        let blockHeight = height(block.plannedDuration)
        let tint = app.labels.label(for: block).tint.color
        let end = start.addingTimeInterval(block.plannedDuration)
        return HStack(alignment: .top, spacing: 0) {
            tint.frame(width: 4)
            if blockHeight < 44 {
                OneLinePlan(title: block.title, isDone: block.isDone, start: start, end: end, height: blockHeight, timeColor: Palette.secondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(block.title).font(.footnote.weight(.semibold)).strikethrough(block.isDone)
                        .lineLimit(blockHeight < 60 ? 1 : 2)
                    Text(Fmt.range(start, end))
                        .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // 後ろの時刻の線が透けないように、地の色を先にぬる
        .background(tint.opacity(isDark ? 0.3 : 0.18))
        .background(Palette.background)
        .overlay {
            if isLifted || block.isActive { RoundedRectangle(cornerRadius: 10).strokeBorder(isLifted ? Palette.actualBright : tint, lineWidth: 2) }
        }
        .clipShape(.rect(cornerRadius: 10))
        .shadow(color: Palette.actual.opacity(isLifted ? 0.45 : 0), radius: 16, y: 12)
        .scaleEffect(isLifted && !reduceMotion ? 1.03 : 1)
        // 短い予定でも44ptで押せるように、さわれる範囲だけ広げる
        .contentShape(Rectangle().inset(by: -touchMargin(of: block, blocks: blocks, height: blockHeight)))
        .onTapGesture { if !isZooming { onEdit(block) } }
        .gesture(
            HoldDragGesture(
                isEnabled: block.isPending && !isZooming,
                onBegan: { withAnimation(.snappy(duration: 0.2)) { drag = Drag(id: block.id) } },
                onMoved: { moved($0, block: block, blocks: blocks) },
                onEnded: { drop(block, blocks: blocks) }
            )
        )
        .accessibilityElement(children: .combine)
        .accessibilityValue(app.labels.label(for: block).name + (block.isDone ? "、できた" : ""))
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
            let laneWidth = (width - CGFloat(piece.laneCount - 1) * 4) / CGFloat(piece.laneCount)
            let length = piece.end.timeIntervalSince(piece.start)
            let pieceHeight = max(4, CGFloat(length / 3600) * hourHeight - (piece.joinsBelow ? 0 : 2))
            VStack(alignment: .leading, spacing: 0) {
                if piece.isOver {
                    if pieceHeight >= 18 { Text(Fmt.over(length)).font(.caption.weight(.semibold).monospacedDigit()).padding(.horizontal, 8).padding(.vertical, 1) }
                } else if pieceHeight >= 44 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(piece.title).font(.footnote.weight(.semibold)).lineLimit(pieceHeight < 60 ? 1 : 2)
                        Text(piece.isRunning ? "\(Fmt.time(piece.start))〜いま" : Fmt.range(piece.start, piece.end))
                            .font(.caption.monospacedDigit()).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                } else if pieceHeight >= 16 {
                    OneLinePlan(title: piece.title, isDone: false, start: piece.start, end: piece.end, height: pieceHeight, timeColor: .white.opacity(0.9))
                }
            }
            .foregroundStyle(piece.isOver ? Palette.onOver : .white)
            .frame(width: laneWidth, height: pieceHeight, alignment: .topLeading)
            .background(piece.isOver ? Palette.over : piece.tint.solid)
            .clipShape(.rect(topLeadingRadius: piece.joinsAbove ? 0 : min(10, pieceHeight / 2), bottomLeadingRadius: piece.joinsBelow ? 0 : min(10, pieceHeight / 2),
                             bottomTrailingRadius: piece.joinsBelow ? 0 : min(10, pieceHeight / 2), topTrailingRadius: piece.joinsAbove ? 0 : min(10, pieceHeight / 2)))
            .scaleEffect(y: isInked ? 1 : 0, anchor: .top)
            .animation(ink(duration: 0.7, delay: 0.35 * Double(min(index, 5))), value: isInked)
            .contentShape(.rect)
            .onTapGesture { if !isZooming { onEdit(piece.block) } }
            .offset(x: x + CGFloat(piece.lane) * (laneWidth + 4), y: y(piece.start, hours))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(piece.isOver ? "\(piece.title)、\(Fmt.duration(length))のびた" : "実際、\(piece.title)、\(Fmt.range(piece.start, piece.end))")
        }
        runningRest(blocks, hours: hours, x: x, width: width, now: now)
    }

    /// 計っている予定の、のこりの時間（うすい色）
    @ViewBuilder
    private func runningRest(_ blocks: [PlanBlock], hours: Range<Int>, x: CGFloat, width: CGFloat, now: Date) -> some View {
        let lanes = sessionLanes(blocks, now: now)
        ForEach(blocks.filter { $0.isActive && !$0.isPaused && $0.remaining(at: now) >= 60 }) { active in
            let rest = active.remaining(at: now)
            let lane = active.sessions.first { $0.end == nil }.flatMap { lanes[$0.id] } ?? (0, 1)
            let laneWidth = (width - CGFloat(lane.count - 1) * 4) / CGFloat(lane.count)
            let tint = app.labels.label(for: active).tint.color
            let end = Fmt.time(now.addingTimeInterval(rest))
            ViewThatFits(in: .horizontal) {
                Text("\(end) まで")
                Text(end)
            }
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, lane.count > 1 ? 4 : 8)
                .padding(.vertical, 2)
                .frame(width: laneWidth, height: max(18, CGFloat(rest / 3600) * hourHeight - 2), alignment: .bottomLeading)
                .background(tint.opacity(isDark ? 0.3 : 0.18), in: .rect(cornerRadius: 10))
                .background(Palette.background, in: .rect(cornerRadius: 10))
                .offset(x: x + CGFloat(lane.lane) * (laneWidth + 4), y: y(now, hours))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private struct ActualPiece: Identifiable {
        let id: String
        let block: PlanBlock
        let tint: LabelTint
        let start: Date
        let end: Date
        let isOver: Bool
        let isRunning: Bool
        let lane: Int
        let laneCount: Int
        var joinsAbove = false
        var joinsBelow = false
        var title: String { block.title }
    }

    /// 同時に動かしたタイマーは、横にならべる
    private func sessionLanes(_ blocks: [PlanBlock], now: Date) -> [UUID: (lane: Int, count: Int)] {
        ScheduleEngine.lanes(blocks.flatMap(\.sessions).map { Slot(id: $0.id, start: $0.start, end: max($0.end ?? now, $0.start), isPending: false) })
    }

    /// 予定の長さまではラベルの色、それをこえた分はオレンジに分ける
    private func actualPieces(_ blocks: [PlanBlock], now: Date) -> [ActualPiece] {
        let lanes = sessionLanes(blocks, now: now)
        return blocks.flatMap { block -> [ActualPiece] in
            let tint = app.labels.label(for: block).tint
            var budget = block.hasLength ? block.plannedDuration : .infinity
            return block.sessions.sorted { $0.start < $1.start }.flatMap { session -> [ActualPiece] in
                let end = session.end ?? now
                let length = max(0, end.timeIntervalSince(session.start))
                let inPlan = min(length, max(0, budget))
                let lane = lanes[session.id] ?? (0, 1)
                budget -= length
                let border = session.start.addingTimeInterval(inPlan)
                let hasOver = length - inPlan >= 60
                var pieces: [ActualPiece] = []
                if inPlan > 0 {
                    pieces.append(ActualPiece(id: "\(session.id)-plan", block: block, tint: tint, start: session.start, end: border,
                                              isOver: false, isRunning: session.end == nil && !hasOver, lane: lane.lane, laneCount: lane.count, joinsBelow: hasOver))
                }
                if hasOver {
                    pieces.append(ActualPiece(id: "\(session.id)-over", block: block, tint: tint, start: border, end: end,
                                              isOver: true, isRunning: session.end == nil, lane: lane.lane, laneCount: lane.count, joinsAbove: inPlan > 0))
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
        } else if Cal.isSameDay(day, now) {
            VStack(spacing: 12) {
                timerRow(now: now)
                if let end = app.projectedEnd(now: now) {
                    Palette.line.frame(height: 1)
                    let late = app.lateness(now: now)
                    HStack(spacing: 12) {
                        Text("\(Fmt.time(end)) に終わり\(end <= now ? "ました" : "ます")").font(.title3.bold().monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.8)
                        if late > 0 { LateChip(text: "+\(Fmt.duration(late))") }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .statusCardStyle()
        } else if let percent = app.store.stats(blocks, now: now).percent {
            Text("予定の \(Text("\(percent)%").foregroundStyle(Palette.actualText)) をできました")
                .font(.title2.bold().monospacedDigit())
                .frame(maxWidth: .infinity, alignment: .leading)
                .statusCardStyle()
        } else if let end = app.endTime(on: day) {
            VStack(alignment: .leading, spacing: 2) {
                Text("予定を少し押さえて、上下にずらせます").font(.footnote).foregroundStyle(Palette.secondary)
                Text("\(Fmt.time(end)) に終わる予定です").font(.headline.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .statusCardStyle()
        }
    }

    @ViewBuilder
    private func timerRow(now: Date) -> some View {
        if !app.activeBlocks.isEmpty {
            ActiveTimerRows(limit: 3)
        } else if let next = app.nextBlock(now: now) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(next.start <= now ? "いまの予定" : "つぎ \(Fmt.time(next.start))").font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                    Text(next.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("はじめる") { app.timerBlock = next }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(Palette.actual, in: .capsule)
                    .contentShape(.capsule.inset(by: -4))
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(next.title)のタイマーをはじめる")
            }
        } else {
            Text("タイマーは動いていません").font(.subheadline).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 指を離す前から、終わる時刻がどう変わるかを見せる
    private func previewEnd(_ blocks: [PlanBlock]) -> Date? {
        guard let drag else { return app.endTime(on: day) }
        let slots = blocks.map(\.slot)
        let starts = ScheduleEngine.shift(drag.id, by: drag.delta, in: slots)
        let sleeping = Set(blocks.filter { app.store.isNightSleep($0) }.map(\.id))
        return slots.filter { !sleeping.contains($0.id) }.map { (starts[$0.id] ?? $0.start).addingTimeInterval($0.duration) }.max()
    }
}

/// 短い予定の、題名と時刻を1行に入れた形。せまい時は、始まる時刻だけにする。
private struct OneLinePlan: View {
    let title: String
    let isDone: Bool
    let start: Date
    let end: Date
    let height: CGFloat
    let timeColor: Color

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(Fmt.range(start, end)).fixedSize()
            line(Fmt.time(start)).fixedSize()
            line(Fmt.time(start)).frame(minWidth: 72, idealWidth: 72, maxWidth: .infinity, alignment: .leading)
            name
        }
        .padding(.horizontal, 6)
        .frame(height: height)
        // 文字を大きくしている人でも、となりの予定にはみ出さないようにする
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var name: some View {
        Text(title).font(height < 28 ? .caption.weight(.semibold) : .footnote.weight(.semibold)).strikethrough(isDone).lineLimit(1)
    }

    private func line(_ time: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            name
            Text(time).font(.caption2.monospacedDigit()).foregroundStyle(timeColor).lineLimit(1).fixedSize()
        }
    }
}

/// 時刻のない「やること」。時間の線の上に、横にならべる。
private struct TaskChips: View {
    let tasks: [PlanBlock]
    let onEdit: (PlanBlock) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        if !tasks.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Text("時刻なし").font(.caption).foregroundStyle(Palette.secondary)
                    ForEach(tasks) { task in
                        Button { onEdit(task) } label: {
                            HStack(spacing: 6) {
                                Circle().fill(app.labels.label(for: task).tint.color).frame(width: 8, height: 8)
                                Text(task.title).font(.footnote.weight(.semibold)).strikethrough(task.isDone).lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(Palette.card, in: .capsule)
                            .contentShape(.capsule.inset(by: -6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        }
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
