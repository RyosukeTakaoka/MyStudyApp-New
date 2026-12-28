import EventKit
import Foundation
import Observation
import SwiftUI
import UIKit

enum AppTab: Hashable { case today, calendar, review, settings }
enum CalendarMode: Hashable { case day, month }
enum ReviewMode: Hashable { case day, week, task, month }

/// `sample` は、見本データでためす時。保存も送信もしない。`demo` は開発中の確認用。
enum AppMode { case real, sample, demo }

/// アプリ全体の状態。画面はここを通して予定・タイマー・設定を使う。
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let store: ScheduleStore
    let labels: LabelBook
    let account: AccountStore
    let connector: ConnectorStore
    let sync: SyncEngine
    @ObservationIgnored let calendar = CalendarReader()
    @ObservationIgnored let mode: AppMode
    private var isDemo: Bool { mode != .real }
    /// 見本でためしている間だけ入る、別の中身のアプリ。本物の予定には何も起きない。
    private(set) var sample: AppModel?
    @ObservationIgnored private weak var owner: AppModel?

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

    // 開いた時だけの動き。その日のうちは、アプリを起動しなおすまで2度目は出さない。
    var isRevealFinished = false
    var didPlayToday = false
    var didPlayPlanActual = false
    /// 最後にアプリを開いた時刻
    @ObservationIgnored private var lastOpened = AppClock.now

    /// 本体。ボタンのために画面なしで起動された時も、アプリの始まりと同時に作る。
    static let main = AppModel()

    init(mode: AppMode? = nil) {
        #if DEBUG
        let demo = mode == nil ? DemoOptions.current : nil
        self.mode = mode ?? (demo == nil ? .real : .demo)
        #else
        self.mode = mode ?? .real
        #endif
        let isReal = self.mode == .real
        var defaults = UserDefaults.standard
        if isReal {
            LaunchImageCache.clearAfterUpdate()
        } else {
            defaults = UserDefaults(suiteName: "demo")!
            defaults.removePersistentDomain(forName: "demo")
        }
        settings = AppSettings(defaults: defaults)
        labels = isReal ? LabelBook(defaults: defaults) : LabelBook()
        store = ScheduleStore(inMemory: !isReal, labels: labels)
        account = AccountStore(isDemo: !isReal)
        connector = ConnectorStore(isDemo: !isReal)
        sync = SyncEngine(defaults: defaults)
        if self.mode == .sample { startSample() }
        if self.mode != .sample { TimerCommand.run = { [weak self] in self?.perform($0, on: $1) } }
        #if DEBUG
        demo?.apply(to: self)
        #endif
        takeOverOldTimer()
        if isReal, !defaults.bool(forKey: "didMarkImports") {
            store.markOldImports()
            defaults.set(true, forKey: "didMarkImports")
        }
        store.purgeGoneImports()
        // ログインしていれば、ほかの端末で止めた・やめたという知らせを先に受け取ってからにする（syncNow）
        if account.server == nil { catchUp() }
    }

    /// 最後に「日が進んだあとにすること」をした日
    @ObservationIgnored private var caughtUpDay: Date?

    /// 止め忘れたタイマーを閉じて、くり返しの予定を先まで作る。
    private func catchUp() {
        caughtUpDay = Cal.startOfDay(AppClock.now)
        closeForgottenTimers()
        store.extendRepeats(now: AppClock.now)
    }

    /// 開いたまま日が変わったら、今日を見ていた画面を新しい今日へ進める。
    @ObservationIgnored private var seenDay = Cal.startOfDay(AppClock.now)
    func followTheDay() {
        let today = Cal.startOfDay(AppClock.now)
        guard today != seenDay else { return }
        if todayDay == seenDay { todayDay = today }
        if selectedDay == seenDay { selectedDay = today }
        if reviewDay == seenDay { reviewDay = today }
        seenDay = today
    }

    // MARK: 見本でためす

    func openSample() {
        let sample = AppModel(mode: .sample)
        sample.owner = self
        sample.isRevealFinished = true
        sample.settings.appearance = settings.appearance
        sample.settings.reducesMotion = settings.reducesMotion
        sample.settings.appearance.apply()
        self.sample = sample
    }

    func closeSample() { owner?.sample = nil }

    private func startSample() {
        settings.didPassLogin = true
        settings.didOnboard = true
        settings.didSeeGuide = true
        settings.lockScreenTimerOn = false
        SampleData.seed(store, today: Cal.startOfDay(AppClock.now), now: AppClock.now)
    }

    // MARK: 今日

    var todayBlocks: [PlanBlock] { store.blocks(on: AppClock.now) }

    /// 1日の流れを作る予定。時刻のない「やること」と、夜の睡眠は入れない。
    func flow(on day: Date) -> [PlanBlock] {
        store.blocks(on: day).timed.filter { !store.isNightSleep($0) }
    }

    func projectedEnd(now: Date = AppClock.now) -> Date? {
        let blocks = flow(on: now)
        // 食事や移動は、時刻になったら始めたものとみなす
        return ScheduleEngine.dayEnd(blocks.map(\.slot), remaining: activeBlocks.map { $0.remaining(at: now) },
                                     canBeLate: Set(store.focus(blocks).map(\.id)), now: now)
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

    /// その日に「集中した時間」。タイマーを同時に動かしていた分は、1回だけ数える。
    func focusTime(on day: Date, now: Date = AppClock.now) -> TimeInterval { focusTime(of: store.blocks(on: day), now: now) }

    func focusTime(of blocks: [PlanBlock], now: Date) -> TimeInterval {
        ScheduleEngine.unionLength(store.focus(blocks).flatMap(\.sessions).map { ($0.start, $0.end ?? now) })
    }

    /// いま始めるならこれ、という予定（時間内の予定、なければ次の予定）
    func nextBlock(now: Date = AppClock.now) -> PlanBlock? {
        store.blocks(on: now).timed.first { $0.isPending && $0.end > now }
    }

    func canWrap(now: Date = AppClock.now) -> Bool {
        let blocks = flow(on: now)
        return activeBlocks.isEmpty && !blocks.isEmpty && blocks.allSatisfy { $0.isDone || $0.end <= now }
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

    /// 動いている（一時停止中もふくむ）タイマー。新しく始めたものから。
    var activeBlocks: [PlanBlock] { store.activeBlocks }

    /// ほかのタイマーは止めない。いくつでも同時に計れる。
    func startTimer(_ block: PlanBlock) {
        guard !block.isActive || block.isPaused else { return }
        store.startSession(on: block, at: AppClock.now)
        settings.localTimers.insert(block.id)
        timerChanged(block)
    }

    /// 予定の長押し
    func startByHolding(_ block: PlanBlock) {
        guard !block.isDone else { return }
        if !block.isActive {
            startTimer(block)
            timerClosesItself = true
        }
        timerBlock = block
    }

    func togglePause(_ block: PlanBlock) {
        guard block.isActive else { return }
        if block.isPaused {
            store.startSession(on: block, at: AppClock.now)
        } else {
            store.closeSession(on: block, at: AppClock.now)
        }
        settings.localTimers.insert(block.id)
        timerChanged(block)
    }

    /// 丸いチェック。計っている予定なら、タイマーもここで終わる。
    func toggleDone(_ block: PlanBlock) {
        if block.isActive {
            finishTimer(block)
            return
        }
        if block.isDone { store.markNotDone(block) } else { store.markDone(block) }
        refreshLiveActivity()
    }

    /// タイマーを終わりにして、のびた分だけ、ぶつかる予定をうしろへ押す。
    /// `marksDone` が false なら、使った時間だけ残して、予定は終わりにしない（記録して終了）。
    func finishTimer(_ block: PlanBlock, marksDone: Bool = true) {
        guard block.isActive else { return }
        let now = AppClock.now
        store.stopTimer(block, at: now, marksDone: marksDone)
        let blocks = store.blocks(on: block.day).timed
        // きりのいい時刻になるように5分単位で切り上げる
        let fiveMinutes: TimeInterval = 5 * 60
        let free = Date(timeIntervalSinceReferenceDate:
            (now.timeIntervalSinceReferenceDate / fiveMinutes).rounded(.up) * fiveMinutes)
        if !block.isTimeless, now > block.end {
            store.move(ScheduleEngine.pushed(blocks.map(\.slot), busyUntil: free, now: now), in: blocks)
        }
        settings.localTimers.remove(block.id)
        NotificationService.cancelTimerEnd(block.id)
        if marksDone {
            var state = activityState(for: block)
            state.isFinished = true
            LiveActivityService.finish(state, for: block.id)
        } else {
            LiveActivityService.remove(block.id)
        }
        refreshLiveActivity()
    }

    /// この端末で始めたタイマーの札を、いまの中身に合わせる。
    func refreshLiveActivity() {
        guard mode != .sample else { return }
        let mine = activeBlocks.filter { settings.localTimers.contains($0.id) }
        LiveActivityService.removeAll(keeping: settings.lockScreenTimerOn ? Set(mine.map(\.id)) : [])
        guard settings.lockScreenTimerOn else { return }
        for block in mine { LiveActivityService.show(activityState(for: block), for: block.id) }
    }

    private func timerChanged(_ block: PlanBlock) {
        NotificationService.cancelTimerEnd(block.id)
        if settings.notificationsOn, !isDemo, block.isActive, !block.isPaused {
            NotificationService.scheduleTimerEnd(block, after: block.remaining(at: AppClock.now), next: nextBlock())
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
            tint: labels.label(for: block).tint,
            startsAt: AppClock.real(end.addingTimeInterval(-length)),
            endsAt: AppClock.real(end),
            pausedRemaining: block.isPaused ? left : nil,
            nextTitle: next?.title,
            nextStartsAt: next.map { AppClock.real($0.start) },
            isOpenEnded: block.hasLength ? nil : true
        )
    }

    /// ロック画面やウィジェットのボタンが押された時
    func perform(_ command: TimerCommand, on id: UUID) {
        guard let block = store.block(id: id), block.deletedAt == nil else { return }
        switch command {
        case .pause: togglePause(block)
        case .complete: if !block.isDone || block.isActive { toggleDone(block) }
        case .undo: if block.isDone { toggleDone(block) }
        case .stop: finishTimer(block, marksDone: false)
        case .start: startTimer(block)
        }
        settleInBackground()
    }

    /// 前の版で計っている途中だった予定を引きつぐ。
    private func takeOverOldTimer() {
        guard let id = settings.oldActiveBlockID else { return }
        settings.oldActiveBlockID = nil
        guard let block = store.block(id: id), block.deletedAt == nil, !block.isDone, !block.isActive else { return }
        block.activeSince = block.sessions.map(\.start).max() ?? AppClock.now
        settings.localTimers.insert(id)
        store.save()
    }

    /// きのうのタイマーを止め忘れていたら、予定の長さぶんだけ使ったことにして閉じる。
    private func closeForgottenTimers() {
        for block in activeBlocks where !Cal.isSameDay(block.day, AppClock.now) && block.isDue(at: AppClock.now) {
            // 夜をまたいで、いまも計っているものは止めない
            guard let started = block.sessions.map(\.start).max(), AppClock.now.timeIntervalSince(started) > 12 * 3600 else { continue }
            let closed = block.sessions.reduce(0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) }
            let length = block.hasLength ? block.plannedDuration : 3600
            let end = block.isPaused ? started : started.addingTimeInterval(max(0, length - closed))
            store.stopTimer(block, at: end, marksDone: true)
            settings.localTimers.remove(block.id)
            LiveActivityService.remove(block.id)
        }
    }

    // MARK: 変わったあとにすること

    /// 今日と明日の予定について、5分前と、10分ずれた時に知らせる。アプリからのひとことは1週間先まで。
    func refreshReminders() async {
        guard !isDemo else { return }
        let now = AppClock.now
        let today = Cal.startOfDay(now)
        let options = ReminderPlan.Options(before: settings.notificationsOn && settings.remindBeforeOn, late: settings.notificationsOn && settings.remindLateOn)
        let blocks = options.before || options.late ? store.blocks(from: today, to: Cal.adding(days: 2, to: today)) : []
        let plans = ReminderPlan.make(blocks, focus: Set(store.focus(blocks).map(\.id)), options: options, now: now)
        await NotificationService.replacePlanReminders(plans + voices(now: now))
    }

    private func voices(now: Date) -> [Reminder] {
        guard settings.notificationsOn, settings.didOnboard, !settings.voiceOn.isEmpty else {
            settings.weekNotices = settings.weekNotices.filter { $0 <= now && Cal.isSameDay($0, now) }
            return []
        }
        let sent = settings.weekNotices.filter { $0 <= now && Cal.isSameDay($0, now) }
        let times = Dictionary(uniqueKeysWithValues: settings.voiceOn.map { ($0, settings[$0]) })
        let days = (0..<VoiceNotice.days).map { Cal.adding(days: $0, to: Cal.startOfDay(now)) }.map { day in
            VoiceNotice.Day(day: day, flow: flow(on: day), focus: store.focus(store.blocks(on: day)).filter { !store.isNightSleep($0) },
                            goals: store.goals(in: Cal.mondayWeekStart(day)).map { .init(title: $0.title, count: $0.count, filled: store.filled($0)) })
        }
        let made = VoiceNotice.make(days, times: times, weekSentToday: !sent.isEmpty, now: now)
        settings.weekNotices = sent + made.filter { VoiceNotice.kind(of: $0.id) == .week }.map(\.date)
        return made
    }

    /// 押された通知。開いた時の動きが終わってから、その画面へ進む。
    @ObservationIgnored private var tappedNotice: VoiceKind?

    func open(_ notice: VoiceKind) {
        guard sample == nil else { return }
        tappedNotice = notice
        // まだ前に出ていない時は、出た時に showWelcomeIfNeeded が続きをする
        guard UIApplication.shared.applicationState == .active else { return }
        showWelcomeIfNeeded()
        // 予定を書いている途中などに押された時は、画面を動かさない
        if isRevealFinished { tappedNotice = nil }
    }

    /// 予定や記録が変わったあとに、アプリの外にあるもの（知らせ・ウィジェット・ほかの端末・AI）をそろえる。
    func settle() async {
        guard mode != .sample else { return }
        WidgetBridge.publish(self)
        await refreshReminders()
        await syncNow()
        await shareWithAI()
    }

    /// 直してすぐに閉じた時や、画面なしでボタンが押された時も、伝え終わるまで少しだけ動かしてもらう。
    func settleInBackground() {
        var id = UIBackgroundTaskIdentifier.invalid
        func finish() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(expirationHandler: finish)
        WidgetBridge.publish(self)
        Task {
            await settle()
            // 先に動いていた同期が、いまの変更も送ってくれる
            await sync.waitUntilIdle()
            finish()
        }
    }

    /// ほかの端末の変更を取りこむ。ログインしていなければ、日が変わった時の片づけだけをする。
    func syncNow() async {
        guard !isDemo else { return }
        let didChange = await sync.run(store: store, settings: settings, account: account)
        let isReady = account.server == nil || (sync.status == .idle && sync.lastSuccess != nil)
        if isReady, didChange || caughtUpDay != Cal.startOfDay(AppClock.now) { catchUp() }
        guard didChange else { return }
        // ほかの端末で止めたタイマーの、この端末の知らせと札を片づける
        for id in settings.localTimers {
            let block = store.block(id: id)
            if block?.isActive != true { settings.localTimers.remove(id) }
            if block?.isActive != true || block?.isPaused == true { NotificationService.cancelTimerEnd(id) }
        }
        refreshLiveActivity()
        WidgetBridge.publish(self)
    }

    // MARK: 使い方と、朝のまとめ

    /// ロゴの動きが終わっていて、ほかの画面が開いていない
    var isReadyForWelcome: Bool {
        isRevealFinished && settings.didOnboard && timerBlock == nil && !isShowingWrap && !isShowingGuide && summary == nil && openSheets == 0
    }

    /// これから出す「きのうのまとめ」の日
    private var morningDay: Date? {
        MorningSummary.dayToShow(last: settings.lastMorningDay, now: AppClock.now) { !store.blocks(on: $0).isEmpty }
    }

    enum TodayOpening { case logo, morning, ready }

    /// 「今日」の最初の動きを、いつ見せるか。「きのうのまとめ」の裏で終わらないように、閉じるまで待つ。
    var todayOpening: TodayOpening {
        guard isRevealFinished else { return .logo }
        guard !didPlayToday, settings.didSeeGuide else { return .ready }
        return summary?.isMorning == true || (summary == nil && morningDay != nil) ? .morning : .ready
    }

    /// 裏に残したまま次の日になっていたら、起動した時と同じ動きをもう一度見せる。見せる時は true。
    func reopenForNewDay(reduceMotion: Bool) -> Bool {
        let now = AppClock.now
        let isNewDay = MorningSummary.isNewDay(since: lastOpened, now: now)
        lastOpened = now
        guard isNewDay, !reduceMotion, sample == nil, isReadyForWelcome else { return false }
        tab = .today
        didPlayToday = false
        isRevealFinished = false
        return true
    }

    /// 開いた時に自動で出すもの。はじめての人には使い方、2日目からは前の日のまとめ。
    func showWelcomeIfNeeded() {
        guard isReadyForWelcome else { return }
        guard settings.didSeeGuide else {
            isShowingGuide = true
            return
        }
        if let notice = tappedNotice {
            tappedNotice = nil
            switch notice {
            case .morning:
                tab = .today
                todayDay = Cal.startOfDay(AppClock.now)
            case .week:
                reviewMode = .task
                tab = .review
                return
            case .evening:
                tab = .today
                summary = SummaryTarget(day: Cal.startOfDay(AppClock.now))
                return
            }
        }
        // 先にまとめを出してから「見た」にする。「今日」の動きが、その間に始まらないようにするため。
        if let day = morningDay { summary = SummaryTarget(day: day, isMorning: true) }
        settings.lastMorningDay = MorningSummary.logicalDay(AppClock.now)
    }

    // MARK: カレンダー

    /// 予定やタイマーの画面を開いている
    var isEditing: Bool { openSheets > 0 || timerBlock != nil }

    /// 読みこむのは今日から5週間ぶん。過去の予定はあとから増やさない。
    func syncCalendar() {
        guard !isDemo, settings.calendarOn, calendar.isAuthorized else { return }
        // 開いている予定が、読み直しで消えないようにする。閉じた時にもう一度呼ばれる。
        guard !isEditing else { return }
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
        if count > 0 { arrivedPlans = count }
        await connector.acknowledge(deliveries)
    }

    /// 許可されなかった時は false を返す。
    func setCalendar(_ on: Bool) async -> Bool {
        if isDemo {
            settings.calendarOn = on
            return true
        }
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
        if mode == .sample {
            settings.notificationsOn = on
            return true
        }
        guard on else {
            settings.notificationsOn = false
            NotificationService.cancelEverything()
            return true
        }
        settings.notificationsOn = await NotificationService.requestAccess()
        for block in activeBlocks { timerChanged(block) }
        await refreshReminders()
        return settings.notificationsOn
    }

    func setReminder(_ option: ReferenceWritableKeyPath<AppSettings, Bool>, _ on: Bool) {
        settings[keyPath: option] = on
        Task { await refreshReminders() }
    }

    func setVoice(_ kind: VoiceKind, _ on: Bool) {
        if on { settings.voiceOn.insert(kind) } else { settings.voiceOn.remove(kind) }
        Task { await refreshReminders() }
    }

    func setVoice(_ kind: VoiceKind, minutes: Int) {
        settings[kind] = minutes
        Task { await refreshReminders() }
    }

    func setLockScreenTimer(_ on: Bool) {
        settings.lockScreenTimerOn = on
        refreshLiveActivity()
    }

    /// AIに見せる写しを新しくする。オフなら、サーバーに残っている写しを消す。
    func shareWithAI() async {
        guard !isDemo else { return }
        await connector.share(settings.sharesWithAI ? AISnapshot.make(self) : nil)
        // 送っている間にスイッチを切ったら、いま置いた写しも消す
        if !settings.sharesWithAI { await connector.share(nil) }
    }

    // MARK: アカウント削除

    enum DeleteFailure: Error { case needsLogin }

    /// `onlyHere` なら、サーバーの分には触れずに、この端末の分だけを消す（ほかの端末で先にアカウントを消した時など）。
    func deleteAccount(onlyHere: Bool = false) async throws {
        // ログアウトしたままでは、サーバーのデータを消せない。「消した」と言わずに、先にログインしてもらう。
        if !onlyHere, !isDemo, account.server == nil, sync.hasServerData { throw DeleteFailure.needsLogin }
        try await connector.disconnect()
        if !onlyHere { try await account.deleteFromServer() }
        NotificationService.cancelEverything()
        LiveActivityService.removeAll()
        timerBlock = nil
        isShowingWrap = false
        summary = nil
        arrivedPlans = nil
        isShowingGuide = false
        account.forget()
        sync.reset()
        tab = .today
        // 先にはじめの画面へ切りかえる。消した予定を、まだ出ている画面が読もうとすると落ちる。
        settings.reset()
        try? await Task.sleep(for: .seconds(0.3))
        store.deleteEverything()
        labels.reset()
        WidgetBridge.publish(self)
    }
}
