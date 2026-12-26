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

    init(inMemory: Bool) {
        let schema = Schema([PlanBlock.self, ActualSession.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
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

    /// これから先の予定は数えない。終わった予定か、時刻を過ぎた予定だけで割合を出す。
    func stats(_ blocks: [PlanBlock], now: Date) -> PlanStats {
        blocks.reduce(PlanStats()) { total, block in
            guard block.isDone || block.end <= now else { return total }
            let actual = block.actualDuration(at: now)
            // 丸いチェックだけで終わりにした予定は、時間の記録は無くても「できた」と数える
            let achieved = block.isDone && block.sessions.isEmpty ? block.plannedDuration : min(actual, block.plannedDuration)
            return total + PlanStats(planned: block.plannedDuration, actual: actual,
                                     achieved: achieved, over: block.over(at: now))
        }
    }

    // MARK: 書く

    @discardableResult
    func add(title: String, start: Date, end: Date) -> PlanBlock {
        let block = PlanBlock(title: title, start: start, end: end, day: Cal.startOfDay(start))
        context.insert(block)
        save()
        return block
    }

    func edit(_ block: PlanBlock, title: String, start: Date, end: Date) {
        block.title = title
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
