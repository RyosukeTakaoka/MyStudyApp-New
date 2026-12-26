import Foundation
import Observation
import SwiftData

/// 外から入ってくる予定の形。iPhoneのカレンダーは、これにそろえて渡す。
struct IncomingPlan {
    var externalID: String
    var title: String
    var start: Date
    var end: Date
}

/// 予定と実際の記録の出し入れ。書きこみは必ずここを通す。ほかの端末との同期は SyncRecords.swift。
@MainActor @Observable
final class ScheduleStore {
    @ObservationIgnored let context: ModelContext
    /// 書きこむたびに増える。画面はこれを見て描き直す。
    private(set) var revision = 0
    let labels: LabelBook

    /// `url` はテスト用。ふだんは決まった場所に保存する。
    init(inMemory: Bool, labels: LabelBook? = nil, url: URL? = nil) {
        self.labels = labels ?? LabelBook()
        let schema = Schema([PlanBlock.self, ActualSession.self, WeekGoal.self, DayNote.self, RepeatRule.self])
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0) }
            // ウィジェット用の置き場（App Group）を足しても、予定の保存場所は前の版から動かさない
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none)
        do {
            // はじめて開いた時はフォルダがまだないので、先に作っておく
            if !inMemory {
                try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            }
            context = ModelContext(try ModelContainer(for: schema, configurations: configuration))
        } catch {
            fatalError("保存場所を開けませんでした: \(error)")
        }
    }

    // MARK: 読む

    func blocks(on day: Date) -> [PlanBlock] {
        let start = Cal.startOfDay(day)
        return blocks(from: start, to: Cal.adding(days: 1, to: start))
    }

    func blocks(from: Date, to: Date) -> [PlanBlock] {
        _ = revision
        let descriptor = FetchDescriptor<PlanBlock>(
            predicate: #Predicate { $0.deletedAt == nil && $0.day >= from && $0.day < to },
            sortBy: [SortDescriptor(\.start), SortDescriptor(\.end)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// タイマーが動いている（一時停止中もふくむ）予定。新しく始めたものから。
    var activeBlocks: [PlanBlock] {
        _ = revision
        let found = (try? context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.activeSince != nil && $0.deletedAt == nil }))) ?? []
        return found.sorted { ($0.activeSince ?? .distantPast) > ($1.activeSince ?? .distantPast) }
    }

    func block(id: UUID) -> PlanBlock? {
        _ = revision
        return try? context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.id == id })).first
    }

    /// 食事・移動・睡眠などは、割合にも「集中した時間」にも入れない
    func focus(_ blocks: [PlanBlock]) -> [PlanBlock] { blocks.filter { !labels.label(for: $0).isLife } }

    /// 夜の睡眠。1日の終わりの時刻には数えない（昼寝は数える）。
    func isNightSleep(_ block: PlanBlock) -> Bool {
        guard labels.label(for: block).id == LabelWords.sleep.id else { return false }
        let minutes = Cal.minutes(of: block.start)
        return minutes >= 20 * 60 || minutes < 5 * 60
    }

    /// これから先の予定は数えない。終わった予定か、時刻を過ぎた予定だけで割合を出す。
    func stats(_ blocks: [PlanBlock], now: Date) -> PlanStats {
        focus(blocks).reduce(PlanStats()) { total, block in
            guard block.isDone || block.isDue(at: now) else { return total }
            let actual = block.actualDuration(at: now)
            // 丸いチェックだけで終わりにした予定は、時間の記録は無くても「できた」と数える
            let achieved = block.isDone && block.sessions.isEmpty ? block.plannedDuration : min(actual, block.plannedDuration)
            return total + PlanStats(planned: block.plannedDuration, actual: actual,
                                     achieved: achieved, over: block.over(at: now))
        }
    }

    // MARK: 書く

    @discardableResult
    func add(title: String, start: Date, end: Date, isTimeless: Bool = false, note: String = "", goalID: UUID? = nil) -> PlanBlock {
        let block = PlanBlock(title: title, start: start, end: end, day: Cal.startOfDay(start))
        block.isTimeless = isTimeless
        block.note = note
        block.goalID = goalID
        context.insert(block)
        save()
        return block
    }

    func edit(_ block: PlanBlock, title: String, start: Date, end: Date, isTimeless: Bool = false, note: String = "", goalID: UUID? = nil) {
        block.title = title
        block.isTimeless = isTimeless
        block.note = note
        block.goalID = goalID
        block.start = start
        block.end = end
        block.day = Cal.startOfDay(start)
        touch(block)
        save()
    }

    func delete(_ block: PlanBlock) {
        remove(block)
        save()
    }

    /// 消したしるしを付ける。ほかの端末でも消えるように、データそのものは残す。
    private func remove(_ block: PlanBlock) {
        block.deletedAt = .now
        block.activeSince = nil
        changed(block)
    }

    /// 同じ時刻のまま、次の日へ移す
    func moveToNextDay(_ block: PlanBlock) {
        let (start, end) = (Cal.adding(days: 1, to: block.start), Cal.adding(days: 1, to: block.end))
        block.start = start
        block.end = end
        block.day = Cal.startOfDay(start)
        touch(block)
        save()
    }

    /// 予定の開始時刻をまとめて動かす。長さは変えない。
    func move(_ starts: [UUID: Date], in blocks: [PlanBlock]) {
        for block in blocks {
            guard let start = starts[block.id], start != block.start else { continue }
            block.end = start.addingTimeInterval(block.plannedDuration)
            block.start = start
            touch(block)
        }
        save()
    }

    /// タイマーを始める。一時停止からの再開もこれ。
    func startSession(on block: PlanBlock, at date: Date) {
        let session = ActualSession(start: date)
        context.insert(session)
        session.block = block
        if block.activeSince == nil { block.activeSince = date }
        changed(block)
        save()
    }

    /// 一時停止
    func closeSession(on block: PlanBlock, at date: Date) {
        for session in block.sessions where session.end == nil { session.end = max(date, session.start) }
        changed(block)
        save()
    }

    /// タイマーを終わりにする
    func stopTimer(_ block: PlanBlock, at date: Date, marksDone: Bool) {
        closeSession(on: block, at: date)
        block.activeSince = nil
        if marksDone { block.isDone = true }
        save()
    }

    func markDone(_ block: PlanBlock) {
        block.isDone = true
        changed(block)
        save()
    }

    func markNotDone(_ block: PlanBlock) {
        block.isDone = false
        changed(block)
        save()
    }

    /// タイマーを使わなかった予定を「予定どおりできた」として記録する。
    func recordAsPlanned(_ block: PlanBlock) {
        guard block.sessions.isEmpty else { return }
        let session = ActualSession(start: block.start, end: block.end)
        context.insert(session)
        session.block = block
        markDone(block)
    }

    func clearRecord(_ block: PlanBlock) {
        for session in block.sessions { context.delete(session) }
        block.sessions = []
        block.isDone = false
        changed(block)
        save()
    }

    // MARK: 実際の記録を直す

    func addSession(to block: PlanBlock, start: Date, end: Date) {
        let session = ActualSession(start: start, end: end)
        context.insert(session)
        session.block = block
        changed(block)
        save()
    }

    func edit(_ session: ActualSession, start: Date, end: Date) {
        session.start = start
        session.end = max(start, end)
        session.block.map(changed)
        save()
    }

    func delete(_ session: ActualSession) {
        session.block.map(changed)
        context.delete(session)
        save()
    }

    // MARK: くり返し

    /// 先の予定を作っておく長さ
    static let repeatDays = 56

    func rule(for block: PlanBlock) -> RepeatRule? {
        guard let id = block.repeatID else { return nil }
        return try? context.fetch(FetchDescriptor<RepeatRule>(predicate: #Predicate { $0.id == id })).first
    }

    /// 決まりを1つ足して、最初の8週間分を作る。
    @discardableResult
    func addRepeat(title: String, start: Date, end: Date, isTimeless: Bool, note: String, weekdays: Set<Int>, from day: Date) -> RepeatRule {
        let rule = RepeatRule(title: title, weekdays: weekdays, startMinutes: isTimeless ? 0 : Cal.minutes(of: start),
                              lengthMinutes: Int(end.timeIntervalSince(start) / 60), isTimeless: isTimeless, note: note, firstDay: Cal.startOfDay(day))
        context.insert(rule)
        make(rule, from: rule.firstDay, now: AppClock.now)
        save()
        return rule
    }

    /// `day` からあとの、まだ始めていない分を消して、もう作らないようにする。
    func endRepeat(_ rule: RepeatRule, from day: Date) {
        rule.endDay = Cal.startOfDay(day)
        rule.updatedAt = Self.later(than: rule.updatedAt)
        rule.needsSync = true
        for block in made(from: rule) where block.deletedAt == nil && block.day >= day && block.isPending { remove(block) }
        save()
    }

    /// 終わった決まりから作られたままの予定を片づける。ほかの端末でくり返しをやめた時に、この端末が先に作っていた分。
    func removeLeftovers(of rule: RepeatRule) {
        guard let end = rule.endDay else { return }
        for block in made(from: rule) where block.day >= end && isUntouched(block) {
            // いま消したことにすると、ほかの端末で計った同じ予定まで消してしまう。作ったままのものより、少しだけ新しくする。
            let made = block.updatedAt
            remove(block)
            block.updatedAt = made.addingTimeInterval(0.001)
            block.deletedAt = block.updatedAt
        }
    }

    /// この予定からあとを、まとめて新しい中身に変える。`weekdays` が空なら、くり返しをやめる。
    func changeRepeat(from block: PlanBlock, title: String, start: Date, end: Date, isTimeless: Bool, note: String, goalID: UUID?, weekdays: Set<Int>) {
        if let rule = rule(for: block) { endRepeat(rule, from: Cal.adding(days: 1, to: block.day)) }
        edit(block, title: title, start: start, end: end, isTimeless: isTimeless, note: note, goalID: goalID)
        block.repeatID = weekdays.isEmpty ? nil : addRepeat(title: title, start: start, end: end, isTimeless: isTimeless, note: note,
                                                            weekdays: weekdays, from: Cal.adding(days: 1, to: block.day)).id
        save()
    }

    /// 日が進んだ分だけ、先の予定を足す。
    func extendRepeats(now: Date) {
        let rules = (try? context.fetch(FetchDescriptor<RepeatRule>())) ?? []
        let count = rules.reduce(0) { $0 + make($1, from: max($1.firstDay, Cal.startOfDay(now)), now: now) }
        if count > 0 { save() }
    }

    private func made(from rule: RepeatRule) -> [PlanBlock] {
        let id = rule.id
        return (try? context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.repeatID == id }))) ?? []
    }

    @discardableResult
    private func make(_ rule: RepeatRule, from first: Date, now: Date) -> Int {
        let last = min(Cal.adding(days: Self.repeatDays, to: Cal.startOfDay(now)), rule.endDay ?? .distantFuture)
        let weekdays = rule.weekdays
        // 消した分も番号は残っているので、また出てくることはない
        let known = Set(made(from: rule).map(\.id))
        var count = 0
        var day = first
        while day < last {
            defer { day = Cal.adding(days: 1, to: day) }
            let id = UUID(stable: "\(rule.id.uuidString)|\(Cal.key(day))")
            // 別の決まりに付けかえた予定も、同じ番号のまま残っている。上から書きつぶさない。
            guard weekdays.contains(Cal.mondayIndex(day)), !known.contains(id), block(id: id) == nil else { continue }
            let start = Cal.time(rule.startMinutes, on: day)
            let block = PlanBlock(title: rule.title, start: start, end: start.addingTimeInterval(TimeInterval(rule.lengthMinutes) * 60), day: day)
            block.id = id
            block.isTimeless = rule.isTimeless
            block.note = rule.note
            block.repeatID = rule.id
            // 決まりを作った時刻にしておくと、ほかの端末で直した分が、作りっぱなしの分に負けない
            block.updatedAt = rule.updatedAt
            context.insert(block)
            count += 1
        }
        return count
    }

    // MARK: 今週のタスク

    func goals(in week: Date) -> [WeekGoal] {
        _ = revision
        return (try? context.fetch(FetchDescriptor<WeekGoal>(predicate: #Predicate { $0.week == week && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    /// 目標につないだ予定（その週の分だけ）
    func plans(for goal: WeekGoal) -> [PlanBlock] {
        blocks(from: goal.week, to: Cal.adding(days: 7, to: goal.week)).filter { $0.goalID == goal.id }
    }

    func filled(_ goal: WeekGoal) -> Int {
        min(goal.count, goal.checked + plans(for: goal).filter(\.isDone).count)
    }

    func addGoal(title: String, week: Date, count: Int) {
        context.insert(WeekGoal(title: title, week: week, count: count))
        save()
    }

    func edit(_ goal: WeekGoal, title: String, count: Int) {
        goal.title = title
        goal.count = count
        goal.checked = min(goal.checked, count)
        changed(goal)
        save()
    }

    /// しるしを押した時。付いているものを押すと1つ減る（予定とつないだ分は、予定の方でもどす）。
    func tapBox(_ index: Int, of goal: WeekGoal) {
        goal.checked = max(0, goal.checked + (index < filled(goal) ? -1 : 1))
        changed(goal)
        save()
    }

    func delete(_ goal: WeekGoal) {
        for block in plans(for: goal) {
            block.goalID = nil
            changed(block)
        }
        goal.deletedAt = .now
        changed(goal)
        save()
    }

    // MARK: ひとことメモ

    func note(on day: Date) -> String { dayNote(day)?.text ?? "" }

    func setNote(_ text: String, on day: Date) {
        if let note = dayNote(day) {
            note.text = text
            note.updatedAt = Self.later(than: note.updatedAt)
            note.needsSync = true
        } else if !text.isEmpty {
            context.insert(DayNote(day: day, text: text))
        }
        save()
    }

    func dayNote(_ day: Date) -> DayNote? {
        _ = revision
        return try? context.fetch(FetchDescriptor<DayNote>(predicate: #Predicate { $0.day == day })).first
    }

    /// 外から来た予定をまとめて反映する。アプリで直した予定・始めた予定・消した予定はそのまま残す。
    func sync(_ incoming: [IncomingPlan], source: PlanSource, from: Date, to: Date) {
        let raw = source.rawValue
        let descriptor = FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.sourceRaw == raw && $0.day >= from && $0.day < to })
        let existing = (try? context.fetch(descriptor)) ?? []
        var byID = Dictionary(existing.compactMap { block in block.externalID.map { ($0, block) } },
                              uniquingKeysWith: { first, _ in first })
        for plan in incoming {
            let id = UUID(stable: "\(raw)|\(plan.externalID)")
            if let block = byID.removeValue(forKey: plan.externalID) ?? block(id: id) {
                // カレンダーから一度消えて、またもどってきた
                if block.isGoneFromCalendar { block.deletedAt = nil }
                guard isUntouched(block) else { continue }
                block.title = plan.title
                block.start = plan.start
                block.end = plan.end
                block.day = Cal.startOfDay(plan.start)
            } else if let old = existing.first(where: { $0.title == plan.title && $0.start == plan.start && !isUntouched($0) }) {
                // 前の版で読みこんで、もう使った予定。番号の付け方が変わったので、付けかえるだけにする。
                old.externalID = plan.externalID
            } else {
                // 同じカレンダーの予定は、iPhoneでもiPadでも同じ番号になる
                let block = PlanBlock(title: plan.title, start: plan.start, end: plan.end,
                                      day: Cal.startOfDay(plan.start), source: source, externalID: plan.externalID)
                block.id = id
                // 読みこんだだけの予定は送らない。ほかの端末でもう始めた・消したという知らせには、いつでも負ける。
                block.markAsImported()
                context.insert(block)
            }
        }
        // 出ている画面が読んでいるかもしれないので、ここでは外すだけにして、次に起動した時に消す
        for block in byID.values where isUntouched(block) { block.deletedAt = .now }
        save()
    }

    /// カレンダーから無くなった予定を片づける。画面が出る前に呼ぶ。
    func purgeGoneImports() {
        let raw = PlanSource.calendar.rawValue
        let gone = ((try? context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.sourceRaw == raw && $0.deletedAt != nil }))) ?? []).filter(\.isGoneFromCalendar)
        guard !gone.isEmpty else { return }
        gone.forEach(context.delete)
        save()
    }

    /// AIから届いた予定を入れて、新しく入った数を返す。同じものが2回届いても、1回しか入れない。
    /// 立て直しの時は、その日のAIの予定のうち、まだ始めていない・直していない・時間が過ぎていないものと入れかえる。
    @discardableResult
    func receive(_ deliveries: [PlanDelivery], now: Date) -> Int {
        let raw = PlanSource.ai.rawValue
        var added = 0
        for delivery in deliveries {
            let existing = (try? context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.sourceRaw == raw }))) ?? []
            let known = Set(existing.compactMap(\.externalID))
            let prefix = delivery.id + "#"
            if delivery.replacesDays {
                let days = Set(delivery.plans.map { Cal.startOfDay($0.start) })
                for block in existing where days.contains(block.day) && !block.isDue(at: now) && isUntouched(block)
                    && block.externalID?.hasPrefix(prefix) != true {
                    remove(block)
                }
            }
            for (index, plan) in delivery.plans.enumerated() where !known.contains(prefix + "\(index)") {
                let block = PlanBlock(title: plan.title, start: plan.start, end: plan.end,
                                      day: Cal.startOfDay(plan.start), source: .ai, externalID: prefix + "\(index)")
                block.isTimeless = plan.timeless ?? false
                context.insert(block)
                added += 1
            }
        }
        save()
        return added
    }

    /// 前の版で読みこんだだけのカレンダーの予定にも、同じしるしを付ける。
    func markOldImports() {
        let raw = PlanSource.calendar.rawValue
        for block in (try? context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.sourceRaw == raw }))) ?? [] where isUntouched(block) { block.markAsImported() }
        save()
    }

    func deleteEverything() {
        for block in (try? context.fetch(FetchDescriptor<PlanBlock>())) ?? [] { context.delete(block) }
        for session in (try? context.fetch(FetchDescriptor<ActualSession>())) ?? [] { context.delete(session) }
        for goal in (try? context.fetch(FetchDescriptor<WeekGoal>())) ?? [] { context.delete(goal) }
        for note in (try? context.fetch(FetchDescriptor<DayNote>())) ?? [] { context.delete(note) }
        for rule in (try? context.fetch(FetchDescriptor<RepeatRule>())) ?? [] { context.delete(rule) }
        save()
    }

    func save() {
        do { try context.save() } catch { assertionFailure("保存に失敗: \(error)") }
        revision += 1
    }

    private func touch(_ block: PlanBlock) {
        block.isEdited = true
        changed(block)
    }

    private func changed(_ block: PlanBlock) {
        block.updatedAt = Self.later(than: block.updatedAt)
        block.needsSync = true
    }

    private func changed(_ goal: WeekGoal) {
        goal.updatedAt = Self.later(than: goal.updatedAt)
        goal.needsSync = true
    }

    /// ほかの端末の時計が進んでいても、あとから直した方が必ず新しくなるようにする
    private static func later(than old: Date) -> Date { max(.now, old.addingTimeInterval(0.001)) }

    func isUntouched(_ block: PlanBlock) -> Bool {
        !block.isEdited && block.isPending && block.deletedAt == nil
    }
}
