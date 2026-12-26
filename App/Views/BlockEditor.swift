import SwiftUI

enum EditorTarget: Identifiable {
    case new(day: Date)
    /// 時刻のない「やること」から始める
    case newTask(day: Date)
    case existing(PlanBlock)

    var id: String {
        switch self {
        case .new: "new"
        case .newTask: "newTask"
        case .existing(let block): block.id.uuidString
        }
    }
}

/// 予定の追加と編集。時刻はなくてもよい。
struct BlockEditor: View {
    let target: EditorTarget
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var isTimeless: Bool
    @State private var start: Date
    @State private var end: Date
    /// 時刻なしの時の、かかる時間のめやす（分）。0 は決めない。
    @State private var estimate: Int
    @State private var note: String
    @State private var goalID: UUID?
    /// ここでえらび直したラベル。中の nil は「自動」。
    @State private var pickedLabel: String??
    /// くり返す曜日。0 が月曜。空ならくり返さない。
    @State private var weekdays: Set<Int> = []
    @State private var savedWeekdays: Set<Int> = []
    @State private var isAskingSave = false
    @State private var isAskingDelete = false
    @FocusState private var isTitleFocused: Bool

    init(target: EditorTarget) {
        self.target = target
        switch target {
        case .existing(let block):
            _title = State(initialValue: block.title)
            _isTimeless = State(initialValue: block.isTimeless)
            let start = block.isTimeless ? Self.firstStart(on: block.day) : block.start
            _start = State(initialValue: start)
            _end = State(initialValue: start.addingTimeInterval(block.isTimeless && !block.hasLength ? 3600 : block.plannedDuration))
            _estimate = State(initialValue: block.isTimeless ? Fmt.minutes(block.plannedDuration) : 0)
            _note = State(initialValue: block.note)
            _goalID = State(initialValue: block.goalID)
        case .new(let day), .newTask(let day):
            let start = Self.firstStart(on: day)
            _title = State(initialValue: "")
            if case .newTask = target { _isTimeless = State(initialValue: true) } else { _isTimeless = State(initialValue: false) }
            _start = State(initialValue: start)
            _end = State(initialValue: start.addingTimeInterval(3600))
            _estimate = State(initialValue: 0)
            _note = State(initialValue: "")
            _goalID = State(initialValue: nil)
        }
    }

    /// 今日なら次の15分から、ほかの日なら9時から
    private static func firstStart(on day: Date) -> Date {
        let now = AppClock.now
        return Cal.time(Cal.isSameDay(day, now) ? min((Cal.minutes(of: now) / 15 + 1) * 15, 23 * 60 + 30) : 9 * 60, on: day)
    }

