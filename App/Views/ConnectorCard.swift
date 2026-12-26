import SwiftUI
import UniformTypeIdentifiers

/// AIに貼る専用URL。作る・コピーする・作り直す・やめる。
struct ConnectorCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isWorking = false
    @State private var isCopied = false
    @State private var isConfirmingReplace = false
    @State private var isConfirmingStop = false
    @State private var didFail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let account = app.connector.account { ready(account) } else { empty }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .disabled(isWorking)
        .alert("URLを作り直しますか？", isPresented: $isConfirmingReplace) {
            Button("作り直す", role: .destructive) {
                isCopied = false
                run { try await app.connector.replaceURL() }
            }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("いまのURLは使えなくなります。AIには新しいURLを貼り直してください。")
        }
        .alert("つなぐのをやめますか？", isPresented: $isConfirmingStop) {
            Button("つなぐのをやめる", role: .destructive) { run { try await app.connector.disconnect() } }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("URLは使えなくなります。もう届いた予定は、アプリに残ります。")
        }
        .alert("うまくいきませんでした", isPresented: $didFail) {
            Button("とじる", role: .cancel) {}
        } message: {
            Text("通信を確認して、もう一度ためしてください。")
        }
    }

    @ViewBuilder
    private var empty: some View {
        if app.connector.didExpire {
            Text("前のURLは使えなくなりました。新しく作ってください。").font(.subheadline).foregroundStyle(Palette.over)
        }
        Text("URLを作ってAIに貼ると、AIが立てた予定がこのアプリに届きます。つないだ後に許可すれば、実際にかかった時間もAIが読んで、つぎの計画に生かせます。").font(.subheadline)
        Text("予定の名前と時刻は、アプリが受け取るまでサーバーに置かれ、受け取ったら消えます。")
            .font(.footnote).foregroundStyle(Palette.secondary)
        Button(isWorking ? "作っています" : "URLを作る") { run { try await app.connector.create(app.connectorProfile) } }
            .buttonStyle(PillButtonStyle(isQuiet: true))
            .accessibilityIdentifier("createConnector")
    }

    @ViewBuilder
    private func ready(_ account: ConnectorAccount) -> some View {
        HStack {
            Text("あなた専用のURL").font(.footnote).foregroundStyle(Palette.secondary)
            Spacer()
            Menu {
                Button("URLを作り直す", systemImage: "arrow.clockwise") { isConfirmingReplace = true }
                Button("つなぐのをやめる", systemImage: "xmark", role: .destructive) { isConfirmingStop = true }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("URLのメニュー")
            .accessibilityIdentifier("connectorMenu")
        }
        Text(account.url)
            .font(.footnote.monospaced()).lineLimit(1).truncationMode(.middle)
            .accessibilityIdentifier("connectorURL")
        Button(isCopied ? "コピーしました" : "URLをコピー", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
            // ほかのアプリに残り続けないように、1時間で消える形でコピーする
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: account.url]],
                                          options: [.expirationDate: Date.now.addingTimeInterval(3600)])
            isCopied = true
        }
        .buttonStyle(PillButtonStyle(isQuiet: true))
        .accessibilityIdentifier("copyConnector")
        Text("このURLを知っている人は、あなたの予定に書きこめます\(app.settings.sharesWithAI ? "し、読むこともできます" : "")。人に見せないでください。")
            .font(.footnote).foregroundStyle(Palette.over)
        Palette.line.frame(height: 1)
        Toggle(isOn: Binding(get: { app.settings.sharesWithAI }, set: { on in
            app.settings.sharesWithAI = on
            Task { await app.shareWithAI() }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("AIが予定と記録を読めるようにする").font(.body)
                Text("実際にかかった時間を見て、つぎの計画を直してもらえます。前の4週間と先の2週間の予定・実際の時間・ラベル・メモ・今週のタスク・動いているタイマーの写しを、サーバーに置きます。このURLを知っているAIや人だけが読めます。オフにすると、写しは消えます。")
                    .font(.footnote).foregroundStyle(Palette.secondary)
            }
        }
        .tint(Palette.actual)
        .accessibilityIdentifier("shareWithAI")
        Palette.line.frame(height: 1)
        steps
    }

    @ViewBuilder
    private var steps: some View {
        switch app.settings.aiChoice {
        case .chatgpt:
            NumberedStep(1, "ChatGPTをブラウザでひらき、設定でカスタムのコネクタ（MCP）を追加する")
            NumberedStep(2, "コピーしたURLを貼る。認証は「なし」をえらぶ")
            Text("ChatGPTは、契約プランによって追加できなかったり、予定を入れられなかったりします。")
                .font(.footnote).foregroundStyle(Palette.secondary)
        case .other:
            NumberedStep(1, "お使いのAIで、コネクタ（MCPサーバー）を追加する")
            NumberedStep(2, "コピーしたURLを貼る。認証は「なし」をえらぶ")
        default:
            NumberedStep(1, "ブラウザで claude.ai のコネクタの画面をひらく")
            NumberedStep(2, "「追加」→「カスタムコネクタを追加」で、コピーしたURLを貼る")
            NumberedStep(3, "サインインの方法を聞かれたら「サインインなし」をえらぶ")
            Button("コネクタの画面をひらく", systemImage: "arrow.up.right") {
                openURL(URL(string: "https://claude.ai/customize/connectors")!)
            }
            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            do { try await work() } catch { didFail = true }
            isWorking = false
        }
    }
}

/// 番号つきの手順の1行
struct NumberedStep: View {
    let number: Int
    let text: String

    init(_ number: Int, _ text: String) {
        self.number = number
        self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.footnote.bold().monospacedDigit())
                .frame(width: 24, height: 24)
                .background(Palette.fill, in: .circle)
            Text(text).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

/// AIから予定が届いた時に、タブの上に少しだけ出る知らせ
struct ArrivedBanner: View {
    @Environment(\.reducesMotion) private var reduceMotion
    @Environment(AppModel.self) private var app

    var body: some View {
        if let count = app.arrivedPlans, app.isRevealFinished {
            Label("AIから予定が\(count)件届きました", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(.regularMaterial, in: .capsule)
                .overlay { Capsule().strokeBorder(Palette.line) }
                .padding(.bottom, 72)
                .onTapGesture { app.arrivedPlans = nil }
                .transition(.opacity)
                .accessibilityIdentifier("arrivedBanner")
                .task(id: count) {
                    AccessibilityNotification.Announcement("AIから予定が\(count)件届きました").post()
                    guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                    withAnimation(reduceMotion ? nil : .default) { app.arrivedPlans = nil }
                }
        }
    }
}
