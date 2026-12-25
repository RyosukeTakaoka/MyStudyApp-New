import EventKit
import Foundation
import Observation
import SwiftUI

enum AppTab: Hashable { case today, calendar, review }
enum CalendarMode: Hashable { case day, month }

/// アプリ全体の状態。画面はここを通して予定・タイマー・設定を使う。
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let store: ScheduleStore
    let account: AccountStore
    @ObservationIgnored let calendar = CalendarReader()
    @ObservationIgnored let isDemo: Bool

    // 画面の状態
    var tab: AppTab = .today
    var calendarMode: CalendarMode = .day
    var selectedDay = Cal.startOfDay(AppClock.now)
    var timerBlock: PlanBlock?
    var isShowingWrap = false

    // 開いた時だけの動き。アプリを起動しなおすまで、2度目は出さない。
    var isRevealFinished = false
    var didPlayToday = false
    var didPlayPlanActual = false

    init() {
        #if DEBUG
        let demo = DemoOptions.current
        #else
        let demo: DemoOptions? = nil
        #endif
        isDemo = demo != nil
        if demo != nil {
            let suite = "demo"
            UserDefaults().removePersistentDomain(forName: suite)
            settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        } else {
            settings = AppSettings(defaults: .standard)
        }
        store = ScheduleStore(inMemory: isDemo)
        account = AccountStore(isDemo: isDemo)
        #if DEBUG
        demo?.apply(to: self)
        #endif
        closeForgottenTimer()
    }

    // MARK: 今日

    var todayBlocks: [PlanBlock] { store.blocks(on: AppClock.now) }

    func projectedEnd(now: Date = AppClock.now) -> Date? {
        let busyUntil = activeBlock.map { _ in now.addingTimeInterval(max(0, remaining(at: now))) }
        return ScheduleEngine.projectedEnd(store.blocks(on: now).map(\.slot), busyUntil: busyUntil, now: now)
    }

    /// いま始めるならこれ、という予定（時間内の予定、なければ次の予定）
    func nextBlock(now: Date = AppClock.now) -> PlanBlock? {
        store.blocks(on: now).first { $0.isPending && $0.end > now }
    }

    func canWrap(now: Date = AppClock.now) -> Bool {
        let blocks = store.blocks(on: now)
        return activeBlock == nil && !blocks.isEmpty && blocks.allSatisfy { $0.isDone || $0.end <= now }
    }

    var hasWrappedToday: Bool {
        settings.lastWrapDay.map { Cal.isSameDay($0, AppClock.now) } ?? false
    }

    // MARK: 予定をずらす

    /// ずらした日の「終わる時刻」。今日ならタイマーの分もふくめる。
    func endTime(on day: Date) -> Date? {
        Cal.isSameDay(day, AppClock.now) ? projectedEnd() : store.blocks(on: day).map(\.end).max()
    }

    func shift(_ block: PlanBlock, by delta: TimeInterval) {
        let blocks = store.blocks(on: block.day)
        store.move(ScheduleEngine.shift(block.id, by: delta, in: blocks.map(\.slot)), in: blocks)
        refreshLiveActivity()
    }

    // MARK: タイマー

    var activeBlock: PlanBlock? {
        settings.activeBlockID.flatMap { store.block(id: $0) }
    }

    var isPaused: Bool {
        guard let activeBlock else { return false }
        return !activeBlock.sessions.contains { $0.end == nil }
    }

    /// 予定の長さの残り。のびるとマイナスになる。
    func remaining(at now: Date) -> TimeInterval {
        guard let block = activeBlock else { return 0 }
        return block.plannedDuration - block.actualDuration(at: now)
    }

    func startTimer(_ block: PlanBlock) {
        if activeBlock != nil, activeBlock?.id != block.id { finishTimer() }
        guard block.sessions.allSatisfy({ $0.end != nil }) else { return }
        store.startSession(on: block, at: AppClock.now)
        settings.activeBlockID = block.id
        timerChanged()
    }

    func togglePause() {
        guard let block = activeBlock else { return }
        if isPaused {
            store.startSession(on: block, at: AppClock.now)
        } else {
            store.closeSession(on: block, at: AppClock.now)
        }
        timerChanged()
    }

    /// 終わりにして、のびた分だけ、ぶつかる予定をうしろへ押す。
    func finishTimer() {
        guard let block = activeBlock else { return }
        let now = AppClock.now
        store.closeSession(on: block, at: now)
        store.markDone(block)
        let blocks = store.blocks(on: block.day)
        // きりのいい時刻になるように5分単位で切り上げる
        let fiveMinutes: TimeInterval = 5 * 60
        let free = Date(timeIntervalSinceReferenceDate:
            (now.timeIntervalSinceReferenceDate / fiveMinutes).rounded(.up) * fiveMinutes)
        if now > block.end {
            store.move(ScheduleEngine.pushed(blocks.map(\.slot), busyUntil: free, now: now), in: blocks)
        }
        settings.activeBlockID = nil
        NotificationService.cancelTimerEnd()
        var state = activityState(for: block)
        state.isFinished = true
        LiveActivityService.finish(state)
    }

    func refreshLiveActivity() {
        guard let block = activeBlock, settings.lockScreenTimerOn else { return }
        LiveActivityService.show(activityState(for: block))
    }

    private func timerChanged() {
        guard let block = activeBlock else { return }
        NotificationService.cancelTimerEnd()
        if settings.notificationsOn, !isPaused {
            NotificationService.scheduleTimerEnd(title: block.title, after: remaining(at: AppClock.now), next: nextBlock())
        }
        refreshLiveActivity()
    }

    private func activityState(for block: PlanBlock) -> TimerActivityAttributes.ContentState {
        let now = AppClock.now
        let left = block.plannedDuration - block.actualDuration(at: now)
        let end = now.addingTimeInterval(left)
        let next = nextBlock()
        return .init(
            title: block.title,
            startsAt: AppClock.real(end.addingTimeInterval(-block.plannedDuration)),
            endsAt: AppClock.real(end),
            pausedRemaining: isPaused ? left : nil,
            dayEndsAt: projectedEnd().map(AppClock.real),
            nextTitle: next?.title,
            nextStartsAt: next.map { AppClock.real($0.start) }
        )
    }

    /// きのうのタイマーを止め忘れていたら、予定の長さぶんだけ使ったことにして閉じる。
    private func closeForgottenTimer() {
        guard let id = settings.activeBlockID else { return }
        guard let block = store.block(id: id), block.deletedAt == nil else {
            settings.activeBlockID = nil
            return
        }
        guard !Cal.isSameDay(block.day, AppClock.now), block.end < AppClock.now else { return }
        if let open = block.sessions.first(where: { $0.end == nil }) {
            let closed = block.sessions.reduce(0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) }
            store.closeSession(on: block, at: open.start.addingTimeInterval(max(0, block.plannedDuration - closed)))
        }
        store.markDone(block)
        settings.activeBlockID = nil
        LiveActivityService.removeAll()
    }

    // MARK: カレンダー

    /// 読みこむのは今日から5週間ぶん。過去の予定はあとから増やさない。
    func syncCalendar() {
        guard !isDemo, settings.calendarOn, calendar.isAuthorized else { return }
        let from = Cal.startOfDay(AppClock.now)
        let to = Cal.adding(days: 35, to: from)
        store.sync(calendar.plans(from: from, to: to), source: .calendar, from: from, to: to)
    }

    /// 許可されなかった時は false を返す。
    func setCalendar(_ on: Bool) async -> Bool {
        if on {
            guard await calendar.requestAccess() else {
                settings.calendarOn = false
                return false
            }
            settings.calendarOn = true
            syncCalendar()
        } else {
            settings.calendarOn = false
            let from = Cal.startOfDay(AppClock.now)
            store.sync([], source: .calendar, from: from, to: Cal.adding(days: 35, to: from))
        }
        return true
    }

    func setNotifications(_ on: Bool) async -> Bool {
        guard on else {
            settings.notificationsOn = false
            NotificationService.cancelTimerEnd()
            return true
        }
        settings.notificationsOn = await NotificationService.requestAccess()
        return settings.notificationsOn
    }

    func setLockScreenTimer(_ on: Bool) {
        settings.lockScreenTimerOn = on
        if on { refreshLiveActivity() } else { LiveActivityService.removeAll() }
    }

    // MARK: アカウント削除

    func deleteAccount() async throws {
        if let userID = account.userID { try await account.backend.deleteAccount(userID: userID) }
        NotificationService.cancelTimerEnd()
        LiveActivityService.removeAll()
        timerBlock = nil
        isShowingWrap = false
        store.deleteEverything()
        account.signOut()
        settings.reset()
        tab = .today
    }
}
