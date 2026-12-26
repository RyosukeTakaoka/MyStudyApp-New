import SwiftUI

/// 「勉強」「移動」などの小さい札
struct LabelTag: View {
    let label: PlanLabel

    var body: some View {
        Text(label.name)
            .font(.caption.weight(.medium))
            .foregroundStyle(label.tint.color)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(label.tint.color.opacity(0.13), in: .capsule)
            .fixedSize()
    }
}

/// ラベルごとの、実際に使った時間。上に1本の帯、下に内わけ。
struct LabelTotals: View {
    let blocks: [PlanBlock]
    let now: Date
    /// false から true になると、帯が左からのびる
    var isShown = true
    @Environment(AppModel.self) private var app

    private struct Row: Identifiable {
        let label: PlanLabel
        let time: TimeInterval
        var id: String { label.id }
    }

    var body: some View {
        let rows = Dictionary(grouping: blocks) { app.labels.label(for: $0) }
            .map { Row(label: $0.key, time: $0.value.reduce(0) { $0 + $1.actualDuration(at: now) }) }
            .filter { $0.time >= 60 }
            .sorted { ($0.label.isLife ? 1 : 0, -$0.time, $0.id) < ($1.label.isLife ? 1 : 0, -$1.time, $1.id) }
        let total = rows.reduce(0) { $0 + $1.time }
        if total > 0 {
            VStack(alignment: .leading, spacing: 12) {
                GeometryReader { geo in
                    let width = geo.size.width - CGFloat(rows.count - 1) * 2
                    HStack(spacing: 2) {
                        ForEach(rows) { $0.label.tint.color.frame(width: max(2, width * $0.time / total)) }
                    }
                }
                .frame(height: 12)
                .clipShape(.rect(cornerRadius: 6))
                .scaleEffect(x: isShown ? 1 : 0, anchor: .leading)
                .animation(.timingCurve(0.34, 1.3, 0.64, 1, duration: 0.7).delay(1), value: isShown)
                .accessibilityHidden(true)
                ForEach(rows) { row in
                    HStack(spacing: 8) {
                        Circle().fill(row.label.tint.color).frame(width: 10, height: 10)
                        Text(row.label.name).font(.subheadline.weight(.semibold))
                        if row.label.isLife {
                            Text("集中時間に入れない").font(.caption).foregroundStyle(Palette.secondary)
                        }
                        Spacer(minLength: 0)
                        Text(Fmt.duration(row.time)).font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(16)
            .card()
        }
    }
}

// MARK: - 設定

struct LabelListView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: PlanLabel?

    var body: some View {
        List {
            Section {
                PageLayout(title: "色とラベル", text: "予定の名前から、自動で付きます。") { LabelPicture() }
                    // 行の丸い角で、絵の角が欠けないようにする
                    .padding(.bottom, 24)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(app.labels.custom) { label in
                    Button { editing = label } label: {
                        HStack {
                            row(label)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions { Button("消す", role: .destructive) { app.labels.remove(label) } }
                }
                Button("ラベルを作る", systemImage: "plus") {
                    editing = PlanLabel(id: UUID().uuidString, name: "", tint: .pink)
                }
                .accessibilityIdentifier("newLabel")
            } header: {
                Text("自分で作ったラベル")
            } footer: {
                Text("予定の名前に、決めた言葉が入っていたら自動で付きます。たとえば「民法」や「数学」だけ、色を分けられます。")
            }
            Section {
                ForEach(LabelWords.builtIn) { row($0) }
            } header: {
                Text("はじめからあるラベル")
            } footer: {
                Text("1つの予定だけ直したい時は、その予定を開いて「ラベル」をえらびます。同じ名前の予定は、次からも同じラベルになります。")
            }
        }
        .navigationTitle("色とラベル")
        .navigationBarTitleDisplayMode(.inline)
        // 大きい題が画面の中にあるので、上のバーでは見せない
        .toolbar { ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) } }
        .sheet(item: $editing) { LabelEditor(label: $0) }
    }

    private func row(_ label: PlanLabel) -> some View {
        HStack(spacing: 12) {
            Circle().fill(label.tint.color).frame(width: 14, height: 14)
            Text(label.name)
            Spacer(minLength: 0)
            if label.isLife { Text("集中時間に入れない").font(.footnote).foregroundStyle(Palette.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LabelEditor: View {
    @State var label: PlanLabel
    @State private var words = ""
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var name: String { label.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("ラベルの名前（例：民法）", text: $label.name).accessibilityIdentifier("labelName") }
                Section("色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 8) {
                        ForEach(LabelTint.allCases) { tint in
                            Button { label.tint = tint } label: {
                                Circle().fill(tint.color).frame(width: 32, height: 32)
                                    .overlay { if label.tint == tint { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(Palette.card) } }
                                    .frame(width: 44, height: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tint.name)
                            .accessibilityAddTraits(label.tint == tint ? .isSelected : [])
                        }
                    }
                }
                Section {
                    TextField("例：債権、物権", text: $words)
                } header: {
                    Text("ほかの言葉")
                } footer: {
                    Text("ラベルの名前のほかにも、見つけたい言葉があれば「、」で区切って書きます。")
                }
                Section { Toggle("集中した時間に入れる", isOn: Binding(get: { !label.isLife }, set: { label.isLife = !$0 })).tint(Palette.actual) }
            }
            .navigationTitle("ラベル")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).disabled(name.isEmpty) }
            }
            .onAppear { words = label.words.joined(separator: "、") }
        }
        .presentationDetents([.medium, .large])
        .countsAsOpenSheet()
    }

    private func save() {
        label.name = name
        label.words = words.components(separatedBy: CharacterSet(charactersIn: "、,，\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        app.labels.put(label)
        dismiss()
    }
}

// MARK: - 目標

/// 終えたい時刻と、1日に集中したい時間
struct GoalFields: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var settings = app.settings
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                heading("1日を終えたい時刻")
                GoalPicker(minutes: $settings.goalMinutes).accessibilityIdentifier("goalWheel")
                GoalPictures(minutes: settings.goalMinutes)
            }
            VStack(alignment: .leading, spacing: 12) {
                heading("1日に集中したい時間")
                layout {
                    wheel("平日", $settings.weekdayFocusMinutes).accessibilityIdentifier("focusWeekday")
                    wheel("土日", $settings.weekendFocusMinutes).accessibilityIdentifier("focusWeekend")
                }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
    }

    /// 30分ずつ回してえらぶ
    private func wheel(_ title: String, _ minutes: Binding<Int>) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.top, 12)
                .accessibilityHidden(true)
            Picker(title, selection: minutes) {
                ForEach(Array(stride(from: 30, through: 16 * 60, by: 30)), id: \.self) {
                    Text(Fmt.duration(minutes: $0)).font(.body.monospacedDigit()).tag($0)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(height: 132)
            .clipped()
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

struct GoalSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    GoalFields()
                    Text("「集中した時間」には、食事・移動・休み・生活・睡眠は入りません。").font(.footnote).foregroundStyle(Palette.secondary)
                }
                .padding(16)
            }
            .background(Palette.background)
            .navigationTitle("目標")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("とじる") { dismiss() } } }
        }
        .presentationDetents([.large])
        .countsAsOpenSheet()
    }
}
