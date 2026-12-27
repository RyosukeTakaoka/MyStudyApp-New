import SwiftUI

// 設定とはじめの設定で使う、小さな画面の絵と、絵からえらぶカード。

/// 上に小さな画面の絵、下に名前と説明。押してえらぶ。
struct PictureCard<Picture: View>: View {
    let title: String
    var detail: String?
    let isChosen: Bool
    let action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                picture.accessibilityHidden(true)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isChosen ? Palette.actual : Palette.planDash).font(.title3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.secondary) }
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
    }
}

/// 絵の下にスイッチが付いたカード。1つずつ別にオン・オフできることが、見て分かるようにする。
struct SwitchCard<Picture: View>: View {
    let title: String
    let detail: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                picture
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(Palette.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Palette.line.frame(height: 1)
                HStack {
                    Text(isOn ? "オン" : "オフ").font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOn ? Palette.actualText : Palette.secondary)
                    Spacer()
                    // 見た目だけ。カードのどこを押しても切りかわる。
                    Toggle("", isOn: .constant(isOn)).labelsHidden().tint(Palette.actual).allowsHitTesting(false)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)、\(detail)")
        .accessibilityValue(isOn ? "オン" : "オフ")
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction(.default, action)
    }
}

/// 押さない絵。下に短い説明だけを出す。
struct PictureNote<Picture: View>: View {
    let title: String
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            picture.accessibilityHidden(true)
            Text(title).font(.footnote).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// 2つの絵を横にならべる。文字を大きくしている人には、縦にならべる。
struct PicturePair<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout { content }.fixedSize(horizontal: false, vertical: true)
    }
}

/// 小さな画面のわく
struct MiniScreen<Content: View>: View {
    var minHeight: CGFloat = 156
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .foregroundStyle(Color.primary)
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .background(Palette.background, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line) }
    }
}

/// 小さな「今日」の画面の絵
struct TodayPicture: View {
    struct Row {
        let time: String
        let title: String
        /// カレンダーから来た予定
        var isCalendar = false
        /// 左に出すラベルの色
        var tint: LabelTint?
    }

    /// nil は、何も入っていない行
    var rows: [Row?] = [Row(time: "13:00", title: "資料づくり"), Row(time: "14:40", title: "買い物"), Row(time: "16:00", title: "英語の勉強")]
    var end = "17:00"
    /// 終わる時刻をオレンジにする
    var isLate = false

    var body: some View {
        MiniScreen {
            Text("今日").font(.system(size: 13, weight: .bold))
            Text("\(Text(end).font(.system(size: 20, weight: .bold))) に終わります").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isLate ? Palette.over : Color.primary)
                .lineLimit(1).minimumScaleFactor(0.7)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    if let row = rows[index] { line(row) } else { Color.clear.frame(height: 26) }
                }
            }
            .background(Palette.card)
            .clipShape(.rect(cornerRadius: 8))
        }
    }

    private func line(_ row: Row) -> some View {
        HStack(spacing: 6) {
            if let tint = row.tint { Capsule().fill(tint.color).frame(width: 3, height: 16) }
            Text(row.time).font(.system(size: 9).monospacedDigit()).opacity(0.7)
            Text(row.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
            if row.isCalendar { Image(systemName: "calendar").font(.system(size: 10, weight: .semibold)) }
        }
        .padding(.horizontal, 6)
        .frame(height: 26)
        .foregroundStyle(row.isCalendar ? Palette.over : Color.primary)
        .background(row.isCalendar ? Palette.over.opacity(0.14) : .clear)
    }
}
