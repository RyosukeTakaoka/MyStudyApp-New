import SwiftUI

/// iPhoneのカレンダーの予定を、このアプリに入れるかどうかの画面。はじめの設定・設定・「今日」から同じものを開く。
struct CalendarChoicePage: View {
    var body: some View {
        PageLayout(title: "カレンダーの予定", text: "iPhoneのカレンダーの予定を、このアプリにも入れますか？") { CalendarChoiceList() }
    }
}

struct CalendarChoiceList: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var isDenied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PicturePair {
                option(true, "入れる", "カレンダーの「歯医者」も並びます")
                option(false, "入れない", "このアプリの予定だけが並びます")
            }
            Text("カレンダーの中身は変わりません。終日の予定は入りません。")
                .font(.footnote).foregroundStyle(Palette.secondary)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: app.settings.calendarOn)
        .alert("カレンダーを読めませんでした", isPresented: $isDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリの「カレンダー」で、フルアクセスを許可してください。")
        }
    }

    /// 2つの絵のちがいは、カレンダーから来た「歯医者」があるかどうかだけ
    private func option(_ isOn: Bool, _ title: String, _ detail: String) -> some View {
        PictureCard(title: title, detail: detail, isChosen: app.settings.calendarOn == isOn) {
            Task { isDenied = await !app.setCalendar(isOn) }
        } picture: {
            TodayPicture(rows: [.init(time: "13:00", title: "資料づくり"),
                                isOn ? .init(time: "14:40", title: "歯医者", isCalendar: true) : nil,
                                .init(time: "16:00", title: "英語の勉強")])
        }
        .accessibilityIdentifier(isOn ? "calendar-on" : "calendar-off")
    }
}
