import Foundation

/// 予定1つぶんの、計算に必要な部分だけを取り出したもの。
struct Slot: Identifiable, Equatable {
    let id: UUID
    var start: Date
    var end: Date
    /// まだ始めていない予定だけが、ずらしたり押されたりする。
    var isPending: Bool

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct PlanStats: Equatable {
    var planned: TimeInterval = 0
    var actual: TimeInterval = 0
    /// 予定の長さを上限にした「できた分」。のびた時間で100%を超えないようにする。
    var achieved: TimeInterval = 0
    var over: TimeInterval = 0

    var percent: Int? {
        planned > 0 ? Int((achieved / planned * 100).rounded()) : nil
    }

    static func + (a: PlanStats, b: PlanStats) -> PlanStats {
        PlanStats(planned: a.planned + b.planned, actual: a.actual + b.actual,
                  achieved: a.achieved + b.achieved, over: a.over + b.over)
    }
}

/// 立て直しの計算。画面や保存とは切り離してあるので、そのままテストできる。
enum ScheduleEngine {
    static let step: TimeInterval = 15 * 60

    static func sorted(_ slots: [Slot]) -> [Slot] {
        slots.sorted { ($0.start, $0.end, $0.id.uuidString) < ($1.start, $1.end, $1.id.uuidString) }
    }

    /// `id` より後ろにある、まだ始めていない予定（近い順）。
    static func followers(of id: UUID, in slots: [Slot]) -> [UUID] {
        let ordered = sorted(slots)
        guard let index = ordered.firstIndex(where: { $0.id == id }) else { return [] }
        return ordered[(index + 1)...].filter(\.isPending).map(\.id)
    }

    /// 指の動きを15分単位にそろえ、前の予定や1日の範囲をこえないようにする。
    static func snappedDelta(_ raw: TimeInterval, moving id: UUID, in slots: [Slot],
                             dayStart: Date, dayLimit: Date) -> TimeInterval {
        guard let moving = slots.first(where: { $0.id == id }) else { return 0 }
        let previousEnd = slots
            .filter { $0.id != id && $0.end <= moving.start }
            .map(\.end).max() ?? dayStart
        let movedIDs = Set(followers(of: id, in: slots) + [id])
        let lastEnd = slots.filter { movedIDs.contains($0.id) }.map(\.end).max() ?? moving.end

        let earliest = (max(previousEnd, dayStart).timeIntervalSince(moving.start) / step).rounded(.up) * step
        let latest = (dayLimit.timeIntervalSince(lastEnd) / step).rounded(.down) * step
        let snapped = (raw / step).rounded() * step
        return min(max(snapped, min(earliest, 0)), max(latest, 0))
    }

    /// 予定をずらすと、うしろの予定も同じだけ動く。動いた予定の新しい開始時刻を返す。
    static func shift(_ id: UUID, by delta: TimeInterval, in slots: [Slot]) -> [UUID: Date] {
        let ids = Set(followers(of: id, in: slots) + [id])
        return Dictionary(uniqueKeysWithValues: slots
            .filter { ids.contains($0.id) }
            .map { ($0.id, $0.start.addingTimeInterval(delta)) })
    }

    /// `busyUntil` まで手がふさがっている時、ぶつかる予定だけを順に押す。すき間があれば吸収される。
    static func pushed(_ slots: [Slot], busyUntil: Date, now: Date) -> [UUID: Date] {
        var cursor = busyUntil
        var result: [UUID: Date] = [:]
        for slot in sorted(slots) where slot.isPending && slot.end > now && slot.start < cursor {
            result[slot.id] = cursor
            cursor = cursor.addingTimeInterval(slot.duration)
        }
        return result
    }

    /// このままなら今日が終わる時刻。`busyUntil` は動いているタイマーが終わる見こみ。
    static func projectedEnd(_ slots: [Slot], busyUntil: Date?, now: Date) -> Date? {
        let moved = busyUntil.map { pushed(slots, busyUntil: $0, now: now) } ?? [:]
        let ahead = slots.filter { $0.isPending && $0.end > now }.map { slot in
            (moved[slot.id] ?? slot.start).addingTimeInterval(slot.duration)
        }
        if let end = (ahead + [busyUntil].compactMap { $0 }).max() { return end }
        return slots.map(\.end).max()
    }

    /// 今日が終わる時刻。`remaining` は動いているタイマーそれぞれの残り。いちばん長いものが終わるまで手がふさがっているとみる。
    /// タイマーが無くて、始まる時刻をすぎた予定（`canBeLate` に入っているもの）があれば、いまから始めたとして数える。
    static func dayEnd(_ slots: [Slot], remaining: [TimeInterval], canBeLate: Set<UUID>, now: Date) -> Date? {
        var slots = slots
        var busyUntil = remaining.max().map { now.addingTimeInterval(max(0, $0)) }
        if busyUntil == nil, let index = slots.firstIndex(where: { canBeLate.contains($0.id) && $0.isPending && $0.start <= now && now < $0.end }) {
            busyUntil = now.addingTimeInterval(slots[index].duration)
            slots[index].isPending = false
        }
        return projectedEnd(slots, busyUntil: busyUntil, now: now)
    }

    /// 重なった時間を1回だけ数えた合計。タイマーを同時に動かしても、集中した時間は2倍にならない。
    static func unionLength(_ spans: [(start: Date, end: Date)]) -> TimeInterval {
        var total: TimeInterval = 0
        var reached = Date.distantPast
        for span in spans.sorted(by: { $0.start < $1.start }) where span.end > reached {
            total += span.end.timeIntervalSince(max(span.start, reached))
            reached = span.end
        }
        return total
    }

    /// 終わった予定への一言。5分までのずれは予定どおりとみなす。
    static func remark(plannedStart: Date, plannedDuration: TimeInterval, actualStart: Date, actualDuration: TimeInterval) -> String {
        let late = Fmt.minutes(actualStart.timeIntervalSince(plannedStart))
        let longer = Fmt.minutes(actualDuration - plannedDuration)
        var parts: [String] = []
        if abs(late) > 5 { parts.append(Fmt.duration(minutes: abs(late)) + (late > 0 ? "おくれて開始" : "早く開始")) }
        if abs(longer) > 5 { parts.append(Fmt.duration(minutes: abs(longer)) + (longer > 0 ? "長かった" : "短かった")) }
        return parts.isEmpty ? "予定どおり" : parts.joined(separator: "・")
    }

    /// 同じ時間に重なる予定を横に並べるための列番号と列の数。`shortest` より短い予定は、その長さがあるものとしてくらべる。
    static func lanes(_ slots: [Slot], shortest: TimeInterval = 0) -> [UUID: (lane: Int, count: Int)] {
        var result: [UUID: (lane: Int, count: Int)] = [:]
        var group: [(id: UUID, lane: Int)] = []
        var laneEnds: [Date] = []
        var groupEnd = Date.distantPast

        func closeGroup() {
            for item in group { result[item.id] = (item.lane, laneEnds.count) }
            group = []
            laneEnds = []
        }
        for slot in sorted(slots) {
            let end = max(slot.end, slot.start.addingTimeInterval(shortest))
            if slot.start >= groupEnd { closeGroup() }
            let lane = laneEnds.firstIndex { $0 <= slot.start } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(end) } else { laneEnds[lane] = end }
            group.append((slot.id, lane))
            groupEnd = max(groupEnd, end)
        }
        closeGroup()
        return result
    }
}