    private var block: PlanBlock? {
        if case .existing(let block) = target { block } else { nil }
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("予定の名前", text: $title)
                        .focused($isTitleFocused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("planTitle")
                    labelPicker
                } footer: {
                    if block?.sourceRaw == PlanSource.calendar.rawValue {
                        Text("iPhoneのカレンダーから読みこんだ予定です。ここで変えても、カレンダーの中身は変わりません。")
                    }
                }
                Section {
                    Picker("時刻", selection: $isTimeless) {
                        Text("時刻あり").tag(false)
                        Text("時刻なし").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if isTimeless {
                        DatePicker("日にち", selection: $start, displayedComponents: .date)
                        Picker("かかる時間のめやす", selection: $estimate) {
                            Text("決めない").tag(0)
                            ForEach(estimates, id: \.self) { Text(Fmt.duration(minutes: $0)).tag($0) }
                        }
                    } else {
                        DatePicker("はじまり", selection: $start)
                        DatePicker("おわり", selection: $end, in: start.addingTimeInterval(60)...)
                    }
                } footer: {
                    if isTimeless { Text("「今日」の「やること」に出ます。1日が終わる時刻には入りません。") }
                }
                Section {
                    WeekdayPicker(selection: $weekdays)
                } header: {
                    Text("くり返し")
                } footer: {
                    Text(weekdays.isEmpty ? "曜日を押すと、毎週その曜日にも入ります。" : "\(weekdays.count == 7 ? "毎日" : "毎週 \(WeekdayPicker.names(weekdays)) に")入ります。8週間先まで作っておきます。")
                }
                Section {
                    TextField("メモ（なくてもよい）", text: $note, axis: .vertical).lineLimit(1...5)
                    goalPicker
                }
                if let block {
                    if !block.isActive { SessionSection(block: block) }
                    Section {
                        if block.isPending {
                            Button("次の日にまわす") { app.store.moveToNextDay(block); finish() }
                                .accessibilityIdentifier("moveToNextDay")
                        }
                        if !block.isActive {
                            Button("予定を消す", role: .destructive) {
                                if rule != nil { isAskingDelete = true } else { app.store.delete(block); finish() }
                            }
                            .confirmationDialog("くり返しの予定です", isPresented: $isAskingDelete, titleVisibility: .visible) {
                                Button("この予定だけ消す", role: .destructive) { app.store.delete(block); finish() }
                                Button("これからの予定もぜんぶ消す", role: .destructive) {
                                    if let rule { app.store.endRepeat(rule, from: block.day) }
                                    app.store.delete(block)
                                    finish()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(block == nil ? "予定を追加" : "予定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { needsQuestion ? isAskingSave = true : write(toFuture: weekdays != savedWeekdays) }.disabled(trimmed.isEmpty || (!isTimeless && end <= start))
                }
            }
            .onChange(of: start) { old, new in end = end.addingTimeInterval(new.timeIntervalSince(old)) }
            .onAppear {
                isTitleFocused = block == nil
                savedWeekdays = rule?.weekdays ?? []
                weekdays = savedWeekdays
            }
            .confirmationDialog("くり返しの予定です", isPresented: $isAskingSave, titleVisibility: .visible) {
                Button("この予定だけ変える") { write(toFuture: false) }
                Button("これからの予定もぜんぶ変える") { write(toFuture: true) }
            }
        }
        .presentationDetents([.medium, .large])
        .countsAsOpenSheet()
    }

    // MARK: ラベル

    private var savedChoice: String? {
        app.labels.choice(for: trimmed) ?? block.flatMap { app.labels.choice(for: $0.title) }
    }

    private var labelPicker: some View {
        let choice = pickedLabel ?? savedChoice
        let automatic = app.labels.automatic(for: trimmed)
        let shown = app.labels.all.first { $0.id == choice } ?? automatic
        return Picker(selection: Binding(get: { choice }, set: { pickedLabel = .some($0) })) {
            Text(trimmed.isEmpty ? "自動" : "自動（\(automatic.name)）").tag(String?.none)
            ForEach(app.labels.all) { Text($0.name).tag(Optional($0.id)) }
        } label: {
            HStack(spacing: 8) {
                Circle().fill(shown.tint.color).frame(width: 12, height: 12)
                Text("ラベル")
            }
        }
        .accessibilityIdentifier("labelPicker")
    }

    private var estimates: [Int] {
        let usual = [15, 30, 45, 60, 90, 120, 180]
        return estimate == 0 || usual.contains(estimate) ? usual : (usual + [estimate]).sorted()
    }

    // MARK: くり返し

    /// いまも続いている、くり返しの決まり
    private var rule: RepeatRule? {
        guard let block, let rule = app.store.rule(for: block) else { return nil }
        return rule.endDay.map { $0 > block.day } ?? true ? rule : nil
    }

    /// くり返しの予定の中身を変えた時だけ、どこまで変えるかを聞く。曜日を変えた時は、これからの分ぜんぶの話なので聞かない。
    private var needsQuestion: Bool {
        guard let block, rule != nil, weekdays == savedWeekdays else { return false }
        return trimmed != block.title || times.start != block.start || times.end != block.end || isTimeless != block.isTimeless || memo != block.note
    }

    // MARK: 今週のタスク

    @ViewBuilder
    private var goalPicker: some View {
        let goals = app.store.goals(in: Cal.mondayWeekStart(start))
        if !goals.isEmpty {
            Picker("今週のタスク", selection: Binding(get: { goals.contains { $0.id == goalID } ? goalID : nil }, set: { goalID = $0 })) {
                Text("なし").tag(UUID?.none)
                ForEach(goals) { Text($0.title).tag(Optional($0.id)) }
            }
        }
    }

    // MARK: 保存

    private var memo: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var times: (start: Date, end: Date) {
        guard isTimeless else { return (start, end) }
        let day = Cal.startOfDay(start)
        return (day, day.addingTimeInterval(TimeInterval(estimate) * 60))
    }

    /// `toFuture` は、くり返しのこれからの予定もまとめて変える時。
    private func write(toFuture: Bool) {
        let (from, to) = times
        // 週をまたいで動かしたら、前の週のタスクとは切りはなす
        let goal = app.store.goals(in: Cal.mondayWeekStart(from)).contains { $0.id == goalID } ? goalID : nil
        if let pickedLabel {
            app.labels.choose(pickedLabel, for: trimmed)
        } else if let savedChoice {
            app.labels.choose(savedChoice, for: trimmed)
        }
        if let block, !toFuture {
            app.store.edit(block, title: trimmed, start: from, end: to, isTimeless: isTimeless, note: memo, goalID: goal)
        } else {
            let block = block ?? app.store.add(title: trimmed, start: from, end: to, isTimeless: isTimeless, note: memo, goalID: goal)
            if toFuture {
                app.store.changeRepeat(from: block, title: trimmed, start: from, end: to, isTimeless: isTimeless, note: memo, goalID: goal, weekdays: weekdays)
            }
        }
        finish()
    }

    private func finish() {
        app.refreshLiveActivity()
        dismiss()
    }
}

/// 月〜日の丸いボタン
private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    private static let days = ["月", "火", "水", "木", "金", "土", "日"]

    static func names(_ selection: Set<Int>) -> String { selection.sorted().map { days[$0] }.joined(separator: "・") }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.days.indices, id: \.self) { index in
                let isOn = selection.contains(index)
                Button { if isOn { selection.remove(index) } else { selection.insert(index) } } label: {
                    Text(Self.days[index]).font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOn ? .white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Palette.actual : Palette.fill, in: .circle)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Self.days[index])曜日")
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("weekday-\(index)")
            }
        }
    }
}

