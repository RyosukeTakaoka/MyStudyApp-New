import ActivityKit
import Foundation

/// ロック画面とダイナミックアイランドに渡す内容。アプリ本体と表示側の両方で使う。
struct TimerActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        /// 進み具合の左端と右端。右端は「予定の長さを使いきる時刻」。
        var startsAt: Date
        var endsAt: Date
        /// 一時停止中だけ入る。残り秒数（のびている時はマイナス）。
        var pausedRemaining: TimeInterval?
        var nextTitle: String?
        var nextStartsAt: Date?
        var isFinished = false
        /// 長さを決めていない「やること」。終わりの時刻と進み具合を出さない。
        var isOpenEnded: Bool?
    }
}
