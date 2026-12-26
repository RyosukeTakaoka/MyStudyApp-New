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
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isDenied = false

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        VStack(alignment: .leading, spacing: 12) {
            layout {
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

    /// 上に「今日」の画面の小さな絵、下に名前と説明
    private func option(_ isOn: Bool, _ title: String, _ detail: String) -> some View {
        let isChosen = app.settings.calendarOn == isOn
        return Button {
            Task { isDenied = await !app.setCalendar(isOn) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                TodayPicture(hasCalendar: isOn)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isChosen ? Palette.actual : Palette.planDash).font(.title3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Text(detail).font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    .multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .card()
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.actualBright, lineWidth: 2).opacity(isChosen ? 1 : 0) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(isOn ? "calendar-on" : "calendar-off")
    }
}

/// えらぶと「今日」がどう見えるかの、小さな画面の絵。カレンダーから来た予定だけに色をつける。
private struct TodayPicture: View {
    let hasCalendar: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("今日").font(.system(size: 13, weight: .bold))
            Text("\(Text("17:00").font(.system(size: 20, weight: .bold))) に終わります").font(.system(size: 10, weight: .semibold))
            VStack(spacing: 0) {
                line("13:00", "資料づくり")
                if hasCalendar {
                    HStack(spacing: 4) {
                        line("14:40", "歯医者")
                        Image(systemName: "calendar").font(.system(size: 10, weight: .semibold)).padding(.trailing, 6)
                    }
                    .foregroundStyle(Palette.over)
                    .background(Palette.over.opacity(0.14))
                } else {
                    // 2つの絵で、ほかの予定を同じ高さにそろえる
                    Color.clear.frame(height: 26)
                }
                line("16:00", "英語の勉強")
            }
            .background(Palette.card)
            .clipShape(.rect(cornerRadius: 8))
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
        .background(Palette.background, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line) }
        .accessibilityHidden(true)
    }

    private func line(_ time: String, _ title: String) -> some View {
        HStack(spacing: 6) {
            Text(time).font(.system(size: 9).monospacedDigit()).opacity(0.7)
            Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 26)
    }
}
