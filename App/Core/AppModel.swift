import EventKit
import Foundation
import Observation
import SwiftUI

enum AppTab: Hashable { case today, calendar, review }
enum CalendarMode: Hashable { case day, month }
enum ReviewMode: Hashable { case day, week, box, month }

/// アプリ全体の状態。画面はここを通して予定・タイマー・設定を使う。
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let store: ScheduleStore
    let labels: LabelBook
    let account: AccountStore
    let connector: ConnectorStore
    @ObservationIgnored let calendar = CalendarReader()
    @ObservationIgnored let isDemo: Bool

    // 画面の状態
    var tab: AppTab = .today
    var calendarMode: CalendarMode = .day
    var selectedDay = Cal.startOfDay(AppClock.now)
    var timerBlock: PlanBlock?
    /// 始めた直後のタイマーの画面。さわらなければ、少し見せて自分で閉じる。
    var timerClosesItself = false
    /// 「今日」の画面で見ている日
    var todayDay = Cal.startOfDay(AppClock.now)
    var isShowingWrap = false
    var reviewMode: ReviewMode = .day
    var reviewDay = Cal.startOfDay(AppClock.now)
    var summary: SummaryTarget?
    /// 使い方の画面
    var isShowingGuide = false
    /// AIから届いたばかりの予定の数。知らせを出したら空にもどす。
    var arrivedPlans: Int?
    /// 開いているシート（設定・予定の編集）の数
    var openSheets = 0

    // 開いた時だけの動き。アプリを起動しなおすまで、2度目は出さない。
    var isRevealFinished = false
    var didPlayToday = false
    var didPlayPlanActual = false

    init() {
        #if DEBUG
        let demo = DemoOptions.current
        isDemo = demo != nil
        #else
        isDemo = false
        #endif
        LaunchImageCache.clearAfterUpdate()
        if isDemo {
            let suite = "demo"
            UserDefaults().removePersistentDomain(forName: suite)
            settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
            labels = LabelBook()
        } else {
            settings = AppSettings(defaults: .standard)
            labels = LabelBook(defaults: .standard)
        }
        store = ScheduleStore(inMemory: isDemo, labels: labels)
        account = AccountStore(isDemo: isDemo)
        connector = ConnectorStore(isDemo: isDemo)
        #if DEBUG
        demo?.apply(to: self)
        #endif
        closeForgottenTimer()
    }

    // MARK: 今日

    var todayBlocks: [PlanBlock] { store.blocks(on: AppClock.now) }

    /// 1日の流れを作る予定。時刻のない「やること」と、夜の睡眠は入れない。
    func flow(on day: Date) -> [PlanBlock] {
        store.blocks(on: day).timed.filter { !store.isNightSleep($0) }
    }

    func projectedEnd(now: Date = AppClock.now) -> Date? {
        var slots = flow(on: now).map(\.slot)
        var busyUntil = activeBlock.map { _ in now.addingTimeInterval(max(0, remaining(at: now))) }
        if busyUntil == nil, let late = lateStart(now: now), let index = slots.firstIndex(where: { $0.id == late.id }) {
            // 始まる時刻をすぎても始めていなければ、いまから始めたとして数える
            busyUntil = now.addingTimeInterval(late.plannedDuration)
            slots[index].isPending = false
        }
        return ScheduleEngine.projectedEnd(slots, busyUntil: busyUntil, now: now)
    }

    /// いまの時間の、まだ始めていない予定（食事や移動は、始めたものとみなす）
    private func lateStart(now: Date) -> PlanBlock? {
        store.focus(flow(on: now)).first { $0.isPending && $0.start <= now && now < $0.end }
    }

    /// 時間がすぎたのに、やっていない予定の数。終わる時刻には入っていない。
    func missedCount(now: Date) -> Int {
        store.focus(flow(on: now)).filter { $0.isPending && $0.end <= now }.count
    }

    /// 終えたい時刻よりどれだけおそいか（1分より短ければ 0）
    func lateness(now: Date = AppClock.now) -> TimeInterval {
        guard let end = projectedEnd(now: now) else { return 0 }
        let late = end.timeIntervalSince(settings.goal(on: now))
        return late >= 60 ? late : 0
    }

    /// その日に「集中した時間」
    func focusTime(on day: Date, now: Date = AppClock.now) -> TimeInterval {
        store.focus(store.blocks(on: day)).reduce(0) { $0 + $1.actualDuration(at: now) }
    }

    /// いま始めるならこれ、という予定（時間内の予定、なければ次の予定）
    func nextBlock(now: Date = AppClock.now) -> PlanBlock? {
        store.blocks(on: now).timed.first { $0.isPending && $0.end > now }
    }

    func canWrap(now: Date = AppClock.now) -> Bool {
        let blocks = flow(on: now)
        return activeBlock == nil && !blocks.isEmpty && blocks.allSatisfy { $0.isDone || $0.end <= now }
    }

    var hasWrappedToday: Bool {
        settings.lastWrapDay.map { Cal.isSameDay($0, AppClock.now) } ?? false
    }

    // MARK: 予定をずらす

    /// ずらした日の「終わる時刻」。今日ならタイマーの分もふくめる。
    func endTime(on day: Date) -> Date? {
        Cal.isSameDay(day, AppClock.now) ? projectedEnd() : flow(on: day).map(\.end).max()
    }

    func shift(_ block: PlanBlock, by delta: TimeInterval) {
        let blocks = store.blocks(on: block.day).timed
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

    func elapsed(at now: Date) -> TimeInterval { activeBlock?.actualDuration(at: now) ?? 0 }

    /// 予定の長さの残り。のびるとマイナスになる。長さを決めていない時は 0。
    func remaining(at now: Date) -> TimeInterval {
        guard let block = activeBlock, block.hasLength else { return 0 }
        return block.plannedDuration - block.actualDuration(at: now)
    }

    func startTimer(_ block: PlanBlock) {
        if activeBlock != nil, activeBlock?.id != block.id { finishTimer() }
        guard block.sessions.allSatisfy({ $0.end != nil }) else { return }
        store.startSession(on: block, at: AppClock.now)
        settings.activeBlockID = block.id
        timerChanged()
    }

    /// 予定の長押し。ほかの予定を計っている時は、うっかり終わらせないように、確かめる画面で止める。
    func startByHolding(_ block: PlanBlock) {
        guard !block.isDone else { return }
        if activeBlock == nil {
            startTimer(block)
            timerClosesItself = true
        }
        timerBlock = block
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

    /// 丸いチェック。計っている予定なら、タイマーもここで終わる。
    func toggleDone(_ block: PlanBlock) {
        if activeBlock?.id == block.id {
            finishTimer()
            return
        }
        if block.isDone { store.markNotDone(block) } else { store.markDone(block) }
        refreshLiveActivity()
    }

    /// タイマーを終わりにして、のびた分だけ、ぶつかる予定をうしろへ押す。
    /// `marksDone` が false なら、使った時間だけ残して、予定は終わりにしない（記録して終了）。
    func finishTimer(marksDone: Bool = true) {
        guard let block = activeBlock else { return }
        let now = AppClock.now
        store.closeSession(on: block, at: now)
        if marksDone { store.markDone(block) }
        let blocks = store.blocks(on: block.day).timed
        // きりのいい時刻になるように5分単位で切り上げる
        let fiveMinutes: TimeInterval = 5 * 60
        let free = Date(timeIntervalSinceReferenceDate:
            (now.timeIntervalSinceReferenceDate / fiveMinutes).rounded(.up) * fiveMinutes)
        if now > block.end {
            store.move(ScheduleEngine.pushed(blocks.map(\.slot), busyUntil: free, now: now), in: blocks)
        }
        settings.activeBlockID = nil
        NotificationService.cancelTimerEnd()
        guard marksDone else {
            LiveActivityService.removeAll()
            return
        }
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
        // 長さを決めていない時は、8時間の予定として数え上げる
        let length = block.hasLength ? block.plannedDuration : 8 * 3600
        let left = length - block.actualDuration(at: now)
        let end = now.addingTimeInterval(left)
        let next = nextBlock()
        return .init(
            title: block.title,
            startsAt: AppClock.real(end.addingTimeInterval(-length)),
            endsAt: AppClock.real(end),
            pausedRemaining: isPaused ? left : nil,
            nextTitle: next?.title,
            nextStartsAt: next.map { AppClock.real($0.start) },
            isOpenEnded: block.hasLength ? nil : true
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
            store.closeSession(on: block, at: open.start.addingTimeInterval(max(0, (block.hasLength ? block.plannedDuration : 3600) - closed)))
        }
        store.markDone(block)
        settings.activeBlockID = nil
        LiveActivityService.removeAll()
    }

    // MARK: 始まる前の知らせ

    /// 今日と明日の、これから始まる予定の5分前に知らせる
    func refreshReminders() {
        guard !isDemo else { return }
        let now = AppClock.now
        let today = Cal.startOfDay(now)
        let plans = settings.notificationsOn && settings.remindBeforeOn
            ? store.blocks(from: today, to: Cal.adding(days: 2, to: today)).timed.filter { $0.isPending && $0.start > now }.prefix(40).map { ($0.id, $0.title, $0.start) }
            : []
        NotificationService.replacePlanReminders(plans)
    }

    // MARK: 使い方と、朝のまとめ

    /// ロゴの動きが終わっていて、ほかの画面が開いていない
    var isReadyForWelcome: Bool {
        isRevealFinished && settings.didOnboard && timerBlock == nil && !isShowingWrap && !isShowingGuide && summary == nil && openSheets == 0
    }

    /// 開いた時に自動で出すもの。はじめての人には使い方、2日目からは前の日のまとめ。
    func showWelcomeIfNeeded() {
        guard isReadyForWelcome else { return }
        guard settings.didSeeGuide else {
            isShowingGuide = true
            return
        }
        let now = AppClock.now
        let day = MorningSummary.dayToShow(last: settings.lastMorningDay, now: now) { !store.blocks(on: $0).isEmpty }
        settings.lastMorningDay = MorningSummary.logicalDay(now)
        if let day { summary = SummaryTarget(day: day, isMorning: true) }
    }

    // MARK: カレンダー

    /// 読みこむのは今日から5週間ぶん。過去の予定はあとから増やさない。
    func syncCalendar() {
        guard !isDemo, settings.calendarOn, calendar.isAuthorized else { return }
        let from = Cal.startOfDay(AppClock.now)
        let to = Cal.adding(days: 35, to: from)
        store.sync(calendar.plans(from: from, to: to), source: .calendar, from: from, to: to)
    }

    // MARK: AIとつなぐ

    var connectorProfile: ConnectorProfile { ConnectorProfile(goalMinutes: settings.goalMinutes) }

    /// 専用URLに届いている予定を受け取る。端末に保存してから、サーバーに受け取ったと知らせる。
    func receiveFromAI() async {
        let deliveries = await connector.fetch(connectorProfile)
        guard !deliveries.isEmpty else { return }
        let count = store.receive(deliveries, now: AppClock.now)
        refreshLiveActivity()
        if count > 0 { withAnimation { arrivedPlans = count } }
        await connector.acknowledge(deliveries)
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
            refreshReminders()
            return true
        }
        settings.notificationsOn = await NotificationService.requestAccess()
        refreshReminders()
        return settings.notificationsOn
    }

    func setRemindBefore(_ on: Bool) {
        settings.remindBeforeOn = on
        refreshReminders()
    }

    func setLockScreenTimer(_ on: Bool) {
        settings.lockScreenTimerOn = on
        if on { refreshLiveActivity() } else { LiveActivityService.removeAll() }
    }

    // MARK: アカウント削除

    func deleteAccount() async throws {
        try await connector.disconnect()
        try await account.deleteFromServer()
        NotificationService.cancelTimerEnd()
        LiveActivityService.removeAll()
        timerBlock = nil
        isShowingWrap = false
        summary = nil
        arrivedPlans = nil
        isShowingGuide = false
        store.deleteEverything()
        labels.reset()
        account.signOut()
        settings.reset()
        tab = .today
    }
}
