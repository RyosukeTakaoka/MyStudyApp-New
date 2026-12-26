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

/// 予定と実際の記録の出し入れ。書きこみは必ずここを通す（あとで同期を足す場所もここ）。
@MainActor @Observable
final class ScheduleStore {
    @ObservationIgnored let context: ModelContext
    /// 書きこむたびに増える。画面はこれを見て描き直す。
    private(set) var revision = 0
    let labels: LabelBook

    /// `url` はテスト用。ふだんは決まった場所に保存する。
    init(inMemory: Bool, labels: LabelBook? = nil, url: URL? = nil) {
        self.labels = labels ?? LabelBook()
        let schema = Schema([PlanBlock.self, ActualSession.self, WeekGoal.self, DayNote.self])
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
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
        block.deletedAt = .now
        block.updatedAt = .now
        save()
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

    func startSession(on block: PlanBlock, at date: Date) {
        let session = ActualSession(start: date)
        context.insert(session)
        session.block = block
        block.updatedAt = .now
        save()
    }

    func closeSession(on block: PlanBlock, at date: Date) {
        for session in block.sessions where session.end == nil { session.end = max(date, session.start) }
        block.updatedAt = .now
        save()
    }

    func markDone(_ block: PlanBlock) {
        block.isDone = true
        block.updatedAt = .now
        save()
    }

    func markNotDone(_ block: PlanBlock) {
        block.isDone = false
        block.updatedAt = .now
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
        block.updatedAt = .now
        save()
    }

    // MARK: 実際の記録を直す

    func addSession(to block: PlanBlock, start: Date, end: Date) {
        let session = ActualSession(start: start, end: end)
        context.insert(session)
        session.block = block
        block.updatedAt = .now
        save()
    }

    func edit(_ session: ActualSession, start: Date, end: Date) {
        session.start = start
        session.end = max(start, end)
        session.block?.updatedAt = .now
        save()
    }

    func delete(_ session: ActualSession) {
        session.block?.updatedAt = .now
        context.delete(session)
        save()
    }

    // MARK: 今週の箱

    func goals(in week: Date) -> [WeekGoal] {
        _ = revision
        return (try? context.fetch(FetchDescriptor<WeekGoal>(predicate: #Predicate { $0.week == week }, sortBy: [SortDescriptor(\.createdAt)]))) ?? []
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
        save()
    }

    /// 箱を押した時。うまっている箱を押すと1つ減る（予定とつないだ分は、予定の方でもどす）。
    func tapBox(_ index: Int, of goal: WeekGoal) {
        goal.checked = max(0, goal.checked + (index < filled(goal) ? -1 : 1))
        save()
    }

    func delete(_ goal: WeekGoal) {
        for block in plans(for: goal) { block.goalID = nil }
        context.delete(goal)
        save()
    }

    // MARK: ひとことメモ

    func note(on day: Date) -> String { dayNote(day)?.text ?? "" }

    func setNote(_ text: String, on day: Date) {
        if let note = dayNote(day) { note.text = text } else if !text.isEmpty { context.insert(DayNote(day: day, text: text)) }
        save()
    }

    private func dayNote(_ day: Date) -> DayNote? {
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
            if let block = byID.removeValue(forKey: plan.externalID) {
                guard isUntouched(block) else { continue }
                block.title = plan.title
                block.start = plan.start
                block.end = plan.end
                block.day = Cal.startOfDay(plan.start)
            } else {
                context.insert(PlanBlock(title: plan.title, start: plan.start, end: plan.end,
                                         day: Cal.startOfDay(plan.start), source: source, externalID: plan.externalID))
            }
        }
        for block in byID.values where isUntouched(block) { context.delete(block) }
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
                for block in existing where days.contains(block.day) && block.end > now && isUntouched(block)
                    && block.externalID?.hasPrefix(prefix) != true {
                    context.delete(block)
                }
            }
            for (index, plan) in delivery.plans.enumerated() where !known.contains(prefix + "\(index)") {
                context.insert(PlanBlock(title: plan.title, start: plan.start, end: plan.end,
                                         day: Cal.startOfDay(plan.start), source: .ai, externalID: prefix + "\(index)"))
                added += 1
            }
        }
        save()
        return added
    }

    func deleteEverything() {
        for block in (try? context.fetch(FetchDescriptor<PlanBlock>())) ?? [] { context.delete(block) }
        for session in (try? context.fetch(FetchDescriptor<ActualSession>())) ?? [] { context.delete(session) }
        for goal in (try? context.fetch(FetchDescriptor<WeekGoal>())) ?? [] { context.delete(goal) }
        for note in (try? context.fetch(FetchDescriptor<DayNote>())) ?? [] { context.delete(note) }
        save()
    }

    func save() {
        do { try context.save() } catch { assertionFailure("保存に失敗: \(error)") }
        revision += 1
    }

    private func touch(_ block: PlanBlock) {
        block.isEdited = true
        block.updatedAt = .now
    }

    private func isUntouched(_ block: PlanBlock) -> Bool {
        !block.isEdited && block.isPending && block.deletedAt == nil
    }
}
