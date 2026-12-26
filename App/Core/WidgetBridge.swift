import Foundation
import WidgetKit

/// ウィジェットに渡す中身を作って、変わった時だけ描き直してもらう。
@MainActor
enum WidgetBridge {
    static func publish(_ app: AppModel) {
        guard app.mode == .real else { return }
        if data(app).write() { WidgetCenter.shared.reloadAllTimelines() }
    }

    static func data(_ app: AppModel, now: Date = AppClock.now) -> WidgetData {
        let store = app.store
        let today = Cal.startOfDay(now)
        let monday = Cal.mondayWeekStart(now)
        let blocks = store.blocks(from: today, to: Cal.adding(days: 7, to: today))
        // きのうから続いているタイマーも入れる
        let late = app.activeBlocks.filter { active in !blocks.contains { $0.id == active.id } }
        let week = store.blocks(from: monday, to: Cal.adding(days: 7, to: monday))
        let byDay = Dictionary(grouping: week, by: \.day)
        return WidgetData(
            plans: (late + blocks).map { plan($0, app: app) },
            goalMinutes: app.settings.goalMinutes,
            week: (0..<7).map { index in
                let day = Cal.adding(days: index, to: monday)
                let items = byDay[day] ?? []
                return .init(day: day, planned: store.focus(items).reduce(0) { $0 + $1.plannedDuration },
                             actual: app.focusTime(of: items, now: now), over: store.stats(items, now: now).over)
            },
            weekPercent: store.stats(week, now: now).percent,
            weekTasks: store.goals(in: monday).map {
                .init(id: $0.id, title: $0.title, tint: app.labels.label(for: $0.title).tint, count: $0.count, done: store.filled($0))
            }
        )
    }

    private static func plan(_ block: PlanBlock, app: AppModel) -> WidgetData.Plan {
        .init(id: block.id, title: block.title, tint: app.labels.label(for: block).tint, start: block.start, end: block.end,
              isTimeless: block.isTimeless, isDone: block.isDone, isPending: block.isPending,
              isFocus: !app.labels.label(for: block).isLife, isNight: app.store.isNightSleep(block),
              counted: block.sessions.reduce(0) { total, session in total + (session.end?.timeIntervalSince(session.start) ?? 0) },
              runningSince: block.sessions.first { $0.end == nil }?.start, isActive: block.isActive)
    }
}
