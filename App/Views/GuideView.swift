import SwiftUI

/// 使い方。はじめの設定が終わったあとに1回だけ自動で出し、「…」からいつでも見られる。
struct GuideView: View {
    enum Page: Int, CaseIterable { case hold, check, move, connect }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = .hold

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Color.clear.frame(width: 44, height: 44)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(Page.allCases, id: \.self) {
                        Circle().fill($0 == page ? Palette.actual : Palette.line).frame(width: 8, height: 8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Page.allCases.count)つのうち\(page.rawValue + 1)つめ")
                Spacer()
                Button("とじる") { dismiss() }.font(.subheadline).frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 16)
            TabView(selection: $page) {
                guidePage(.hold, "長押しでタイマー", "「今日」の予定を長押しすると、その予定のタイマーがすぐに始まります。") { HoldDemo() }
                guidePage(.check, "終わったら丸をタップ", "右の丸を押すと、予定が終わりになります。タイマーの「完了」でも同じです。") { CheckDemo() }
                guidePage(.move, "おくれたら、ずらす", "「カレンダー」の日の画面で、予定を少し押さえたまま上下に動かします。うしろの予定と、終わる時刻もいっしょに動きます。") { MoveDemo() }
                guidePage(.connect, "予定をつなぐ", "ほかのアプリの予定を、ここに読みこめます。") { ConnectGuide() }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            Button(page == .connect ? "はじめる" : "つぎへ") {
                if let next = Page(rawValue: page.rawValue + 1) { withAnimation { page = next } } else { dismiss() }
            }
            .buttonStyle(PillButtonStyle())
            .padding(.horizontal, 16)
            .accessibilityIdentifier("guideNext")
        }
        .frame(maxWidth: 520)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
        .onAppear { app.settings.didSeeGuide = true }
    }

    private func guidePage(_ page: Page, _ title: String, _ text: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            PageLayout(title: title, text: text, content: content)
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .tag(page)
    }
}

// MARK: - 動く見本

/// 見本の中で画面を押している指
private struct Finger: View {
    let isDown: Bool

    var body: some View {
        Circle()
            .fill(Palette.secondary.opacity(isDown ? 0.45 : 0.2))
            .frame(width: 44, height: 44)
            .scaleEffect(isDown ? 0.85 : 1.15)
    }
}

/// 見本の動きをくり返す。「視差効果を減らす」では、終わりの形だけを見せる。
private struct DemoLoop<Content: View>: View {
    let steps: [Double]
    let label: String
    @ViewBuilder let content: (Int) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    var body: some View {
        content(reduceMotion ? steps.count - 1 : step)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .task {
                guard !reduceMotion else { return }
                while !Task.isCancelled {
                    for index in steps.indices {
                        withAnimation(.easeInOut(duration: 0.3)) { step = index }
                        try? await Task.sleep(for: .seconds(steps[index]))
                    }
                }
            }
    }
}

private struct HoldDemo: View {
    var body: some View {
        DemoLoop(steps: [1, 0.8, 2.6], label: "見本。予定を長押しすると、行が青くなって時間を数えはじめます。") { step in
            VStack(spacing: 0) {
                row("9:00", "企画書", isRunning: step == 2)
                    .overlay { if step < 2 { Finger(isDown: step == 1) } }
                Palette.line.frame(height: 1)
                row("11:00", "定例ミーティング", isRunning: false)
            }
            .card(24)
        }
    }

    private func row(_ time: String, _ title: String, isRunning: Bool) -> some View {
        HStack(spacing: 12) {
            Text(time).font(.subheadline.monospacedDigit())
                .foregroundStyle(isRunning ? Palette.actualText : Palette.secondary)
                .frame(width: 48, alignment: .leading)
            Text(title).font(isRunning ? .headline : .body)
            Spacer(minLength: 0)
            if isRunning {
                Text("計っています").font(.footnote.weight(.semibold)).foregroundStyle(Palette.actualText)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .background(isRunning ? Palette.runningRow : .clear)
    }
}

private struct CheckDemo: View {
    var body: some View {
        DemoLoop(steps: [1, 0.4, 2.4], label: "見本。右の丸を押すと青くなり、題名に線が引かれます。") { step in
            HStack(spacing: 12) {
                Text("9:00").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                    .frame(width: 48, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    StrikeText(text: "企画書", isStruck: step == 2)
                    if step == 2 { Text("予定どおり").font(.footnote).foregroundStyle(Palette.secondary) }
                }
                Spacer(minLength: 0)
                DoneMark(title: "見本", isDone: step == 2) {}
                    .disabled(true)
                    .overlay { if step < 2 { Finger(isDown: step == 1) } }
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .frame(minHeight: 72)
            .card(24)
        }
    }
}

private struct MoveDemo: View {
    var body: some View {
        DemoLoop(steps: [1, 0.6, 2.4], label: "見本。予定を下へ動かすと、うしろの予定も動き、終わる時刻が17:00から17:30に変わります。") { step in
            VStack(alignment: .leading, spacing: 16) {
                Text(step == 2 ? "17:30 に終わります" : "17:00 に終わります")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(step == 2 ? Palette.over : .primary)
                    .contentTransition(.numericText())
                ZStack(alignment: .top) {
                    plan("資料づくり").overlay { Finger(isDown: step > 0) }
                        .offset(y: step == 2 ? 36 : 0)
                        .zIndex(1)
                    plan("ジム").offset(y: step == 2 ? 104 : 68)
                }
                .frame(maxWidth: .infinity, minHeight: 168, alignment: .top)
            }
            .padding(16)
            .card(24)
        }
    }

    private func plan(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Palette.planDash, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
    }
}

// MARK: - 連携のしかた

private struct ConnectGuide: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isDenied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("iPhoneのカレンダー").font(.headline)
                Text("予定を読みこむだけで、カレンダーの中身は書きかえません。").font(.subheadline).foregroundStyle(Palette.secondary)
                if app.settings.calendarOn {
                    Label("つながっています", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.actualText)
                } else {
                    Button("カレンダーとつなぐ") { Task { isDenied = await !app.setCalendar(true) } }
                        .buttonStyle(PillButtonStyle(isQuiet: true))
                        .accessibilityIdentifier("guideCalendar")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            VStack(alignment: .leading, spacing: 12) {
                Text("Googleカレンダーなど").font(.headline)
                Text("先にiPhoneのカレンダーへ入れると、ここにも出ます。").font(.subheadline).foregroundStyle(Palette.secondary)
                step(1, "iPhoneの「設定」をひらく")
                step(2, "「アプリ」→「カレンダー」→「カレンダーアカウント」")
                step(3, "「アカウントを追加」で「Google」をえらんでログイン")
                step(4, "この画面の「カレンダーとつなぐ」を押す")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            VStack(alignment: .leading, spacing: 8) {
                Text("AI（ChatGPT・Claudeなど）").font(.headline)
                ConnectorCard()
            }
        }
        .alert("カレンダーが許可されていません", isPresented: $isDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリで許可すると使えます。")
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.footnote.bold().monospacedDigit())
                .frame(width: 24, height: 24)
                .background(Palette.fill, in: .circle)
            Text(text).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}
