import EventKit
import SwiftUI
import UserNotifications

@main
struct PlanShiftApp: App {
    private let app = AppModel.main

    // 閉じている時に通知が押されても受け取れるように、起動のいちばん初めに決めておく
    init() { UNUserNotificationCenter.current().delegate = NoticeTap.shared }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(Palette.actualText)
                .environment(\.locale, Locale(identifier: "ja_JP"))
        }
    }
}

/// 落ち着いてから外へ伝える変更の、しるし
private struct ChangeMark: Equatable {
    let revision: Int, labels: Int64, goals: Int64, account: String?
}

/// ロゴリビール → ログイン → チュートリアル → 本体、の順番を決める。
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isRevealVisible = true

    /// 見本でためしている間は、見本の方を出す
    private var shown: AppModel { app.sample ?? app }
    private var reduceMotion: Bool { systemReducesMotion || shown.settings.reducesMotion }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            content
                .environment(shown)
                .environment(\.reducesMotion, reduceMotion)
                .id(ObjectIdentifier(shown))
                .opacity(app.isRevealFinished ? 1 : 0)
                .offset(y: app.isRevealFinished ? 0 : 14)
                .accessibilityHidden(!app.isRevealFinished)
            if isRevealVisible, !reduceMotion {
                LogoReveal(
                    onHandoff: { withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.5)) { app.isRevealFinished = true } },
                    onFinish: { isRevealVisible = false }
                )
                .ignoresSafeArea()
                // 消えていく途中でも、下のボタンを押せるようにする
                .allowsHitTesting(false)
            }
        }
        .onAppear { if reduceMotion { app.isRevealFinished = true } }
        .onChange(of: shown.settings.appearance, initial: true) { _, appearance in appearance.apply() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { app.settleInBackground() }
            guard phase == .active else { return }
            // 起動した直後は、ここで初めてウインドウができている
            shown.settings.appearance.apply()
            app.followTheDay()
            app.sample?.followTheDay()
            app.syncCalendar()
            app.refreshLiveActivity()
            if app.reopenForNewDay(reduceMotion: reduceMotion) { isRevealVisible = true }
            app.showWelcomeIfNeeded()
            Task {
                await app.account.checkStillValid()
                await app.settle()
            }
        }
        // 開いている間は、1分ごとにAIからの予定を見に行く
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                await app.receiveFromAI()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        // 開いている間は、10秒ごとにほかの端末の変更を見に行く
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                app.followTheDay()
                await app.syncNow()
            }
        }
        // 続けて直している間は待って、落ち着いてから、知らせ・ウィジェット・ほかの端末・AIに伝える
        .task(id: ChangeMark(revision: app.store.revision, labels: app.labels.updated, goals: app.settings.goalsUpdated, account: app.account.server?.id)) {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            // 途中で次の変更が入っても、送りかけの通信は最後まで続ける
            Task { await app.settle() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in app.syncCalendar() }
        .onChange(of: app.isEditing) { _, isEditing in if !isEditing { app.syncCalendar() } }
        // つなぐのをやめたら、「AIが読めるようにする」もオフにもどす。つなぎ直した時は、もう一度えらんでもらう。
        .onChange(of: app.connector.account == nil, initial: true) { _, isGone in if isGone { app.settings.sharesWithAI = false } }
    }

    @ViewBuilder
    private var content: some View {
        #if DEBUG
        if DemoOptions.current?.screen == "widgets" { WidgetGallery() } else { pages }
        #else
        pages
        #endif
    }

    @ViewBuilder
    private var pages: some View {
        if !shown.settings.didPassLogin {
            WelcomeView()
        } else if !shown.settings.didOnboard {
            OnboardingView()
        } else {
            MainTabs()
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            if app.mode == .sample { SampleBar() }
            tabs(tab: $app.tab)
        }
        .overlay(alignment: .bottom) { ArrivedBanner() }
        .fullScreenCover(item: $app.timerBlock) { TimerScreen(block: $0) }
        .fullScreenCover(isPresented: $app.isShowingWrap) { WrapView() }
        .fullScreenCover(isPresented: $app.isShowingGuide) { GuideView(isFirstTime: !app.settings.didSeeGuide) }
        .sheet(item: $app.summary, onDismiss: { app.tab = .today }) { SummarySheet(target: $0) }
        .task(id: app.isReadyForWelcome) {
            // 前の画面が閉じきってから出す
            guard app.isReadyForWelcome, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            app.showWelcomeIfNeeded()
        }
    }

    private func tabs(tab: Binding<AppTab>) -> some View {
        TabView(selection: tab) {
            Tab("今日", systemImage: "clock", value: AppTab.today) { TodayView() }
            Tab("カレンダー", systemImage: "calendar", value: AppTab.calendar) { CalendarView() }
            Tab("ふりかえり", systemImage: "chart.bar", value: AppTab.review) { ReviewView() }
            Tab("設定", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// 見本でためしている間、いちばん上に出しておく帯
private struct SampleBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack {
            Text("見本をためしています（保存されません）").font(.footnote.weight(.semibold))
            Spacer(minLength: 8)
            Button("おわる") { app.closeSample() }
                .font(.footnote.weight(.bold))
                .frame(minWidth: 44, minHeight: 36)
                .contentShape(.rect)
                .accessibilityIdentifier("closeSample")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .background(Palette.actual)
    }
}
