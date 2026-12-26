import Foundation
import SwiftData

/// サーバーとやりとりする1件。`updated` が新しい方を残す。
struct SyncRecord {
    enum Kind: String { case plan, `repeat`, goal, note, labels, prefs }
    let kind: Kind
    let id: String
    let updated: Int64
    let data: [String: Any]

    var json: [String: Any] { ["kind": kind.rawValue, "id": id, "updated": updated, "data": data] }

    init(kind: Kind, id: String, updated: Int64, value: some Encodable) throws {
        self.kind = kind
        self.id = id
        self.updated = updated
        data = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] ?? [:]
    }

    /// 知らない種類は nil（新しい版だけが使うものを、古い版で受け取った時）
    init?(json: [String: Any]) {
        guard let kind = (json["kind"] as? String).flatMap(Kind.init), let id = json["id"] as? String,
              let updated = json["updated"] as? NSNumber, let data = json["data"] as? [String: Any] else { return nil }
        self.kind = kind
        self.id = id
        self.updated = updated.int64Value
        self.data = data
    }

    func value<T: Decodable>(_ type: T.Type) -> T? {
        guard let body = try? JSONSerialization.data(withJSONObject: data) else { return nil }
        return try? JSONDecoder().decode(type, from: body)
    }
}

struct PlanData: Codable {
    struct Session: Codable { var id: UUID, start: Int64, end: Int64? }
    var title: String
    var day: String
    var start: Int64
    var end: Int64
    var source: String
    var externalID: String?
    var isEdited: Bool
    var isDone: Bool
    var created: Int64
    var isTimeless: Bool
    var note: String
    var goalID: UUID?
    var activeSince: Int64?
    var repeatID: UUID?
    var sessions: [Session]
    var isDeleted: Bool
}

struct RepeatData: Codable {
    var title: String, weekdayBits: Int, startMinutes: Int, lengthMinutes: Int, isTimeless: Bool, note: String, firstDay: String, endDay: String?
}

struct GoalData: Codable { var title: String, week: String, count: Int, checked: Int, created: Int64, isDeleted: Bool }
struct NoteData: Codable { var text: String }
struct LabelsData: Codable { var custom: [PlanLabel], chosen: [String: String] }
struct PrefsData: Codable { var finish: Int, weekday: Int, weekend: Int }

