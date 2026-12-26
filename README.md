# MyStudyApp（新）

予定と実際の時間をくらべて、計画を立て直すアプリ。iOS 18 以上、iPhone と iPad。

- **今日** … 今日が終わる時刻、集中した時間と目標、予定の一覧、時刻のない「やること」、タイマー
- **カレンダー** … 日（予定と実際の2列・2本の指で広げる・上下にずらす）と月
- **ふりかえり** … 日（24時間の円・ひとことメモ）、週（棒を押すと中身）、箱（今週の目標）、月（いつ終わるか）
- **色とラベル** … 予定の名前から自動で付く。直すと、同じ名前の予定にも効く。ことばの表は `App/Core/PlanLabel.swift`。
  食事・移動・休み・生活・睡眠は「集中した時間」と「予定の◯%」に数えない

Xcode の中での名前は PlanShift、ホーム画面に出る名前は MyStudyApp（仮）。

## 動かす
1. `PlanShift.xcodeproj` を Xcode で開く
2. 上の真ん中で「iPhone 17 Pro」などを選び、▶ を押す

見本データで動かすとき（シミュレータだけ・App Store版には入らない）:
Xcode の Product > Scheme > Edit Scheme > Run > Arguments に `-demo` を足す。
`-screen today|guide|day|month|review|week|box|reviewMonth|morning|timer|wrap|login|onboarding` と `-now 14:10`、`-appearance light|dark` で、画面・時刻・明るさも選べる。

## フォルダ
- `App/Core` … 計算（ScheduleEngine）、保存（ScheduleStore）、色とラベル（PlanLabel）、ふりかえりの計算（ReviewMath）、カレンダー・通知・ログイン（Services）
- `App/Views` … 画面
- `LiveActivity` … ロック画面とダイナミックアイランド
- `Shared` … 色、ロゴ、両方で使う型
- `Tests` / `UITests` … 自動テスト
- `project.yml` … プロジェクトの設計図。ファイルを足したら `xcodegen generate`
- `Tools` … アイコンを描く・テストする・画面を撮るスクリプト

## AIとつなぐしくみ
AI → `supabase/functions/mcp`（専用URLの受付・MCPサーバー） → 表 `connector_batches` → `supabase/functions/connector` → アプリ（`App/Core/Connector.swift`）

- アプリが受け取って保存すると、サーバーの予定は消える。URLと端末の鍵は、もとに戻せない形でだけサーバーに置く
- この2つの関数は、URLと端末の鍵で自分で本人を確かめるので、Supabase の JWT 確認はオフにして置く（`verify_jwt = false`）
- 本物の受付まで通すテスト: `Tools/connector-e2e.mjs` と、`TEST_RUNNER_LIVE_CONNECTOR=1` を付けた `ConnectorTests`

## 次の段階をつなぐ場所
- Supabase のログインとアカウント削除 … `AccountBackend`（いまは `LocalOnlyBackend`）
- 同期 … `PlanBlock` と `ActualSession` は、もう id・updatedAt・deletedAt を持っている
- ホーム画面のウィジェット … `LiveActivity/TimerLiveActivity.swift` の `WidgetBundle`

## TestFlight に送る

Mac の上だけで動く。`scripts/asc-api-key.env`（App Store Connect の API キー）が必要。GitHub には上げない。

```bash
scripts/release.sh --check   # 準備の確認だけ
scripts/release.sh           # 組み立てて送る
```
