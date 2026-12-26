import SwiftUI

/// 今週のタスク。1回できるたびに、しるしが1つ付く。
struct TaskReview: View {
    @Environment(AppModel.self) private var app
    /// 0 が今週
    @State private var offset = 0
    @State private var editing: GoalTarget?

    private enum GoalTarget: Identifiable {
        case new, existing(WeekGoal)
        var id: String {
            switch self {
            case .new: "new"
            case .existing(let goal): goal.id.uuidString
            }
        }
    }

    var body: some View {
        let week = Cal.adding(days: offset * 7, to: Cal.mondayWeekStart(AppClock.now))
        let goals = app.store.goals(in: week)
        let total = goals.reduce(0) { $0 + $1.count }
        let done = goals.reduce(0) { $0 + app.store.filled($1) }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ReviewHeader(title: "\(Fmt.day(week))〜\(Fmt.day(Cal.adding(days: 6, to: week)))", unit: "週", canGoNext: offset < 1) { offset += $0 }
                if goals.isEmpty {
                    empty(week)
                } else {
                    Text("\(offset == 0 ? "今週" : "この週")のタスクは\n\(Text("\(done)").foregroundStyle(Palette.actualText)) / \(total) 回 できて\(offset < 0 ? "いました" : "います")")
                        .font(.title2.bold().monospacedDigit())
                        .accessibilityIdentifier("taskSentence")
                    VStack(spacing: 0) {
                        ForEach(goals) { goal in
                            GoalRow(goal: goal) { editing = .existing(goal) }
                                .overlay(alignment: .bottom) { if goal.id != goals.last?.id { Palette.line.frame(height: 1) } }
                        }
                    }
                    .card()
                    Button("タスクを足す", systemImage: "plus") { editing = .new }
                        .buttonStyle(PillButtonStyle(isQuiet: true))
                        .accessibilityIdentifier("addWeekTask")
                    Text("数字を押すと、しるしが付いたり消えたりします。予定を開いて「今週のタスク」をえらぶと、その予定が終わった時に自動で付きます。")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .sheet(item: $editing) { target in
            if case .existing(let goal) = target { GoalEditor(goal: goal, week: week) } else { GoalEditor(goal: nil, week: week) }
        }
    }

    @ViewBuilder
    private func empty(_ week: Date) -> some View {
        let last = app.store.goals(in: Cal.adding(days: -7, to: week))
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("この週のタスクはまだありません").font(.headline)
                Text("「英単語を5回」のように決めると、できた回数だけしるしが付きます。").font(.subheadline).foregroundStyle(Palette.secondary)
            }
            Button("タスクを足す", systemImage: "plus") { editing = .new }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("addWeekTask")
            if !last.isEmpty {
                Button("前の週と同じタスクにする") {
                    for goal in last { app.store.addGoal(title: goal.title, week: week, count: goal.count) }
                }
                .buttonStyle(PillButtonStyle(isQuiet: true))
            }
        }
        .padding(16)
        .card(24)
    }
}

private struct GoalRow: View {
    let goal: WeekGoal
    let onEdit: () -> Void
    @Environment(\.reducesMotion) private var reduceMotion
    @Environment(AppModel.self) private var app

    var body: some View {
        let done = app.store.filled(goal)
        // 今日の予定で付くしるしは、青い枠にする
        let waiting = app.store.plans(for: goal).filter { !$0.isDone && Cal.isSameDay($0.day, AppClock.now) }.count
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onEdit) {
                HStack(spacing: 8) {
                    Circle().fill(app.labels.label(for: goal.title).tint.color).frame(width: 10, height: 10)
                    Text(goal.title).font(.headline).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text("\(done) / \(goal.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("タスクを直す")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], alignment: .leading, spacing: 4) {
                ForEach(0..<goal.count, id: \.self) { index in
                    let isDone = index < done
                    Button { withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6)) { app.store.tapBox(index, of: goal) } } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10).fill(isDone ? Palette.actual : Palette.fill)
                            if !isDone, index < done + waiting { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.actualBright, lineWidth: 2) }
                            if isDone {
                                Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.white)
                            } else {
                                Text("\(index + 1)").font(.footnote.monospacedDigit()).foregroundStyle(Palette.secondary)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(goal.title)の\(index + 1)つめ")
                    .accessibilityAddTraits(isDone ? .isSelected : [])
                    .accessibilityIdentifier("task-\(goal.title)-\(index + 1)")
                }
            }
        }
        .padding(16)
        .sensoryFeedback(.success, trigger: done) { old, new in new > old }
    }
}

private struct GoalEditor: View {
    let goal: WeekGoal?
    let week: Date
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var count: Int
    @FocusState private var isFocused: Bool

    init(goal: WeekGoal?, week: Date) {
        self.goal = goal
        self.week = week
        _title = State(initialValue: goal?.title ?? "")
        _count = State(initialValue: goal?.count ?? 5)
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("タスク（例：英単語）", text: $title).focused($isFocused).accessibilityIdentifier("weekTaskTitle")
                    Stepper("今週する回数：\(count)回", value: $count, in: 1...30)
                }
                if let goal {
                    Section { Button("タスクを消す", role: .destructive) { app.store.delete(goal); dismiss() } }
                }
            }
            .navigationTitle(goal == nil ? "タスクを足す" : "今週のタスク")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let goal { app.store.edit(goal, title: trimmed, count: count) } else { app.store.addGoal(title: trimmed, week: week, count: count) }
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
            .onAppear { isFocused = goal == nil }
        }
        .presentationDetents([.medium, .large])
        .countsAsOpenSheet()
    }
}
