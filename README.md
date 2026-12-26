# MyStudyApp（新）

予定と実際の時間をくらべて、計画を立て直すアプリ。iOS 18 以上、iPhone と iPad。

- **今日** … 今日が終わる時刻、集中した時間と目標、予定の一覧、時刻のない「やること」、タイマー。前の日・次の日にも動ける
- **カレンダー** … 日（予定と実際の2列・2本の指で広げる・上下にずらす）と月
- **ふりかえり** … 日（24時間の円・ひとことメモ）、週（棒を押すと中身）、タスク（今週のタスク）、月（いつ終わるか）
- **設定** … はじめの画面は5つだけ。押すと中身がひらく
  - アカウント（ログイン・同期・削除）
  - 予定（目標、カレンダー、色とラベル）
  - AIと通知（AIとつなぐ、通知とロック画面）
  - 画面（明るさ、視差効果を減らす）
  - 困った時は（使い方、見本でためす、プライバシーポリシー）
- **タイマー** … いくつでも同時に動かせる。同時に動かした分は「集中した時間」では1回だけ数える
- **くり返す予定** … 予定の画面で曜日を押すと、毎週その曜日にも入る。8週間先まで作っておき、アプリを開くと先の分を足す
- **10分ずれた時の通知** … 始まる時刻を10分すぎても始めていない時や、一時停止で10分ずれた時に知らせる。
  設定の「AIと通知」で「通知」をオンにすると、スイッチが出る（はじめはオフ）。食事や移動などと、10分以下の予定には出さない
- **色とラベル** … 予定の名前から自動で付く。直すと、同じ名前の予定にも効く。ことばの表は `App/Core/PlanLabel.swift`。
  食事・移動・休み・生活・睡眠は「集中した時間」と「予定の◯%」に数えない
- **見本でためす** … 設定の「困った時は」→「見本でためす」。ログインなしで使え、保存も送信もしない
- **視差効果を減らす** … 設定の「画面」でオンにすると、画面の動きが少なくなる。iPhone の設定でオンの時は、いつも少なくなる

Xcode の中での名前は PlanShift、ホーム画面に出る名前は MyStudyApp（仮）。

## 動かす
1. `PlanShift.xcodeproj` を Xcode で開く
2. 上の真ん中で「iPhone 17 Pro」などを選び、▶ を押す

見本データで動かすとき（開発中の版だけ・App Store版には入らない）:
Xcode の Product > Scheme > Edit Scheme > Run > Arguments に `-demo` を足す。
`-screen 名前` と `-now 14:10`、`-appearance light|dark` で、画面・時刻・明るさも選べる。画面の名前は次のとおり。

- はじめ … `login` `onboarding` `guide`（使い方）
- 今日 … `today` `morning`（朝のまとめ） `timer` `timers`（3つ同時） `wrap`（1日の終わり）
- カレンダー … `day` `short`（短い予定が続く日） `month`
- ふりかえり … `review` `week` `task` `reviewMonth`
- ほか … `settings` `widgets`（ウィジェットの見た目をならべる）

## フォルダ
- `App/Core` … 保存（ScheduleStore）、色とラベル（PlanLabel）、ふりかえりの計算（ReviewMath）、設定・カレンダー・通知（Services）、ログイン（Account・AccountAPI）、同期（SyncEngine・SyncRecords）
- `App/Views` … 画面
- `LiveActivity` … ホーム画面のウィジェット、ロック画面とダイナミックアイランド
- `Shared` … 終わる時刻などの計算（ScheduleEngine）、日付、色、ロゴ、アプリとウィジェットの両方で使う型
- `Tests` / `UITests` … 自動テスト
- `project.yml` … プロジェクトの設計図。ファイルを足したら `xcodegen generate`
- `Tools` … アイコンを描く・テストする・画面を撮るスクリプト
- `docs` … プライバシーポリシー

## 同期のしくみ
ログインすると、iPhone と iPad の予定・くり返し・タイマーの記録・メモ・今週のタスク・ラベル・目標が、自動で同じになる。

アプリ（`App/Core/SyncEngine.swift`） ⇄ サーバーの関数 `sync_exchange` ⇄ 表 `sync_records`

