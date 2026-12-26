import AppIntents
import Foundation

/// ロック画面・ダイナミックアイランド・ウィジェットのボタンでできること
enum TimerCommand: String, AppEnum {
    case pause, complete, undo, stop, start

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "タイマーの操作"
    static let caseDisplayRepresentations: [TimerCommand: DisplayRepresentation] = [
        .pause: "一時停止・再開", .complete: "完了", .undo: "完了をとりけす", .stop: "記録して終了", .start: "はじめる",
    ]

    /// アプリ本体が、起動した時に中身を入れる。
    @MainActor static var run: ((TimerCommand, UUID) -> Void)?
}

/// ボタンを押すと、アプリの画面を開かずに、アプリの中で動く（`LiveActivityIntent` はいつもアプリ側で実行される）。
struct TimerCommandIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "タイマーを操作する"
    static let isDiscoverable = false

    @Parameter(title: "操作") var command: TimerCommand
    @Parameter(title: "予定") var plan: String

    init() {}
    init(_ command: TimerCommand, _ plan: String) {
        self.command = command
        self.plan = plan
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: plan) { TimerCommand.run?(command, id) }
        return .result()
    }
}
