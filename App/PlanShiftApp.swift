import EventKit
import SwiftUI

@main
struct PlanShiftApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(Palette.actualText)
                .environment(\.locale, Locale(identifier: "ja_JP"))
        }
    }
}

/// ロゴリビール → ログイン → チュートリアル → 本体、の順番を決める。
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isRevealVisible = true

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            content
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
        .onChange(of: app.settings.appearance, initial: true) { _, appearance in appearance.apply() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // 起動した直後は、ここで初めてウインドウができている
            app.settings.appearance.apply()
            app.syncCalendar()
            app.refreshLiveActivity()
            app.showWelcomeIfNeeded()
            app.refreshReminders()
            Task { await app.account.checkStillValid() }
        }
        // 開いている間は、1分ごとにAIからの予定を見に行く
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                await app.receiveFromAI()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        // 続けて直している間は待って、落ち着いてから知らせを入れ直す
        .task(id: app.store.revision) {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            app.refreshReminders()
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in app.syncCalendar() }
    }

    @ViewBuilder
    private var content: some View {
        if !app.settings.didPassLogin {
            LoginView()
        } else if !app.settings.didOnboard {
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
        TabView(selection: $app.tab) {
            Tab("今日", systemImage: "clock", value: AppTab.today) { TodayView() }
            Tab("カレンダー", systemImage: "calendar", value: AppTab.calendar) { CalendarView() }
            Tab("ふりかえり", systemImage: "chart.bar", value: AppTab.review) { ReviewView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .overlay(alignment: .bottom) { ArrivedBanner() }
        .fullScreenCover(item: $app.timerBlock) { TimerScreen(block: $0) }
        .fullScreenCover(isPresented: $app.isShowingWrap) { WrapView() }
        .fullScreenCover(isPresented: $app.isShowingGuide) { GuideView() }
        .sheet(item: $app.summary, onDismiss: { app.tab = .today }) { SummarySheet(target: $0) }
        .task(id: app.isReadyForWelcome) {
            // 前の画面が閉じきってから出す
            guard app.isReadyForWelcome, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            app.showWelcomeIfNeeded()
        }
    }
}