extension ScheduleStore {
    /// まだ送っていない変更。iPhoneのカレンダーから読んだだけの予定は、しるしが付かないので入らない。
    func pendingRecords() throws -> [SyncRecord] {
        var records: [SyncRecord] = []
        // iPhoneのカレンダーから外れただけのものは、「消した」とは伝えない
        for block in try context.fetch(FetchDescriptor<PlanBlock>(predicate: #Predicate { $0.needsSync })) where !block.isGoneFromCalendar {
            records.append(try SyncRecord(kind: .plan, id: block.id.uuidString, updated: block.updatedAt.milliseconds, value: PlanData(block)))
        }
        for rule in try context.fetch(FetchDescriptor<RepeatRule>(predicate: #Predicate { $0.needsSync })) {
            let data = RepeatData(title: rule.title, weekdayBits: rule.weekdayBits, startMinutes: rule.startMinutes, lengthMinutes: rule.lengthMinutes,
                                  isTimeless: rule.isTimeless, note: rule.note, firstDay: Cal.key(rule.firstDay), endDay: rule.endDay.map(Cal.key))
            records.append(try SyncRecord(kind: .repeat, id: rule.id.uuidString, updated: rule.updatedAt.milliseconds, value: data))
        }
        for goal in try context.fetch(FetchDescriptor<WeekGoal>(predicate: #Predicate { $0.needsSync })) {
            let isDeleted = goal.deletedAt != nil
            let data = GoalData(title: isDeleted ? "" : goal.title, week: Cal.key(goal.week), count: goal.count, checked: goal.checked,
                                created: goal.createdAt.milliseconds, isDeleted: isDeleted)
            records.append(try SyncRecord(kind: .goal, id: goal.id.uuidString, updated: max(1, goal.updatedAt.milliseconds), value: data))
        }
        for note in try context.fetch(FetchDescriptor<DayNote>(predicate: #Predicate { $0.needsSync })) {
            records.append(try SyncRecord(kind: .note, id: Cal.key(note.day), updated: max(1, note.updatedAt.milliseconds), value: NoteData(text: note.text)))
        }
        if labels.needsSync, labels.updated > 0 {
            records.append(try SyncRecord(kind: .labels, id: "labels", updated: labels.updated, value: labels.shared))
        }
        return records
    }

    /// 送り終えたしるしを付ける。送っている間にまた直したものは、次にもう一度送る。
    func markSent(_ records: [SyncRecord]) {
        for record in records {
            switch record.kind {
            case .plan:
                if let block = UUID(uuidString: record.id).flatMap(block(id:)), block.updatedAt.milliseconds == record.updated { block.needsSync = false }
            case .repeat:
                if let rule = rule(id: record.id), rule.updatedAt.milliseconds == record.updated { rule.needsSync = false }
            case .goal:
                if let goal = goal(id: record.id), max(1, goal.updatedAt.milliseconds) == record.updated { goal.needsSync = false }
            case .note:
                if let note = Cal.day(record.id).flatMap(dayNote), max(1, note.updatedAt.milliseconds) == record.updated { note.needsSync = false }
            case .labels:
                if labels.updated == record.updated { labels.needsSync = false }
            case .prefs: break
            }
        }
        try? context.save()
    }

    /// 別のアカウントに初めて入った時は、いま端末にあるものを全部送り直す。
    func markEverythingUnsent() {
        for block in (try? context.fetch(FetchDescriptor<PlanBlock>())) ?? [] where !block.isOnlyImported && !block.isGoneFromCalendar { block.needsSync = true }
        for rule in (try? context.fetch(FetchDescriptor<RepeatRule>())) ?? [] { rule.needsSync = true }
        for goal in (try? context.fetch(FetchDescriptor<WeekGoal>())) ?? [] { goal.needsSync = true }
        for note in (try? context.fetch(FetchDescriptor<DayNote>())) ?? [] { note.needsSync = true }
        labels.needsSync = true
        try? context.save()
    }

    /// もう送り終えたものは、サーバーが選んだ方にいつでもそろえる（端末の時計が進んでいても、置いていかれない）。
    /// まだ送っていないものは、新しい方を残す。
    private func shouldTake(_ record: SyncRecord, over old: Date, isWaiting: Bool) -> Bool {
        isWaiting ? record.updated > max(1, old.milliseconds) : record.updated != old.milliseconds
    }

    /// ほかの端末の変更を入れて、画面に関わる変化があったかを返す。端末の方が新しければ、何もしない。
    @discardableResult
    func apply(_ records: [SyncRecord]) -> Bool {
        var didChange = false
        for record in records {
            switch record.kind {
            case .plan: didChange = applyPlan(record) || didChange
            case .repeat: didChange = applyRepeat(record) || didChange
            case .goal: didChange = applyGoal(record) || didChange
            case .note: didChange = applyNote(record) || didChange
            case .labels:
                if let data = record.value(LabelsData.self) { didChange = labels.apply(data, updated: record.updated) || didChange }
            case .prefs: break
            }
        }
        if didChange { save() }
        return didChange
    }

    private func applyPlan(_ record: SyncRecord) -> Bool {
        guard let id = UUID(uuidString: record.id), let data = record.value(PlanData.self), let day = Cal.day(data.day) else { return false }
        let old = block(id: id)
        if let old, !shouldTake(record, over: old.updatedAt, isWaiting: old.needsSync) { return false }
        let block = old ?? PlanBlock(title: data.title, start: day, end: day, day: day)
        if old == nil {
            block.id = id
            context.insert(block)
        }
        block.title = data.title
        block.day = day
        block.start = data.isTimeless ? day : Date(milliseconds: data.start)
        block.end = data.isTimeless ? day.addingTimeInterval(Double(data.end - data.start) / 1000) : Date(milliseconds: data.end)
        block.sourceRaw = data.source
        block.externalID = data.externalID
        block.isEdited = data.isEdited
        block.isDone = data.isDone
        block.createdAt = Date(milliseconds: data.created)
        block.isTimeless = data.isTimeless
        block.note = data.note
        block.goalID = data.goalID
        block.activeSince = data.activeSince.map(Date.init(milliseconds:))
        block.repeatID = data.repeatID
        block.deletedAt = data.isDeleted ? Date(milliseconds: record.updated) : nil
        block.updatedAt = Date(milliseconds: record.updated)
        block.needsSync = false

        let incoming = Dictionary(data.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var known: Set<UUID> = []
        for session in block.sessions {
            guard let new = incoming[session.id] else {
                context.delete(session)
                continue
            }
            known.insert(session.id)
            session.start = Date(milliseconds: new.start)
            session.end = new.end.map(Date.init(milliseconds:))
        }
        block.sessions.removeAll { !known.contains($0.id) }
        for new in data.sessions where !known.contains(new.id) {
            let session = ActualSession(start: Date(milliseconds: new.start), end: new.end.map(Date.init(milliseconds:)))
            session.id = new.id
            context.insert(session)
            session.block = block
        }
        return true
    }

    private func applyRepeat(_ record: SyncRecord) -> Bool {
        guard let id = UUID(uuidString: record.id), let data = record.value(RepeatData.self), let first = Cal.day(data.firstDay) else { return false }
        let old = rule(id: record.id)
        if let old, !shouldTake(record, over: old.updatedAt, isWaiting: old.needsSync) { return false }
        let rule = old ?? RepeatRule(id: id, title: data.title, weekdays: [], startMinutes: 0, lengthMinutes: 0, isTimeless: false, note: "", firstDay: first)
        if old == nil { context.insert(rule) }
        rule.title = data.title
        rule.weekdayBits = data.weekdayBits
        rule.startMinutes = data.startMinutes
        rule.lengthMinutes = data.lengthMinutes
        rule.isTimeless = data.isTimeless
        rule.note = data.note
        rule.firstDay = first
        rule.endDay = data.endDay.flatMap(Cal.day)
        rule.updatedAt = Date(milliseconds: record.updated)
        rule.needsSync = false
        removeLeftovers(of: rule)
        return true
    }

    private func applyGoal(_ record: SyncRecord) -> Bool {
        guard let id = UUID(uuidString: record.id), let data = record.value(GoalData.self), let week = Cal.day(data.week) else { return false }
        let old = goal(id: record.id)
        if let old, !shouldTake(record, over: old.updatedAt, isWaiting: old.needsSync) { return false }
        let goal = old ?? WeekGoal(title: data.title, week: week, count: data.count)
        if old == nil {
            goal.id = id
            context.insert(goal)
        }
        goal.title = data.title
        goal.week = week
        goal.count = data.count
        goal.checked = data.checked
        goal.createdAt = Date(milliseconds: data.created)
        goal.deletedAt = data.isDeleted ? Date(milliseconds: record.updated) : nil
        goal.updatedAt = Date(milliseconds: record.updated)
        goal.needsSync = false
        return true
    }

    private func applyNote(_ record: SyncRecord) -> Bool {
        guard let day = Cal.day(record.id), let data = record.value(NoteData.self) else { return false }
        let old = dayNote(day)
        if let old, !shouldTake(record, over: old.updatedAt, isWaiting: old.needsSync) { return false }
        let note = old ?? DayNote(day: day, text: "")
        if old == nil { context.insert(note) }
        note.text = data.text
        note.updatedAt = Date(milliseconds: record.updated)
        note.needsSync = false
        return true
    }

    private func rule(id text: String) -> RepeatRule? {
        guard let id = UUID(uuidString: text) else { return nil }
        return try? context.fetch(FetchDescriptor<RepeatRule>(predicate: #Predicate { $0.id == id })).first
    }

    private func goal(id text: String) -> WeekGoal? {
        guard let id = UUID(uuidString: text) else { return nil }
        return try? context.fetch(FetchDescriptor<WeekGoal>(predicate: #Predicate { $0.id == id })).first
    }
}

private extension PlanData {
    /// 消した予定は、名前やメモをサーバーに残さない。
    init(_ block: PlanBlock) {
        let isDeleted = block.deletedAt != nil
        self.init(title: isDeleted ? "" : block.title, day: Cal.key(block.day), start: block.start.milliseconds, end: block.end.milliseconds,
                  source: block.sourceRaw, externalID: block.externalID, isEdited: block.isEdited, isDone: block.isDone,
                  created: block.createdAt.milliseconds, isTimeless: block.isTimeless, note: isDeleted ? "" : block.note, goalID: block.goalID,
                  activeSince: block.activeSince?.milliseconds, repeatID: block.repeatID,
                  sessions: isDeleted ? [] : block.sessions.map { .init(id: $0.id, start: $0.start.milliseconds, end: $0.end?.milliseconds) },
                  isDeleted: isDeleted)
    }
}
