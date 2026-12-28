import XCTest

/// いちばん大事な道を、シミュレータで本当に指を動かして確かめる。
@MainActor
final class MainFlowUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        // 前のテストが横向きで終わっていても、縦向きから始める
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ screen: String, now: String = "11:40") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-screen", screen, "-now", now]
        app.launch()
        return app
    }

    /// iPadのタブは、iPhoneとは部品の種類がちがう
    private func openTab(_ name: String, _ app: XCUIApplication) {
        let tab = app.tabBars.buttons[name].firstMatch
        if tab.waitForExistence(timeout: 3) { tab.tap() } else { app.descendants(matching: .any)[name].firstMatch.tap() }
    }

    /// 設定の行を、見える所まで動かしてから押す
    private func openRow(_ id: String, _ app: XCUIApplication) {
        let row = app.buttons[id]
        XCTAssertTrue(row.waitForExistence(timeout: 10), id)
        for _ in 0..<8 where !row.isHittable || row.frame.maxY > app.frame.height - 110 { app.swipeUp() }
        row.tap()
        sleep(1)
    }

    private func goBack(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 押せない所も押してみるため、場所で押す
    private func press(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        usleep(300_000)
    }

    func testDraggingAPlanMovesTheEndOfTheDay() {
        let app = launch("day", now: "12:30")
        let plan = app.descendants(matching: .any)["plan-資料づくり"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        sleep(4)
        let from = plan.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // 1時間 = 120pt なので、60pt 下げると30分うしろ
        from.press(forDuration: 0.5, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 60)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let end = app.descendants(matching: .any)["shiftedEnd"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 3))
        XCTAssertEqual(end.label, "22:35")
        sleep(1)
        snapshot("shifted")

        app.buttons["もどす"].tap()
        app.buttons["今日"].firstMatch.tap()
        let today = app.descendants(matching: .any)["endTime"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertEqual(today.label, "22:05")
    }

    /// iPadの横向きでも、予定を押さえて動かせる
    func testDraggingAPlanOnALandscapeIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launch("day", now: "12:30")
        let plan = app.descendants(matching: .any)["plan-資料づくり"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        sleep(4)
        snapshot("padDrag0")
        let from = plan.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.5, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 60)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        snapshot("padDrag1")
        XCTAssertTrue(app.descendants(matching: .any)["shiftedEnd"].firstMatch.waitForExistence(timeout: 3))
    }

    func testTimerStartsAndFinishes() {
        let app = launch("timer", now: "13:30")
        let start = app.buttons["startTimer"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        sleep(3)
        start.tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 5))
        sleep(3)
        // さわると、自分では閉じなくなる
        app.staticTexts["elapsed"].tap()
        sleep(3)
        XCTAssertTrue(app.staticTexts["elapsed"].label.hasPrefix("0:"))
        print("一時停止ボタンの数: \(app.buttons.matching(identifier: "pauseTimer").count)")
        app.buttons.matching(identifier: "pauseTimer").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(app.buttons["再開"].firstMatch.waitForExistence(timeout: 3))
        snapshot("timer")
        app.buttons.matching(identifier: "finishTimer").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        let mark = app.buttons["done-資料づくり"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        XCTAssertTrue(mark.isSelected)
    }

    /// 予定を長押しすると、そのままタイマーが動きだす
    func testHoldingAPlanStartsItsTimer() {
        let app = launch("today", now: "13:30")
        let row = app.descendants(matching: .any)["row-資料づくり"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        sleep(4)
        if !row.isHittable { app.swipeUp(); sleep(1) }
        row.press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 5))
        snapshot("held")
        // さわらなければ、自分で閉じて「今日」にもどる
        XCTAssertTrue(app.staticTexts["elapsed"].waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["pauseTimer"].waitForExistence(timeout: 3))
    }

    /// 使い方は、見本にさわると本当に動く
    func testGuideCanBeTriedOnEveryPage() {
        let app = launch("guide")
        XCTAssertTrue(app.staticTexts["長押しでタイマー"].waitForExistence(timeout: 12))
        sleep(2)
        // ためし終わるまで「つぎへ」は押せない。長押し → 記録して終了 → 長押し → 完了 → 2つ同時、の順。
        let next = app.buttons["guideNext"]
        let row = app.descendants(matching: .any)["guidePlan-0"].firstMatch
        let elapsed = app.staticTexts["guideElapsed-0"]
        XCTAssertFalse(next.isEnabled)
        snapshot("guide1")
        row.press(forDuration: 0.8)
        XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
        let first = elapsed.label
        sleep(3)
        XCTAssertNotEqual(elapsed.label, first)
        XCTAssertFalse(app.buttons["guideFinish"].isEnabled)
        snapshot("guide1run")
        app.buttons["guideStop"].tap()
        XCTAssertTrue(elapsed.waitForNonExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("を記録"))
        sleep(1)
        snapshot("guide1stop")
        row.press(forDuration: 0.8)
        XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
        XCTAssertNotEqual(elapsed.label, "0:00")
        app.buttons["guideFinish"].tap()
        XCTAssertTrue(elapsed.waitForNonExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("で完了"))
        XCTAssertFalse(next.isEnabled)
        app.descendants(matching: .any)["guidePlan-1"].firstMatch.press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["guideElapsed-1"].waitForExistence(timeout: 3))
        XCTAssertFalse(next.isEnabled)
        app.descendants(matching: .any)["guidePlan-2"].firstMatch.press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["guideElapsed-2"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["guideElapsed-1"].exists)
        XCTAssertTrue(next.isEnabled)
        sleep(1)
        snapshot("guide1done")

        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.staticTexts["終わったら丸をタップ"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(next.isEnabled)
        app.buttons["done-見本"].tap()
        sleep(1)
        XCTAssertTrue(app.buttons["done-見本"].isSelected)
        snapshot("guide2")

        // 時刻なしのやることを足して、終わりにする
        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.staticTexts["予定とやることを足す"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(next.isEnabled)
        app.buttons["guideAdd"].tap()
        let save = app.buttons["guideSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertFalse(save.isEnabled)
        snapshot("guideAdd1")
        app.buttons["時刻なし"].firstMatch.tap()
        sleep(1)
        save.tap()
        let errand = app.buttons["done-見本の買い物"]
        XCTAssertTrue(errand.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertFalse(next.isEnabled)
        errand.tap()
        sleep(1)
        XCTAssertTrue(errand.isSelected)
        XCTAssertTrue(next.isEnabled)
        snapshot("guideAdd2")

        // 今週のタスクは、数字を押しても、予定を終わりにしても、しるしが付く
        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.staticTexts["週に何回かは、タスクに"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("guideWeek1")
        // 押せるのは、その時に押してほしいものだけ
        for id in ["done-見本の英単語", "guideBox-4", "guideBox-1"] { press(app.buttons[id]) }
        XCTAssertEqual(app.staticTexts["guideWeekCount"].label, "2 / 5")
        press(app.buttons["guideBox-3"])
        XCTAssertEqual(app.staticTexts["guideWeekCount"].label, "3 / 5")
        for id in ["guideBox-4", "guideBox-5", "guideBox-3"] { press(app.buttons[id]) }
        XCTAssertEqual(app.staticTexts["guideWeekCount"].label, "3 / 5")
        XCTAssertFalse(next.isEnabled)
        sleep(1)
        snapshot("guideWeek1b")
        press(app.buttons["done-見本の英単語"])
        sleep(1)
        XCTAssertEqual(app.staticTexts["guideWeekCount"].label, "4 / 5")
        XCTAssertTrue(next.isEnabled)
        snapshot("guideWeek2")

        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.staticTexts["おくれたら、ずらす"].waitForExistence(timeout: 5))
        sleep(1)
        let plan = app.descendants(matching: .any)["guideMove"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        plan.press(forDuration: 0.5, thenDragTo: plan.withOffset(CGVector(dx: 0, dy: 45)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertEqual(app.staticTexts["guideEnd"].label, "17:45 に終わります")
        snapshot("guide3")

        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.staticTexts["AIが実績を読んで、つぎに生かす"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("guide4a")
        app.buttons["guideAsk"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["guideResult"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("guide4b")
        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.waitForExistence(timeout: 5))
        // 見本のタイマーは、本物の記録に残らない
        XCTAssertFalse(app.buttons["pauseTimer"].exists)
        app.buttons["メニュー"].tap()
        app.buttons["使い方"].tap()
        // 設定やメニューから開くと、何のアプリかの説明から始まる
        XCTAssertTrue(app.staticTexts["何ができるアプリ？"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("guide0")
        // 説明の3つの場面のあと、6ページをすぎると「予定をつなぐ」
        for _ in 0..<9 { app.buttons["guideNext"].tap(); usleep(700_000) }
        XCTAssertTrue(app.staticTexts["予定をつなぐ"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("guide5")
        app.buttons["guideNext"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.waitForExistence(timeout: 5))
    }

    /// 記録して終了は、時間だけ残して、予定は終わりにしない
    func testStoppingKeepsThePlanOpen() {
        let app = launch("timer", now: "13:30")
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 10))
        sleep(3)
        app.buttons["startTimer"].tap()
        sleep(3)
        app.staticTexts["elapsed"].tap()
        app.buttons["とじる"].tap()
        sleep(1)
        snapshot("todayRunning")
        app.buttons["pauseTimer"].tap()
        sleep(1)
        snapshot("todayPaused")
        app.buttons["stopTimer"].tap()
        let mark = app.buttons["done-資料づくり"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        XCTAssertFalse(mark.isSelected)
        XCTAssertTrue(app.staticTexts["今の予定"].firstMatch.exists)
        mark.tap()
        sleep(1)
        XCTAssertTrue(mark.isSelected)
        mark.tap()
        sleep(1)
        XCTAssertFalse(mark.isSelected)
    }

    /// 裏に残したまま次の朝に開くと、ロゴの動き → きのうのまとめ → 「今日」の順に出る
    func testOpeningPlaysAgainTheNextMorning() {
        let app = launch("nextday", now: "8:00")
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.waitForExistence(timeout: 12))
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        usleep(400_000)
        snapshot("nextdayLogo")
        XCTAssertTrue(app.staticTexts["きのうのまとめ"].waitForExistence(timeout: 8))
        sleep(3)
        app.buttons["今日をはじめる"].tap()
        sleep(1)
        snapshot("nextdayToday1")
        sleep(3)
        snapshot("nextdayToday2")
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.isHittable)
    }

    func testMorningSummaryOpensAndReturnsToToday() {
        let app = launch("morning", now: "8:00")
        XCTAssertTrue(app.staticTexts["きのうのまとめ"].waitForExistence(timeout: 12))
        snapshot("morningStart")
        sleep(3)
        snapshot("morning")
        app.buttons["今日をはじめる"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertFalse(app.staticTexts["きのうのまとめ"].exists)
        app.buttons["メニュー"].tap()
        app.buttons["1日のまとめ"].tap()
        XCTAssertTrue(app.buttons["とじる"].waitForExistence(timeout: 5))
        app.buttons["とじる"].tap()
    }

    func testDayReviewOpensFromToday() {
        let app = launch("today")
        let link = app.buttons["dayReviewLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        sleep(3)
        for _ in 0..<5 where !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(app.buttons["前の日"].waitForExistence(timeout: 5))
        app.buttons["月"].firstMatch.tap()
        XCTAssertTrue(app.buttons["前の月"].waitForExistence(timeout: 5))
    }

    /// 円をなぞると時刻が動き、「いまに戻す」で戻る
    func testScrubbingTheRingMovesTheTime() {
        let app = launch("review", now: "15:10")
        let ring = app.descendants(matching: .any)["dayRing"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 10))
        sleep(3)
        let time = app.staticTexts["ringTime"]
        for _ in 0..<4 where ring.frame.maxY > app.frame.height - 100 { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(time.label, "15:10")
        snapshot("ring")
        // 3時の向き（6:00）から、右下（9:00）へ
        let from = ring.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))
        from.press(forDuration: 0.3, thenDragTo: ring.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.78)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(["8:5", "9:0"].contains { time.label.hasPrefix($0) }, time.label)
        snapshot("ringScrubbed")
        app.buttons["ringReset"].tap()
        XCTAssertEqual(time.label, "15:10")
    }

    /// 週の棒を押すと、その日の中身が出る
    func testTappingAWeekBarShowsThatDay() {
        let app = launch("week")
        let today = (Calendar.current.component(.weekday, from: Date()) + 5) % 7
        let bar = app.buttons["weekBar-\(today)"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        sleep(3)
        snapshot("weekTop")
        bar.tap()
        let close = app.buttons["中身をとじる"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        XCTAssertTrue(bar.isSelected)
        app.swipeUp()
        sleep(1)
        snapshot("weekDetail")
        app.buttons["openDayReview"].tap()
        XCTAssertTrue(app.staticTexts["ringTime"].waitForExistence(timeout: 5))
    }

    /// 時刻を決めない「やること」を足して、終わりにする
    func testAddingATaskWithoutATime() {
        let app = launch("today")
        let add = app.buttons["addTask"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        sleep(4)
        for _ in 0..<6 where !add.isHittable || add.frame.maxY > app.frame.height - 120 { app.swipeUp() }
        snapshot("tasks")
        add.tap()
        let title = app.textFields["planTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("math")
        sleep(1)
        snapshot("newTask")
        app.buttons["保存"].tap()
        let done = app.buttons["done-math"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        for _ in 0..<3 where done.frame.maxY > app.frame.height - 120 { app.swipeUp() }
        done.tap()
        XCTAssertTrue(done.isSelected)
        XCTAssertEqual(app.descendants(matching: .any)["endTime"].firstMatch.label, "22:05")
    }

    /// 自動で付いたラベルを、予定の画面で直す
    func testChangingALabel() {
        let app = launch("today")
        let row = app.descendants(matching: .any)["row-朝の企画書"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        sleep(4)
        for _ in 0..<4 where !row.isHittable || row.frame.maxY > app.frame.height - 120 { app.swipeUp() }
        XCTAssertTrue(row.label.contains("仕事"), row.label)
        row.tap()
        let picker = app.buttons["labelPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        app.buttons["勉強"].firstMatch.tap()
        sleep(1)
        snapshot("editorLabel")
        app.buttons["保存"].tap()
        sleep(1)
        XCTAssertTrue(row.label.contains("勉強"), row.label)
        snapshot("todayRows")
    }

    func testWeekTasksFillWhenTapped() {
        let app = launch("task")
        let sentence = app.staticTexts["taskSentence"]
        XCTAssertTrue(sentence.waitForExistence(timeout: 10))
        sleep(3)
        XCTAssertTrue(sentence.label.contains("5 / 10"), sentence.label)
        app.buttons["task-英単語-5"].tap()
        XCTAssertTrue(sentence.label.contains("6 / 10"), sentence.label)
        snapshot("task")
    }

    /// 2本の指で広げても、指の間にある予定が、上や下に流れていかない
    func testPinchingKeepsTheTimeUnderTheFingers() {
        let app = launch("day", now: "13:20")
        let plan = app.descendants(matching: .any)["plan-資料づくり"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        sleep(4)
        let before = plan.frame
        snapshot("pinch0")
        plan.pinch(withScale: 1.8, velocity: 1)
        sleep(1)
        let wide = plan.frame
        snapshot("pinch1")
        XCTAssertGreaterThan(wide.height, before.height * 1.3)
        XCTAssertEqual(wide.midY, before.midY, accuracy: 30)
        plan.pinch(withScale: 0.5, velocity: -1)
        sleep(1)
        snapshot("pinch2")
        XCTAssertLessThan(plan.frame.height, wide.height * 0.8)
        XCTAssertEqual(plan.frame.midY, wide.midY, accuracy: 30)
        // 広げただけで、予定は動いていないし、開いてもいない
        XCTAssertFalse(app.descendants(matching: .any)["shiftedEnd"].exists)
        XCTAssertFalse(app.textFields["planTitle"].exists)
        // 指をはなした後は、いつもどおり予定を押せる
        plan.tap()
        XCTAssertTrue(app.textFields["planTitle"].waitForExistence(timeout: 3))
    }

    /// 短い予定が続いても、名前と時刻が重ならない
    func testShortPlansDoNotOverlap() {
        let app = launch("short", now: "12:30")
        let titles = ["休憩", "片づけ→TACを出る", "TAC:論点 Anki ① 約28枚", "水をのむ", "メール"]
        let plans = titles.map { app.descendants(matching: .any)["plan-\($0)"].firstMatch }
        XCTAssertTrue(plans[0].waitForExistence(timeout: 10))
        sleep(4)
        snapshot("short")
        for (i, a) in plans.enumerated() {
            for b in plans[(i + 1)...] { XCTAssertFalse(a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame.insetBy(dx: 1, dy: 1)), "\(a.label) と \(b.label)") }
        }
    }

    /// タイマーをいくつも同時に動かして、1つだけ終わらせる
    func testSeveralTimersRunAtOnce() {
        let app = launch("timers", now: "13:50")
        let count = app.staticTexts["timerCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        sleep(3)
        XCTAssertEqual(count.label, "3つ同時に動いています")
        app.buttons.matching(identifier: "stopTimer").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["2つ同時に動いています"].waitForExistence(timeout: 3))
        snapshot("timers")
        openTab("カレンダー", app)
        XCTAssertTrue(app.buttons["activeTimer-資料づくり"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("timersDay")
        app.buttons["activeTimer-資料づくり"].tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("timersScreen")
    }

    /// 毎週くり返す予定を作って、これからの分をまとめて消す
    func testRepeatingAPlan() {
        let app = launch("today")
        XCTAssertTrue(app.buttons["予定を追加"].firstMatch.waitForExistence(timeout: 10))
        sleep(4)
        app.buttons["予定を追加"].firstMatch.tap()
        let title = app.textFields["planTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("yoga")
        let first = app.buttons["weekday-0"]
        for _ in 0..<4 where !first.isHittable { app.swipeUp() }
        for index in 0..<7 where !app.buttons["weekday-\(index)"].isSelected { app.buttons["weekday-\(index)"].tap() }
        sleep(1)
        snapshot("repeat")
        app.buttons["保存"].tap()
        app.buttons["次の日"].firstMatch.tap()
        let row = app.descendants(matching: .any)["row-yoga"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable || row.frame.maxY > app.frame.height - 120 { app.swipeUp() }
        row.tap()
        let delete = app.buttons["予定を消す"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let all = app.buttons["これからの予定もぜんぶ消す"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 3))
        snapshot("repeatDelete")
        all.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
    }

    /// 設定から見本でためして、元の画面にもどる
    func testTryingTheSampleWithoutLoggingIn() {
        let app = launch("settings")
        XCTAssertTrue(app.buttons["helpLink"].waitForExistence(timeout: 10))
        sleep(3)
        openRow("helpLink", app)
        openRow("openSample", app)
        let close = app.buttons["closeSample"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("sample")
        openTab("設定", app)
        // 見本では、アカウントとAIは出さない
        XCTAssertTrue(app.buttons["screenLink"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["accountLink"].exists)
        XCTAssertFalse(app.buttons["aiNoticeLink"].exists)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }

    func testSettingsReduceMotionAndPrivacy() {
        let app = launch("settings")
        XCTAssertTrue(app.buttons["screenLink"].waitForExistence(timeout: 10))
        sleep(3)
        snapshot("settings")
        openRow("screenLink", app)
        let motion = app.switches["reducesMotion"]
        XCTAssertTrue(motion.waitForExistence(timeout: 5))
        for _ in 0..<4 where motion.frame.maxY > app.frame.height - 110 { app.swipeUp() }
        motion.switches.firstMatch.tap()
        XCTAssertEqual(motion.value as? String, "1")
        goBack(app)
        openRow("helpLink", app)
        snapshot("setHelp")
        openRow("privacyLink", app)
        XCTAssertTrue(app.staticTexts["iPhoneのカレンダー"].waitForExistence(timeout: 5))
        snapshot("privacy")
    }

    /// カレンダーの予定を入れるかどうかを、設定で変える
    func testCalendarCanBeTurnedOnInSettings() {
        let app = launch("settings")
        XCTAssertTrue(app.buttons["planLink"].waitForExistence(timeout: 10))
        sleep(3)
        openRow("planLink", app)
        let link = app.buttons["calendarLink"]
        openRow("calendarLink", app)
        let on = app.buttons["calendar-on"]
        XCTAssertTrue(on.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["calendar-off"].isSelected)
        on.tap()
        sleep(1)
        XCTAssertTrue(on.isSelected)
        snapshot("calendar")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 3))
        XCTAssertTrue(link.label.contains("入れる"))
    }

    /// 「今日」の画面で、前の日と次の日へ動く
    func testTodayMovesBetweenDays() {
        let app = launch("today")
        XCTAssertTrue(app.buttons["次の日"].firstMatch.waitForExistence(timeout: 10))
        sleep(4)
        app.buttons["次の日"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["に終わる予定です"].waitForExistence(timeout: 3))
        snapshot("tomorrow")
        app.descendants(matching: .any)["todayDate"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["endTime"].firstMatch.waitForExistence(timeout: 3))
    }

    func testAppearanceChangesOnTheSpot() {
        let app = launch("today")
        XCTAssertTrue(app.buttons["メニュー"].waitForExistence(timeout: 10))
        sleep(4)
        openTab("設定", app)
        openRow("screenLink", app)
        let light = app.buttons["appearance-light"], dark = app.buttons["appearance-dark"], auto = app.switches["appearanceAuto"]
        light.tap()
        sleep(1)
        XCTAssertTrue(light.isSelected)
        XCTAssertFalse(dark.isSelected)
        XCTAssertEqual(auto.value as? String, "0")
        snapshot("settingsLight")
        dark.tap()
        sleep(1)
        XCTAssertTrue(dark.isSelected)
        XCTAssertFalse(light.isSelected)
        snapshot("settingsDark")
        // 「自動」は、いまの明るさのままえらび直せる
        auto.switches.firstMatch.tap()
        sleep(1)
        XCTAssertEqual(auto.value as? String, "1")
        auto.switches.firstMatch.tap()
        sleep(1)
        XCTAssertEqual(auto.value as? String, "0")
        XCTAssertNotEqual(light.isSelected, dark.isSelected)
        auto.switches.firstMatch.tap()
    }

    func testLoginOffersGoogle() {
        let app = launch("login")
        // つぎへ で3つの場面を見て、押すと前の場面にもどれる
        let card = app.descendants(matching: .any)["welcomeCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        sleep(3)
        snapshot("welcome1")
        let next = app.buttons["welcomeNext"]
        next.tap()
        sleep(1)
        snapshot("welcome2")
        XCTAssertTrue(card.label.contains("30分のびて"))
        next.tap()
        sleep(1)
        snapshot("welcome3")
        XCTAssertTrue(card.label.contains("あした"))
        app.buttons["welcome-1"].tap()
        XCTAssertTrue(card.label.contains("14時から"))
        for _ in 0..<3 { next.tap(); usleep(700_000) }
        XCTAssertTrue(app.buttons["signInGoogle"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("login")
    }

    func testMonthDayOpensTheDayScreen() {
        let app = launch("month")
        sleep(4)
        XCTAssertTrue(app.buttons["month-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["month-2"].exists)
        let day = Calendar.current.component(.day, from: Date())
        let cell = app.buttons["month-\(day)"]
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        cell.tap()
        XCTAssertTrue(app.descendants(matching: .any)["plan-資料づくり"].firstMatch.waitForExistence(timeout: 5))
    }

    /// とばすは1ページずつ。AIをとばすと、AIの先のページは出ない。
    func testOnboardingWithoutAISkipsTheConnectionPages() {
        let app = launch("onboarding")
        let next = app.buttons["onboardingNext"]
        let skip = app.buttons["スキップ"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        sleep(5)
        snapshot("onboarding-1")
        skip.tap()
        XCTAssertTrue(app.staticTexts["カレンダーの予定"].waitForExistence(timeout: 3))
        app.buttons["calendar-on"].tap()
        sleep(1)
        snapshot("onboarding-2")
        next.tap()
        XCTAssertTrue(app.staticTexts["ふだん使うAI"].waitForExistence(timeout: 3))
        XCTAssertFalse(next.isEnabled)
        skip.tap()
        XCTAssertTrue(app.staticTexts["使うものだけオン"].waitForExistence(timeout: 3))
        // 通知とロック画面のタイマーは、両方オンにできる
        let notice = app.descendants(matching: .any)["feature-notifications"].firstMatch
        let lock = app.descendants(matching: .any)["feature-lockScreen"].firstMatch
        snapshot("features1")
        for card in [notice, lock] where card.value as? String == "オフ" { card.tap() }
        // はじめての時だけ、iPhoneが通知の許可を聞く
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["許可"].firstMatch
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        sleep(1)
        XCTAssertEqual(notice.value as? String, "オン")
        XCTAssertEqual(lock.value as? String, "オン")
        snapshot("features2")
        // 通知をオンにすると、アプリからのひとことが3つともオンで出る
        for kind in ["morning", "week", "evening"] { XCTAssertEqual(app.switches["voice-\(kind)"].firstMatch.value as? String, "1", kind) }
        app.swipeUp()
        sleep(1)
        snapshot("features3")
        skip.tap()
        XCTAssertTrue(app.staticTexts["設定が終わりました"].waitForExistence(timeout: 3))
        sleep(1)
        snapshot("onboarding-done")
        // まとめから直して、まとめにもどる
        app.buttons["summary-カレンダー"].tap()
        XCTAssertTrue(app.staticTexts["カレンダーの予定"].waitForExistence(timeout: 3))
        app.buttons["calendar-off"].tap()
        next.tap()
        XCTAssertTrue(app.buttons["summary-カレンダー"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["summary-カレンダー"].label.contains("入れない"))
        next.tap()
        // 使い方も、1ページずつとばせる
        XCTAssertTrue(app.staticTexts["長押しでタイマー"].waitForExistence(timeout: 8))
        for _ in 0..<6 { skip.tap(); usleep(700_000) }
        XCTAssertTrue(app.staticTexts["今日の予定はまだありません"].waitForExistence(timeout: 5))
    }

    /// はじめの設定と使い方を、1ページずつ全部とばす
    private func skipSetup(_ app: XCUIApplication) {
        let skip = app.buttons["スキップ"]
        while !app.staticTexts["設定が終わりました"].exists { skip.tap(); usleep(500_000) }
        app.buttons["onboardingNext"].tap()
        _ = app.staticTexts["長押しでタイマー"].waitForExistence(timeout: 8)
        for _ in 0..<6 { skip.tap(); usleep(700_000) }
    }

    func testConnectorURLIsMadeCopiedAndReplaced() {
        let app = launch("onboarding")
        let next = app.buttons["onboardingNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        sleep(5)
        next.tap()
        next.tap()
        app.buttons["Claude"].tap()
        next.tap()
        XCTAssertTrue(app.buttons["createConnector"].waitForExistence(timeout: 3))
        snapshot("connector-empty")
        app.buttons["createConnector"].tap()
        let url = app.staticTexts["connectorURL"]
        XCTAssertTrue(url.waitForExistence(timeout: 3))
        let first = url.label
        app.buttons["copyConnector"].tap()
        XCTAssertTrue(app.buttons["コピーしました"].waitForExistence(timeout: 3))
        sleep(1)
        snapshot("connector-ready")
        app.buttons["connectorMenu"].tap()
        app.buttons["URLを作り直す"].tap()
        app.alerts.buttons["作り直す"].tap()
        XCTAssertTrue(app.buttons["URLをコピー"].waitForExistence(timeout: 3))
        XCTAssertNotEqual(url.label, first)
    }

    /// 見本ではない本物のアプリで、AI役が送った予定が画面に出るまで。TEST_RUNNER_LIVE_CONNECTOR=1 を付けた時だけ動く。
    /// 最後にアカウントとデータを削除するので、サーバーにも残らない。
    func testLivePlanFromAIAppears() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_CONNECTOR"] == "1")
        let app = XCUIApplication()
        app.launch()
        let begin = app.buttons["welcomeNext"]
        XCTAssertTrue(begin.waitForExistence(timeout: 15), "はじめての状態で動かしてください")
        sleep(3)
        for _ in 0..<3 { begin.tap(); usleep(700_000) }
        app.buttons["ログインしないで使う"].tap()
        let next = app.buttons["onboardingNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        next.tap()
        app.buttons["Claude"].tap()
        next.tap()
        app.buttons["createConnector"].tap()
        let url = app.staticTexts["connectorURL"]
        XCTAssertTrue(url.waitForExistence(timeout: 20))
        let address = try XCTUnwrap(URL(string: url.label))
        skipSetup(app)
        XCTAssertTrue(app.staticTexts["今日の予定はまだありません"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)

        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        let start = Date.now.addingTimeInterval(600).formatted(.iso8601)
        let end = Date.now.addingTimeInterval(3000).formatted(.iso8601)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": "add_plans", "arguments": ["plans": [["title": "AIの予定", "start": start, "end": end]]]],
        ])
        _ = try await URLSession.shared.data(for: request)

        app.activate()
        XCTAssertTrue(app.descendants(matching: .any)["arrivedBanner"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["AIの予定"].firstMatch.waitForExistence(timeout: 5))
        snapshot("live-arrived")

        openTab("設定", app)
        let account = app.buttons["accountLink"]
        for _ in 0..<6 where !account.isHittable { app.swipeUp() }
        account.tap()
        app.buttons["deleteAccount"].tap()
        app.alerts.buttons["削除する"].tap()
        XCTAssertTrue(begin.waitForExistence(timeout: 15))
    }

    func testDeletingTheAccountReturnsToTheFirstScreen() {
        let app = launch("today")
        XCTAssertTrue(app.buttons["メニュー"].waitForExistence(timeout: 10))
        sleep(4)
        openTab("設定", app)
        let link = app.buttons["accountLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        while !link.isHittable { app.swipeUp() }
        link.tap()
        app.buttons["deleteAccount"].tap()
        app.alerts.buttons["削除する"].tap()
        XCTAssertTrue(app.buttons["welcomeNext"].waitForExistence(timeout: 5))
    }

    /// タイマーを始めてホームへ出ると、アイランドとロック画面に残り時間が出る
    func testLiveActivityShowsOutsideTheApp() {
        let app = launch("timer", now: "13:30")
        XCTAssertTrue(app.buttons["startTimer"].waitForExistence(timeout: 10))
        sleep(3)
        app.buttons["startTimer"].tap()
        sleep(4)
        snapshot("running")
        XCUIDevice.shared.press(.home)
        sleep(3)
        snapshot("island")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(3)
        snapshot("lock")
        XCTAssertTrue(springboard.staticTexts["資料づくり"].firstMatch.exists)
        // ロック画面のボタンも効く
        let pause = springboard.buttons["一時停止"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 5), springboard.debugDescription)
        pause.tap()
        let resume = springboard.buttons["再開"].firstMatch
        let isPaused = resume.waitForExistence(timeout: 10)
        snapshot("lock-paused")
        XCTAssertTrue(isPaused, springboard.debugDescription)
    }

    /// 夜のひとことが本当に届いて、押すと1日のまとめが開くまで。TEST_RUNNER_VOICES=1 を付けた時だけ動く（2〜3分待つ）。
    func testTheEveningVoiceArrivesAndOpensTheSummary() throws { try receiveVoice("eveningMinutes") }

    /// 朝のひとことが届いて、押すと「今日」が開くまで
    func testTheMorningVoiceArrivesAndOpensToday() throws { try receiveVoice("morningMinutes") }

    private func receiveVoice(_ key: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VOICES"] == "1")
        let isMorning = key == "morningMinutes"
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = XCUIApplication()
        app.launch()
        let begin = app.buttons["welcomeNext"]
        if begin.waitForExistence(timeout: 8) {
            sleep(3)
            for _ in 0..<3 { begin.tap(); usleep(700_000) }
            app.buttons["ログインしないで使う"].tap()
            skipSetup(app)
        }
        let morning = app.buttons["今日をはじめる"]
        if morning.waitForExistence(timeout: 5) { morning.tap() }
        let add = app.buttons["予定を追加"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        sleep(4)
        add.tap()
        let title = app.textFields["planTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("math")
        app.buttons["保存"].tap()
        sleep(2)
        openTab("設定", app)
        openRow("aiNoticeLink", app)
        openRow("noticeLink", app)
        let notice = app.descendants(matching: .any)["feature-notifications"].firstMatch
        if notice.value as? String == "オフ" { press(notice) }
        let allow = home.buttons["許可"].firstMatch
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        sleep(2)
        XCTAssertEqual(notice.value as? String, "オン")
        snapshot("voiceSettings")
        app.terminate()

        // 時刻を2分後にして開き、予約ができたら、アプリを完全に閉じて待つ
        let now = Calendar.current.dateComponents([.hour, .minute], from: .now)
        app.launchArguments = ["-\(key)", "\(now.hour! * 60 + now.minute! + 2)"]
        app.launch()
        sleep(8)
        app.terminate()
        let banner = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '今日の予定は' OR label CONTAINS '今日はどうでしたか' OR label CONTAINS 'できました' OR label CONTAINS 'に終わります、' OR label CONTAINS '最初は' OR label CONTAINS 'いまの予定が見られます'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 150))
        snapshot("voiceBanner")
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(6)
        snapshot("voiceOpened")
        if isMorning {
            XCTAssertTrue(app.buttons["予定を追加"].firstMatch.exists, app.debugDescription)
        } else {
            XCTAssertTrue(app.staticTexts["1日のまとめ"].firstMatch.exists, app.debugDescription)
        }
    }

    /// 本物のアプリで足した予定が、ホーム画面のウィジェットに出るまで。TEST_RUNNER_HOME_WIDGETS=1 を付けた時だけ動く。
    /// ウィジェットはホーム画面に残る（アプリを消すと一緒に消える）。
    func testWidgetsOnTheHomeScreen() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HOME_WIDGETS"] == "1")
        let app = XCUIApplication()
        let plan = "math\(Int.random(in: 100...999))"
        app.launch()
        let begin = app.buttons["welcomeNext"]
        if begin.waitForExistence(timeout: 8) {
            sleep(3)
            for _ in 0..<3 { begin.tap(); usleep(700_000) }
            app.buttons["ログインしないで使う"].tap()
            skipSetup(app)
        }
        let morning = app.buttons["今日をはじめる"]
        if morning.waitForExistence(timeout: 5) { morning.tap() }
        let add = app.buttons["予定を追加"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        sleep(4)
        add.tap()
        let title = app.textFields["planTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(plan)
        app.buttons["保存"].tap()
        sleep(3)
        snapshot("app")
        XCUIDevice.shared.press(.home)
        sleep(2)

        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // 前に置いたものが残っている時は、置きなおさない
        for name in ["今日の終わり", "今日の予定"] where !home.staticTexts["に終わります"].firstMatch.exists || name == "今日の予定" && !home.staticTexts[plan].firstMatch.exists {
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
            let edit = home.buttons["編集"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5), home.debugDescription)
            edit.tap()
            let gallery = home.buttons["ウィジェットを追加"].firstMatch
            XCTAssertTrue(gallery.waitForExistence(timeout: 5), home.debugDescription)
            gallery.tap()
            let search = home.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 10), home.debugDescription)
            search.tap()
            search.typeText("MyStudyApp")
            sleep(3)
            snapshot("search")
            let row = home.cells.matching(NSPredicate(format: "label CONTAINS 'MyStudyApp'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), home.debugDescription)
            row.tap()
            sleep(3)
            for _ in 0..<12 where !home.staticTexts[name].firstMatch.isHittable { home.swipeLeft(); sleep(1) }
            snapshot("gallery-\(name)")
            home.buttons.matching(NSPredicate(format: "label CONTAINS 'ウィジェットを追加'")).firstMatch.tap()
            sleep(3)
            XCUIDevice.shared.press(.home)
            sleep(2)
        }
        snapshot("home")
        XCTAssertTrue(home.staticTexts[plan].firstMatch.exists, home.debugDescription)

        // アプリを終わらせてから、ウィジェットの丸を押しても、アプリに伝わる
        app.terminate()
        sleep(2)
        home.buttons["\(plan)を終わりにする"].firstMatch.tap()
        let undo = home.buttons["\(plan)をまだにもどす"].firstMatch
        let isDone = undo.waitForExistence(timeout: 20)
        snapshot("home-done")
        XCTAssertTrue(isDone)
        app.launch()
        let done = app.buttons["done-\(plan)"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertTrue(done.isSelected)
    }

    /// 見た目を確かめるための撮影
    func testPhotographTheOtherPages() {
        var app = launch("onboarding")
        let next = app.buttons["onboardingNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        sleep(4)
        snapshot("step1")
        next.tap(); sleep(1); snapshot("step2")
        next.tap()
        app.buttons["Claude"].firstMatch.tap()
        next.tap(); sleep(1); snapshot("step3")
        XCTAssertFalse(next.isEnabled)
        app.buttons["createConnector"].tap(); sleep(1)
        next.tap(); sleep(1); snapshot("step4")
        XCTAssertFalse(next.isEnabled)
        app.buttons["この文をコピー"].tap()
        next.tap(); sleep(1); snapshot("step5")
        next.tap(); sleep(1); snapshot("step6")

        app = launch("today")
        sleep(4)
        openTab("設定", app); sleep(1); snapshot("settings")
        for (group, groupName, pages) in [
            ("planLink", "setPlan", [("goalLink", "setGoal"), ("labelLink", "setLabel")]),
            ("aiNoticeLink", "setAINotice", [("aiLink", "setAI"), ("noticeLink", "setNotice")]),
        ] {
            openRow(group, app); snapshot(groupName)
            for (id, name) in pages {
                openRow(id, app); snapshot(name)
                if id == "noticeLink" {
                    XCTAssertTrue(app.descendants(matching: .any)["feature-notifications"].firstMatch.exists)
                    XCTAssertTrue(app.descendants(matching: .any)["feature-lockScreen"].firstMatch.exists)
                }
                goBack(app)
            }
            goBack(app)
        }
        openRow("accountLink", app); snapshot("setAccount")
        goBack(app)
        openRow("screenLink", app); snapshot("setScreen")
        app = launch("day", now: "12:30")
        sleep(4)
        app.descendants(matching: .any)["plan-資料づくり"].firstMatch.tap(); sleep(1); snapshot("editor")
    }

    /// 見本データなし。入れたばかりのアプリで、iPhoneのカレンダーから終わる時刻が出るまで。
    /// SimulatorCalendarTests で予定を入れてから、アプリを消した状態で動かす。
    func testFreshInstallReadsTheCalendar() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .calendar)
        app.launch()
        let began = Date()
        let begin = app.buttons["welcomeNext"]
        try XCTSkipUnless(begin.waitForExistence(timeout: 8), "はじめての起動ではない")
        for _ in 0..<3 { begin.tap(); usleep(700_000) }
        app.buttons["ログインしないで使う"].tap()
        skipSetup(app)
        let read = app.buttons["iPhoneのカレンダーの予定を入れる"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        snapshot("empty")
        read.tap()
        app.buttons["calendar-on"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["フルアクセスを許可"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        snapshot("permission")
        allow.tap()
        app.buttons["calendarDone"].tap()
        let end = app.descendants(matching: .any)["endTime"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertEqual(end.label, "22:05")
        print("終わる時刻が出るまで: \(Int(Date().timeIntervalSince(began)))秒")
        sleep(3)
        snapshot("calendarRead")
        // アプリを閉じて開きなおしても残っている
        app.terminate()
        app.launch()
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        XCTAssertEqual(end.label, "22:05")
    }

    /// iPad の横向きの撮影（左7：右3）
    func testPhotographIPadLandscape() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        for (screen, now) in [("login", "11:40"), ("today", "11:40"), ("day", "12:30"), ("month", "11:40"), ("week", "11:40"), ("timer", "13:30"), ("wrap", "22:05")] {
            let app = launch(screen, now: now)
            sleep(6)
            if screen == "timer" { app.buttons["startTimer"].tap(); sleep(4) }
            snapshot("pad-\(screen)")
        }
    }
}