- 変えるとすぐに送り、アプリを開いている間は10秒ごとに受け取る。通信できなかった分は、あとで送り直す
- 同じものを2台で変えた時は、あとから変えた方が残る
- iPhone のカレンダーから読んだだけの予定は送らない（計ったり直したりすると送る）。AIとつなぐURLと、目標のほかの設定は、端末ごと
- 送る中身の形は `App/Core/SyncRecords.swift`、サーバーの表と関数は `supabase/migrations`

使うには、Supabase の管理画面で1回だけ設定する:
Authentication → Sign In / Providers → Apple をオンにして、Client IDs に `com.ryosuketakaoka.MyStudyApp.v2` を入れる。
オフの間も Apple でログインはできるが、その端末の中だけで、同期はしない。

## AIとつなぐしくみ
AI → `supabase/functions/mcp`（専用URLの受付・MCPサーバー） → 表 `connector_batches` → `supabase/functions/connector` → アプリ（`App/Core/Connector.swift`）

- AIは、時刻のある予定のほかに、時刻のない「やること」も送れる
- アプリが受け取って保存すると、サーバーの予定は消える。URLと端末の鍵は、もとに戻せない形でだけサーバーに置く
- AIが予定と実際の記録を読めるのは、設定の「AIが予定と記録を読めるようにする」をオンにした後だけ。
  オンの間は、前の4週間と先の2週間の写し（`App/Core/AISnapshot.swift`）を表 `connector_snapshots` に置く。オフにすると写しを消す
- この2つの関数は、URLと端末の鍵で自分で本人を確かめるので、Supabase の JWT 確認はオフにして置く（`verify_jwt = false`）

## ウィジェット
今日の終わり・いま・今日の予定・タイマー・今週の予定と実際・今週のタスクの6つ。中身は `LiveActivity/Widgets.swift`、見た目は `LiveActivity/WidgetViews.swift`。

**いまの版ではオフにしてある。** App Group を Apple の開発者アカウントに登録していないため。オンにする手順:

1. `project.yml` の「ウィジェットを入れる時は」と書いてある2か所の `#` を外して、`xcodegen generate`
2. Xcode で `PlanShift.xcodeproj` を開き、PlanShift と PlanShiftLive の Signing & Capabilities で赤いエラーが消えるのを待つ（ここで App Group が登録される）

- アプリが予定を App Group `group.com.ryosuketakaoka.MyStudyApp.v2` に書き、ウィジェットがそれを読む（`Shared/WidgetData.swift`）
- App Group は、アプリとウィジェットで同じ名前にする。変える時は、`project.yml` の2か所と `WidgetData.swift` を直して `xcodegen generate`

## テスト
Xcode で Product > Test を押す。画面の操作のテストをえらんで動かすなら `Tools/uitest.sh`、画面の写真をまとめて撮るなら `Tools/shots.sh`（使い方は、それぞれのファイルの上に書いてある）。

本物のサーバーを使うテストは、いつもはとばす。ターミナルの `xcodebuild test` の前に、次を付けた時だけ動く。

- AIの受付 … `TEST_RUNNER_LIVE_CONNECTOR=1`（`ConnectorTests` など）。`Tools/connector-e2e.mjs` でも確かめられる
- 同期 … `TEST_RUNNER_SYNC_TOKEN=テスト用アカウントの鍵（refresh token）`（`SyncAndRepeatTests`）。
  最後にそのアカウントを消すので、自分のアカウントの鍵は使わない。鍵はファイルに書かない

## App Store に出す前に
- プライバシーポリシーを、だれでも見られるURLで公開する。文は `docs/privacy.md` と、アプリの中のページ（`App/Views/PrivacyView.swift`）の2か所にあるので、直す時は両方
- Google のログインは、まだボタンを出していない。Supabase の Redirect URLs に `mystudyapp-v2://login` を登録し、アプリに戻れることを確かめたら、`App/Core/AccountAPI.swift` の `isRedirectReady` を `true` にする（Supabase の Google もオンにする）

## TestFlight に送る

Mac の上だけで動く。`scripts/asc-api-key.env`（App Store Connect の API キー）が必要。GitHub には上げない。

```bash
scripts/release.sh --check   # 準備の確認だけ
scripts/release.sh           # 組み立てて送る
```
