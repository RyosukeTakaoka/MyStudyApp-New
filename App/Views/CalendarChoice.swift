import SwiftUI

/// iPhoneのカレンダーの予定を、どうあつかうかをえらぶ画面。はじめの設定・設定・「今日」から同じものを開く。
struct CalendarChoicePage: View {
    var body: some View {
        PageLayout(title: "カレンダーの予定", text: "iPhoneのカレンダーを読みこめます。カレンダーの中身は書きかえません。あとから設定で変えられます。") { CalendarChoiceList() }
    }
}

struct CalendarChoiceList: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.reducesMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isDenied = false

    /// nil は「読みこまない」
    private var chosen: CalendarPlace? { app.settings.calendarOn ? app.settings.calendarPlace : nil }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        VStack(alignment: .leading, spacing: 12) {
            Text("たとえば、カレンダーに「歯医者」が入っていると…").font(.subheadline.weight(.semibold))
            layout {
                option(.plans)
                option(.review)
            }
            Button { choose(nil) } label: {
                HStack(spacing: 12) {
                    mark(chosen == nil)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("読みこまない").font(.body.weight(.semibold))
                        Text("このアプリの予定だけを使います").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 64)
                .contentShape(.rect)
                .card()
                .overlay { frame(chosen == nil) }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen == nil ? .isSelected : [])
            .accessibilityIdentifier("calendarPlace-off")
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: chosen)
        .alert("カレンダーを読めませんでした", isPresented: $isDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリの「カレンダー」で、フルアクセスを許可してください。")
        }
    }

    /// 上に小さな画面の絵、下に名前と説明
    private func option(_ place: CalendarPlace) -> some View {
        Button { choose(place) } label: {
            VStack(alignment: .leading, spacing: 12) {
                CalendarPicture(place: place)
                HStack(alignment: .top, spacing: 8) {
                    mark(chosen == place)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(place.label).font(.subheadline.weight(.semibold))
                        Text(place.detail).font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    .multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .card()
            .overlay { frame(chosen == place) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen == place ? .isSelected : [])
        .accessibilityIdentifier("calendarPlace-\(place.rawValue)")
    }

    private func mark(_ isOn: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isOn ? Palette.actual : Palette.planDash).font(.title3)
    }

    private func frame(_ isOn: Bool) -> some View {
        RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.actualBright, lineWidth: 2).opacity(isOn ? 1 : 0)
    }

    private func choose(_ place: CalendarPlace?) {
        guard let place else {
            Task { _ = await app.setCalendar(false) }
            return
        }
        app.setCalendarPlace(place)
        // 設定アプリで許可が消されていることもあるので、毎回たしかめる
        Task { isDenied = await !app.setCalendar(true) }
    }
}

/// えらぶとどう見えるかの、小さな画面の絵。カレンダーから来た予定だけに色をつける。
private struct CalendarPicture: View {
    let place: CalendarPlace

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(place == .plans ? "今日" : "ふりかえり").font(.system(size: 13, weight: .bold))
            if place == .plans {
                Text("\(Text("17:00").font(.system(size: 20, weight: .bold))) に終わります").font(.system(size: 10, weight: .semibold))
                list {
                    line("13:00", "資料づくり")
                    dentist
                    line("16:00", "英語の勉強")
                }
            } else {
                Text("\(Text("80%").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.actualText)) できました").font(.system(size: 10, weight: .semibold))
                list { line("13:00", "資料づくり") }
                Text("カレンダーの予定").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.secondary)
                list { dentist }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 164, alignment: .topLeading)
        .background(Palette.background, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line) }
        .accessibilityHidden(true)
    }

    private var dentist: some View {
        HStack(spacing: 4) {
            line("14:40", "歯医者")
            Image(systemName: "calendar").font(.system(size: 10, weight: .semibold)).padding(.trailing, 6)
        }
        .foregroundStyle(Palette.over)
        .background(Palette.over.opacity(0.14))
    }

    private func list(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0, content: content).background(Palette.card).clipShape(.rect(cornerRadius: 8))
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
