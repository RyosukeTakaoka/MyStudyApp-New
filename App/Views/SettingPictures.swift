import SwiftUI

// 目標・通知・AIの設定で使う絵。

/// 終えたい時刻に間に合う日と、おくれそうな日の「今日」。えらんだ時刻に合わせて変わる。
struct GoalPictures: View {
    let minutes: Int

    var body: some View {
        PicturePair {
            PictureNote(title: "間に合う時") { today(late: 0) }
            PictureNote(title: "おそくなりそうな時") { today(late: 60) }
        }
    }

    /// 2つの絵のちがいは、まん中の予定がのびて、うしろがおくれることだけ
    private func today(late: Int) -> some View {
        TodayPicture(rows: [.init(time: clock(minutes - 270), title: "資料づくり"),
                            .init(time: clock(minutes - 180), title: "買い物"),
                            .init(time: clock(minutes - 90 + late), title: "英語の勉強")],
                     end: clock(minutes - 30 + late), isLate: late > 0)
    }

    private func clock(_ minutes: Int) -> String {
        let minutes = (minutes + 24 * 60) % (24 * 60)
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }
}

/// ロック画面に、お知らせが届いたところ
struct NoticePicture: View {
    var body: some View {
        MiniScreen {
            LockClock().padding(.top, 14)
            HStack(spacing: 6) {
                Image(systemName: "bell.fill").font(.system(size: 9)).foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Palette.actual, in: .rect(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text("資料づくり").font(.system(size: 10, weight: .semibold))
                    Text("予定の時間です").font(.system(size: 9)).foregroundStyle(Palette.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(Palette.card, in: .rect(cornerRadius: 8))
        }
    }
}

/// ロック画面とダイナミックアイランドに、タイマーが出ているところ
struct LockTimerPicture: View {
    var body: some View {
        MiniScreen {
            HStack {
                Image(systemName: "timer").font(.system(size: 8, weight: .semibold))
                Spacer(minLength: 0)
                Text("24:10").font(.system(size: 8, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .frame(width: 84, height: 16)
            .background(.black, in: .capsule)
            .frame(maxWidth: .infinity)
            LockClock()
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("資料づくり").font(.system(size: 10, weight: .semibold))
                    Spacer(minLength: 0)
                    Text("24:10").font(.system(size: 14, weight: .bold).monospacedDigit())
                }
                .lineLimit(1)
                Capsule().fill(Palette.fill).frame(height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(Palette.actual).scaleEffect(x: 0.6, anchor: .leading) }
                    .clipShape(.capsule)
            }
            .padding(8)
            .background(Palette.card, in: .rect(cornerRadius: 8))
        }
    }
}

private struct LockClock: View {
    var body: some View {
        Text("9:41").font(.system(size: 28, weight: .bold)).frame(maxWidth: .infinity)
    }
}

/// AIにたのむと、「今日」に予定が届く
struct AIPictures: View {
    var body: some View {
        PicturePair {
            PictureNote(title: "AIにたのむ") {
                MiniScreen {
                    Text("AI").font(.system(size: 13, weight: .bold))
                    bubble("今日の予定を立てて", isMine: true)
                    bubble("3つ立てて、アプリに入れました", isMine: false)
                }
            }
            PictureNote(title: "ここに届く") { TodayPicture() }
        }
    }

    private func bubble(_ text: String, isMine: Bool) -> some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(isMine ? .white : .primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isMine ? Palette.actual : Palette.fill, in: .rect(cornerRadius: 10))
            .padding(isMine ? .leading : .trailing, 10)
            .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
    }
}

/// 予定の名前から、色が付いたところ。自分で作ったラベルも、すぐに絵に出る。
struct LabelPicture: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TodayPicture(rows: [("12:00", "昼ごはん"), ("13:00", "英語の勉強"), ("16:00", "ジム")].map {
            .init(time: $0.0, title: $0.1, tint: app.labels.label(for: $0.1).tint)
        })
        .accessibilityHidden(true)
    }
}
