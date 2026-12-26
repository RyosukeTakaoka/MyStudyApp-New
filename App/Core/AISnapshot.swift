import Foundation

/// AIに見せる、予定と記録の写し。設定でオンにした人だけ、サーバーに置く。
/// 4週間前から2週間先まで。時刻は、この人の場所の時計で書く。
@MainActor
enum AISnapshot {
    static func make(_ app: AppModel, now: Date = AppClock.now) -> [String: Any] {
        let today = Cal.startOfDay(now)
        let blocks = app.store.blocks(from: Cal.adding(days: -28, to: today), to: Cal.adding(days: 15, to: today))
        var days: [String: Any] = [:]
        for (day, items) in Dictionary(grouping: blocks, by: \.day) {
            var entry: [String: Any] = ["plans": (items.timed + items.tasks).map { plan($0, app: app, now: now) }]
            let note = app.store.note(on: day)
            if !note.isEmpty { entry["day_note"] = note }
            days[Cal.key(day)] = entry
        }
        // 見るだけのカレンダーの予定も、AIがよけて計画できるように見せる
        let first = Cal.adding(days: -28, to: today)
        let events = app.calendarEvents(from: first, to: Cal.adding(days: 15, to: today))
        for day in (0..<43).map({ Cal.adding(days: $0, to: first) }) {
            let parts = events.compactMap { $0.part(on: day) }
            guard !parts.isEmpty else { continue }
            let next = Cal.adding(days: 1, to: day)
            var entry = days[Cal.key(day)] as? [String: Any] ?? ["plans": [Any]()]
            entry["calendar_events"] = parts.map { part -> [String: Any] in
                if part.isAllDay { return ["title": part.title, "all_day": true] }
                return ["title": part.title, "start": Fmt.time(part.start), "end": part.end == next ? "24:00" : Fmt.time(part.end)]
            }
            days[Cal.key(day)] = entry
        }
        return [
            "days": days,
            "week_tasks": app.store.goals(in: Cal.mondayWeekStart(now)).map { ["title": $0.title, "target": $0.count, "done": app.store.filled($0)] },
            "timers_running": app.activeBlocks.map { ["title": $0.title, "paused": $0.isPaused, "minutes": Fmt.minutes($0.actualDuration(at: now))] },
        ]
    }

    private static func plan(_ block: PlanBlock, app: AppModel, now: Date) -> [String: Any] {
        var plan: [String: Any] = ["title": block.title, "label": app.labels.label(for: block).name, "done": block.isDone]
        if !block.isTimeless {
            plan["start"] = Fmt.time(block.start)
            plan["end"] = Fmt.time(block.end)
        }
        if block.hasLength { plan["planned_minutes"] = Fmt.minutes(block.plannedDuration) }
        if !block.sessions.isEmpty {
            plan["actual_minutes"] = Fmt.minutes(block.actualDuration(at: now))
            plan["actual"] = block.sessions.sorted { $0.start < $1.start }.map { "\(Fmt.time($0.start))–\($0.end.map(Fmt.time) ?? "now")" }
        }
        if !block.note.isEmpty { plan["note"] = block.note }
        return plan
    }
}
