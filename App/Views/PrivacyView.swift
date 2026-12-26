import SwiftUI

/// プライバシーポリシー。同じ文を docs/privacy.md にも置いてある（App Store に出す時は、それを公開したURLも要る）。
struct PrivacyView: View {
    private static let sections: [(title: String, text: String)] = [
        ("はじめに", "MyStudyApp は、予定と、実際にかかった時間を記録するアプリです。広告は出しません。だれかに売ったり、ほかのアプリやWebサイトをまたいで追いかけたりすることもありません。"),
        ("この端末の中だけに保存するもの", "ログインもAIとの連携もしない場合、予定・実際の時間・メモ・設定は、この端末の中だけに保存します。"),
        ("ログインした時に、サーバーに保存するもの", "iPhoneとiPadで同じ中身にするために、アカウントの番号、予定、くり返し、実際の時間、メモ、今週のタスク、ラベル、目標を保存します（Googleでログインした時は、名前とメールアドレスも）。消した予定は、名前とメモを消して、日時と番号だけを残します。ほかの利用者は読めません。運営者は、管理のために見られる場合があります。"),
        ("AIとつないだ時に、サーバーに保存するもの", "AIが送った予定は、アプリが受け取るまで置き、受け取ったら消します。1日の終わりの目標と、時刻の地域（タイムゾーン）も保存します。\nこれとは別に、「AIが予定と記録を読めるようにする」をオンにした時だけ、前の4週間と先の2週間の予定・実際の時間・ラベル・メモ・今週のタスク・動いているタイマーの写しを置きます。専用URLを知っている人やAIが読めます。オフにすると、次に通信できた時に消えます。\nAIが読んだ中身のあつかいは、お使いのAI（Claude・ChatGPTなど）の決まりに従います。"),
        ("iPhoneのカレンダー", "許可した時だけ、予定の名前・時刻・カレンダーの名前を読みこみます。カレンダーの中身は書きかえません。読んだだけの予定は同期しませんが、アプリの中で直したり、計ったり、消したりした予定は、ログインしていれば同期します。AIに見せる設定がオンの時は、写しにも入ります。"),
        ("使っているサービス", "データの保存に、Supabase（Supabase, Inc.）のサービスを使っています。通信はすべて暗号化しています。"),
        ("消し方", "ログインした状態で「設定」→「アカウントと同期」→「アカウントとデータを削除」を押すと、この端末と、サーバーの同期データを消せます。ほかの端末に入っているデータとAIの連携は、その端末でも消してください。ログアウトしただけでは、端末とサーバーのデータは残ります。アプリを180日以上開いていないAIの連携は、サーバーから順に消します。"),
        ("変更とお問い合わせ", "中身を変える時は、このページを新しくします。お問い合わせ先は、App Store のこのアプリのページ（サポート）にあります。"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(Self.sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title).font(.headline).accessibilityAddTraits(.isHeader)
                        Text(section.text).font(.body).foregroundStyle(Palette.secondary)
                    }
                }
                Text("2026年12月26日").font(.footnote).foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationTitle("プライバシーポリシー")
        .navigationBarTitleDisplayMode(.inline)
    }
}