/// 実際の記録。時刻のまちがいは、ここで直せる。
private struct SessionSection: View {
    let block: PlanBlock
    @Environment(AppModel.self) private var app

    var body: some View {
        let sessions = block.sessions.sorted { $0.start < $1.start }
        Section {
            ForEach(sessions) { session in
                VStack(spacing: 8) {
                    DatePicker("はじまり", selection: Binding(
                        get: { session.start },
                        set: { app.store.edit(session, start: $0, end: max($0.addingTimeInterval(60), session.end ?? $0)) }
                    ))
                    DatePicker("おわり", selection: Binding(
                        get: { session.end ?? session.start },
                        set: { app.store.edit(session, start: session.start, end: $0) }
                    ), in: session.start...)
                }
                .swipeActions {
                    Button("消す", role: .destructive) { app.store.delete(session) }
                }
            }
            if sessions.isEmpty, !block.isTimeless, block.start <= AppClock.now {
                Button("予定どおりできた") { app.store.recordAsPlanned(block) }
            }
            Button("記録を足す", systemImage: "plus") { addSession(after: sessions.last?.end) }
                .accessibilityIdentifier("addSession")
        } header: {
            Text(sessions.isEmpty ? "実際の記録" : "実際の記録（合計 \(Fmt.duration(block.actualDuration(at: AppClock.now)))）")
        } footer: {
            if !sessions.isEmpty { Text("左にはらうと、記録を消せます。") }
        }
    }

    private func addSession(after last: Date?) {
        let length = block.hasLength ? block.plannedDuration : 30 * 60
        let now = AppClock.now
        // 前の記録のあと → 予定の時刻 → 時刻がなければ、いま終わったところ
        let start = last ?? (block.isTimeless || block.start > now ? now.addingTimeInterval(-length) : block.start)
        app.store.addSession(to: block, start: start, end: start.addingTimeInterval(last == nil ? length : 15 * 60))
    }
}
