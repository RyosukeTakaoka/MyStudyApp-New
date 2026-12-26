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
    @State private var isDenied = false

    /// nil は「読みこまない」
    private var chosen: CalendarPlace? { app.settings.calendarOn ? app.settings.calendarPlace : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 0) {
                row(.plans)
                Palette.line.frame(height: 1)
                row(.review)
                Palette.line.frame(height: 1)
                row(nil)
            }
            .card()
            if let chosen { example(chosen).transition(.opacity) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: chosen)
        .alert("カレンダーを読めませんでした", isPresented: $isDenied) {
            Button("設定をひらく") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("とじる", role: .cancel) {}
        } message: {
            Text("設定アプリの「カレンダー」で、フルアクセスを許可してください。")
        }
    }

    private func row(_ place: CalendarPlace?) -> some View {
        Button { choose(place) } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen == place ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen == place ? Palette.actual : Palette.planDash)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place?.label ?? "読みこまない").font(.body.weight(.semibold))
                    Text(place?.detail ?? "このアプリの予定だけを使います").font(.footnote).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen == place ? .isSelected : [])
        .accessibilityIdentifier("calendarPlace-\(place?.rawValue ?? "off")")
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

    /// えらぶと、どう見えるかの見本
    private func example(_ place: CalendarPlace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(place == .plans ? "「今日」では、こう見えます（見本）" : "「ふりかえり」では、こう見えます（見本）")
                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
            HStack(spacing: 12) {
                if place == .plans {
                    Text("14:40").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                    Capsule().fill(LabelTint.brown.color).frame(width: 4, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("歯医者")
                        Text("45分").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                    Circle().strokeBorder(Palette.planDash, lineWidth: 1.5).frame(width: 26, height: 26)
                } else {
                    Text("14:40〜15:25").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("歯医者")
                        Text("ファミリーカレンダー").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .card()
        }
        .accessibilityElement(children: .combine)
    }
}
