#if DEBUG
import SwiftUI
import WidgetKit

/// 開発中の確認用。ウィジェットの見た目を、本物の大きさでならべる（-demo -screen widgets）。
struct WidgetGallery: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let now = AppClock.now
        let data = WidgetBridge.data(app, now: now)
        ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    box(158, 158) { DayEndView(data: data, now: now, family: .systemSmall) }
                    box(158, 158) { NowView(data: data, now: now, family: .systemSmall) }
                }
                HStack(spacing: 12) {
                    box(158, 158) { TimersView(data: data, now: now, family: .systemSmall) }
                    box(158, 158) { WeekTasksView(data: data, family: .systemSmall) }
                }
                box(338, 158) { TodayBoardView(data: data, now: now, size: .medium) }
                box(338, 158) { TimersView(data: data, now: now, family: .systemMedium) }
                box(338, 158) { WeekBarsView(data: data, now: now) }
                box(338, 158) { DayEndView(data: data, now: now, family: .systemMedium) }
                box(338, 354) { TodayBoardView(data: data, now: now, size: .large) }
                box(715, 330) { TodayBoardView(data: data, now: now, size: .wide) }
                box(330, 715) { TodayBoardView(data: data, now: now, size: .tall) }
            }
            .padding(12)
        }
        .background(Color.gray.opacity(0.4))
    }

    private func box(_ width: CGFloat, _ height: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        content().padding(16).frame(width: width, height: height).background(Palette.card, in: .rect(cornerRadius: 22)).clipped()
    }
}
#endif
