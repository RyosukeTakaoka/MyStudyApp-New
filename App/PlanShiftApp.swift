import EventKit
import SwiftUI

@main
struct PlanShiftApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(Palette.actualBright)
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
            if isRevealVisible, !reduceMotion {
                LogoReveal(
                    onHandoff: { withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.5)) { app.isRevealFinished = true } },
                    onFinish: { isRevealVisible = false }
                )
            }
        }
        .onAppear { if reduceMotion { app.isRevealFinished = true } }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            app.syncCalendar()
            app.refreshLiveActivity()
            Task { await app.account.checkStillValid() }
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
            Tab("ふりかえり", systemImage: "chart.bar", value: AppTab.review) { WeekView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .fullScreenCover(item: $app.timerBlock) { TimerScreen(block: $0) }
        .fullScreenCover(isPresented: $app.isShowingWrap) { WrapView() }
    }
}

// MARK: - 0 ロゴリビール（約2.3秒）

struct LogoReveal: View {
    let onHandoff: () -> Void
    let onFinish: () -> Void

    @State private var ringIn = false
    @State private var arc: CGFloat = 0
    @State private var dot: CGFloat = 0
    @State private var ping = false
    @State private var word = false
    @State private var leaves = false

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Palette.actual, lineWidth: 4)
                    .frame(width: 103, height: 103)
                    .scaleEffect(ping ? 1.6 : 1)
                    .opacity(ping ? 0 : (dot > 0 ? 0.5 : 0))
                LogoMark(arc: arc, dot: dot)
                    .frame(width: 140, height: 140)
                    .rotationEffect(.degrees(ringIn ? 0 : -120))
                    .scaleEffect(ringIn ? 1 : 0.8)
                    .opacity(ringIn ? 1 : 0)
            }
            Text("MyStudyApp")
                .font(.largeTitle.bold())
                .opacity(word ? 1 : 0)
                .offset(y: word ? 0 : 14)
        }
        .scaleEffect(leaves ? 0.3 : 1)
        .offset(y: leaves ? -300 : -40)
        .opacity(leaves ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("MyStudyApp")
        .task {
            withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.45)) { ringIn = true }
            withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: 0.6).delay(0.3)) { arc = 1 }
            withAnimation(.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.4).delay(0.85)) { dot = 1 }
            withAnimation(.easeOut(duration: 0.6).delay(0.9)) { ping = true }
            withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.4).delay(1)) { word = true }
            withAnimation(.timingCurve(0.6, 0, 0.3, 1, duration: 0.46).delay(1.84)) { leaves = true }
            try? await Task.sleep(for: .seconds(2.1))
            onHandoff()
            try? await Task.sleep(for: .seconds(0.3))
            onFinish()
        }
    }
}
