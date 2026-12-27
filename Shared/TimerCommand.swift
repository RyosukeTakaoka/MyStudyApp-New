import AppIntents
import Foundation

/// ロック画面・ダイナミックアイランド・ウィジェットのボタンでできること
enum TimerCommand: String {
    case pause, complete, undo, stop, start

    /// アプリ本体が、起動した時に中身を入れる。
    @MainActor static var run: ((TimerCommand, UUID) -> Void)?
}

/// ボタンを押すと、アプリの画面を開かずに、アプリの中で動く（`LiveActivityIntent` はいつもアプリ側で実行される）。
struct TimerCommandIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "タイマーを操作する"
    static let isDiscoverable = false

    /// `TimerCommand` の名前。AppEnum のまま渡すと、ウィジェットから届いた時に空になって動かないので、文字で渡す。
    @Parameter(title: "操作") var command: String
    @Parameter(title: "予定") var plan: String

    init() {}
    init(_ command: TimerCommand, _ plan: String) {
        self.command = command.rawValue
        self.plan = plan
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: plan), let command = TimerCommand(rawValue: command) { TimerCommand.run?(command, id) }
        return .result()
    }
}
