import SwiftUI

/// タイマーのボタン。「今日」とタイマーの画面で同じものを使う。押したらすぐ効き、確かめの画面は出さない。
struct TimerActionButtons: View {
    @Environment(AppModel.self) private var app
    var onFinish: () -> Void = {}

    var body: some View {
        VStack(spacing: 12) {
            Button(app.isPaused ? "再開" : "一時停止", systemImage: app.isPaused ? "play.fill" : "pause.fill") { app.togglePause() }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("pauseTimer")
            HStack(spacing: 12) {
                Button("完了", systemImage: "checkmark") { finish(marksDone: true) }
                    .accessibilityIdentifier("finishTimer")
                Button("記録して終了", systemImage: "stop.fill") { finish(marksDone: false) }
                    .accessibilityIdentifier("stopTimer")
            }
            .buttonStyle(PillButtonStyle(isQuiet: true))
        }
    }

    private func finish(marksDone: Bool) {
        app.finishTimer(marksDone: marksDone)
        onFinish()
    }
}
