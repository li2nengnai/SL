import XCTest

final class SLUITests: XCTestCase {
    @MainActor
    private func waitForCondition(
        _ predicate: NSPredicate,
        object: Any,
        timeout: TimeInterval = 6,
        description: String
    ) {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: object)
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Timed out waiting for: \(description)")
    }

    @MainActor
    private func focusArchiveSlice(
        _ sliceID: String,
        expectedTitle: String,
        in app: XCUIApplication,
        actionButtonID: String = "archive-open-focused"
    ) {
        let slice = app.buttons[sliceID].firstMatch
        XCTAssertTrue(slice.waitForExistence(timeout: 6), "Missing slice: \(sliceID)")
        // Adjacent panes overlap. Aim at the matching engraved tick, not the occluded centre.
        let ruler = app.descendants(matching: .any)["archive-ruler"].firstMatch
        let ids = ["archive-notes", "archive-map", "archive-cards", "archive-practice",
                   "archive-mistakes", "archive-exam", "archive-math", "archive-it"]
        guard let index = ids.firstIndex(of: sliceID) else { return XCTFail("Unknown module: \(sliceID)") }
        ruler.coordinate(withNormalizedOffset: CGVector(dx: (CGFloat(index) + 0.5) / 8, dy: 0.5)).tap()
        let focusLabel = app.descendants(matching: .any)["archive-focus-label"].firstMatch
        XCTAssertTrue(focusLabel.waitForExistence(timeout: 6), "Missing archive-focus-label")
        waitForCondition(
            NSPredicate(format: "label CONTAINS %@", expectedTitle),
            object: focusLabel,
            timeout: 6,
            description: "archive-focus-label contains \(expectedTitle)"
        )
        let actionButton = app.buttons[actionButtonID].firstMatch
        XCTAssertTrue(actionButton.waitForExistence(timeout: 6), "Missing \(actionButtonID)")
        waitForCondition(
            NSPredicate(format: "isEnabled == true"),
            object: actionButton,
            timeout: 6,
            description: "\(actionButtonID) becomes enabled after settle"
        )
    }

    @MainActor
    private func openArchiveModule(in app: XCUIApplication, from button: String = "archive-open-focused") {
        app.buttons[button].firstMatch.tap()
        let action = app.buttons["hall-subject-module-open"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        XCTAssertTrue(action.isHittable)
        action.tap()
    }

    @MainActor
    private func returnToModules(in app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["hall-subject-module-open"].firstMatch.waitForExistence(timeout: 6))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["archive-open-focused"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["hall-pocket-gallery"].firstMatch.exists)
    }

    @MainActor
    func testDirectSend() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SL_CHECK_REMOTE_DEMO"] = "review"
        app.launch()
        let draft = app.descendants(matching: .any)["remote-draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        XCTAssertEqual(draft.value as? String, "请整理本轮测试结果，标出还需要我确认的项目。")
        let send = app.buttons["remote-send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertFalse(app.buttons["确认发送并回车"].exists)
        XCTAssertFalse(app.buttons["继续编辑"].exists)
        app.terminate()
    }

    @MainActor
    func testSpaceAndStudy() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        func tap(_ key: String) {
            let target = app.descendants(matching: .any)[key].firstMatch
            XCTAssertTrue(target.waitForExistence(timeout: 12), "Missing control: \(key)")
            target.tap()
        }
        let cardButton = app.buttons["pin-make"].firstMatch
        XCTAssertTrue(cardButton.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["pin-learn"].firstMatch.exists)
        XCTAssertFalse(app.buttons["recent"].exists)
        for id in ["spaces", "quick-remote", "quick-studio", "options", "main-action", "library"] {
            XCTAssertTrue(app.buttons[id].exists, id)
            XCTAssertGreaterThanOrEqual(app.buttons[id].frame.height, 44, id)
        }
        let initialY = cardButton.frame.midY
        tap("options")
        tap("arrange")
        let tile = app.descendants(matching: .any)["move-make"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["move-learn"].firstMatch.exists)
        let cardX = tile.frame.midX
        let middle = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.35, thenDragTo: middle.withOffset(CGVector(dx: -180, dy: 0)))
        XCTAssertEqual(tile.frame.midX, cardX, accuracy: 10)
        middle.press(forDuration: 0.35, thenDragTo: middle.withOffset(CGVector(dx: 15, dy: 180)))
        tap("finish-edit")
        app.terminate()
        app.launch()
        XCTAssertTrue(cardButton.waitForExistence(timeout: 10))
        XCTAssertEqual(cardButton.frame.midY - initialY, 180, accuracy: 10)
        tap("library")
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["tool-learn"].firstMatch.exists)
        XCTAssertTrue(app.buttons["tool-/practice"].firstMatch.exists)
        XCTAssertTrue(app.buttons["tool-graph"].firstMatch.exists)
        search.tap()
        search.typeText("SL")
        tap("清除搜索")
        tap("tool-new")
        let editor = app.textViews["note-editor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        editor.tap()
        editor.typeText("SL 15")
        XCUIDevice.shared.system.open(URL(string: "sl://remote")!)
        XCTAssertTrue(editor.exists)
        XCTAssertEqual(editor.value as? String, "SL 15")
        tap("save-tool")
        XCTAssertTrue(app.buttons["配对电脑"].firstMatch.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        tap("library")
        XCTAssertTrue(app.buttons["library-recent"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    func testStudyPullUpLaunchAndReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let start = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["glass-archive"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["archive-focus-label"].firstMatch.exists)
        XCTAssertTrue(app.buttons["archive-practice"].firstMatch.exists)
        app.buttons["close-study"].firstMatch.tap()
        XCTAssertTrue(mainAction.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["spaces"].firstMatch.label.contains("日常"))
    }

    @MainActor
    func testStudyPullUpBelowThresholdRebounds() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let start = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -45)))
        XCTAssertFalse(app.buttons["close-study"].firstMatch.waitForExistence(timeout: 1.5))
        XCTAssertFalse(app.textViews["note-editor"].firstMatch.exists)
        XCTAssertTrue(mainAction.exists)
    }

    @MainActor
    func testStudyHallStagesAndOverflow() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let start = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))

        XCTAssertTrue(app.descendants(matching: .any)["glass-archive"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["archive-focus-label"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["archive-control-bar"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["hall-pocket-gallery"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["hall-subject-filter"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["archive-detail"].firstMatch.exists)
        XCTAssertFalse(app.buttons["hall-module-details"].firstMatch.exists)
        for archiveID in [
            "archive-notes", "archive-map", "archive-cards", "archive-practice",
            "archive-mistakes", "archive-exam", "archive-math", "archive-it"
        ] {
            XCTAssertTrue(app.buttons[archiveID].firstMatch.exists, archiveID)
        }

        // Focus 07 函数实验室 (/math) -> spotlights 高数一 linkage action -> open embedded GraphLab -> pop back preserves focus index
        focusArchiveSlice("archive-math", expectedTitle: "函数实验室", in: app)
        app.buttons["archive-open-focused"].firstMatch.tap()
        let title = app.staticTexts["hall-module-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        XCTAssertEqual(title.label, "函数实验室")
        XCTAssertFalse(app.descendants(matching: .any)["archive-ruler"].firstMatch.exists)
        let action = app.buttons["hall-subject-module-open"].firstMatch
        XCTAssertTrue(action.label.contains("函数实验"))
        action.tap()
        XCTAssertTrue(app.descendants(matching: .any)["graph-canvas"].firstMatch.waitForExistence(timeout: 8))
        returnToModules(in: app)
        let focusLabel = app.descendants(matching: .any)["archive-focus-label"].firstMatch
        XCTAssertTrue(focusLabel.waitForExistence(timeout: 6))
        XCTAssertTrue(focusLabel.label.contains("函数实验室"))

        // Overflow menu ("study-more") exposes the remaining 7 tools
        let more = app.buttons["study-more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        more.tap()
        XCTAssertTrue(app.buttons["学习记录"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["学习偏好"].firstMatch.exists)
        XCTAssertTrue(app.buttons["全部工具索引"].firstMatch.exists)
    }

    @MainActor
    func testPocketCardPullOutAndModels() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let start = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))

        app.descendants(matching: .any)["archive-focus-label"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["archive-inspect"].firstMatch.waitForExistence(timeout: 5))
        openArchiveModule(in: app, from: "archive-open")
        XCTAssertTrue(app.buttons["subject"].firstMatch.waitForExistence(timeout: 8))
        returnToModules(in: app)

        focusArchiveSlice("archive-map", expectedTitle: "知识图谱", in: app)
        app.descendants(matching: .any)["archive-focus-label"].firstMatch.tap()
        XCTAssertTrue(app.buttons["archive-open"].firstMatch.waitForExistence(timeout: 5))
        openArchiveModule(in: app, from: "archive-open")
        XCTAssertTrue(app.descendants(matching: .any)["knowledge-map"].firstMatch.waitForExistence(timeout: 8))
        let mode = app.buttons["knowledge-map-mode"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        let scope = app.descendants(matching: .any)["map-subject-filter"].firstMatch
        XCTAssertTrue(scope.buttons["全部"].firstMatch.isSelected)
        XCTAssertTrue(app.staticTexts["88 节点 · 153 关联"].firstMatch.exists)
        mode.tap()
        let node = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'knowledge-node-'")).firstMatch
        XCTAssertTrue(node.waitForExistence(timeout: 5))
        node.tap()
        let close = app.buttons["关闭节点详情"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        mode.tap()
        XCTAssertTrue(app.buttons["重置视图"].firstMatch.waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("ZZZ_NO_MATCH_999")
        XCTAssertTrue(app.staticTexts["没有匹配的节点"].firstMatch.waitForExistence(timeout: 5))
        search.buttons.firstMatch.tap()
        let cancel = app.buttons["取消"].firstMatch
        if cancel.exists && cancel.isHittable { cancel.tap() }
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        returnToModules(in: app)

        // 3. Slice 08 信息演练 (/it-lab) -> wait until settled -> BinaryLab -128 two's complement boundary verification
        focusArchiveSlice("archive-it", expectedTitle: "信息演练", in: app)
        openArchiveModule(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["binary-lab"].firstMatch.waitForExistence(timeout: 8))
        let minPreset = app.buttons["binary-preset--128"].firstMatch
        if !minPreset.isHittable { app.swipeUp() }
        minPreset.tap()
        XCTAssertTrue(app.staticTexts["不可表示"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSpaceSwitcherCanEnterLearnSpace() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let spacesButton = app.buttons["spaces"].firstMatch
        XCTAssertTrue(spacesButton.waitForExistence(timeout: 10))
        spacesButton.tap()
        let learnSpace = app.buttons["space-learn"].firstMatch
        XCTAssertTrue(learnSpace.waitForExistence(timeout: 8))
        learnSpace.tap()

        // Learn space hosts the single SLStudyHall directly on Home and hides the "电脑离线" status pill
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "study-hall").count, 1)
        XCTAssertTrue(app.descendants(matching: .any)["glass-archive"].firstMatch.exists)
        XCTAssertFalse(app.buttons["home-status"].exists)
        XCTAssertFalse(app.staticTexts["电脑离线"].exists)

        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 8))
        XCTAssertTrue(mainAction.label.contains("刷题"))

        // Focused on 04 刷题 and 01 笔记: unified ruler CTA ("archive-open-focused") sits cleanly above bottom bar with zero redundant green detail card
        XCTAssertFalse(app.descendants(matching: .any)["archive-detail"].firstMatch.exists)
        XCTAssertFalse(app.buttons["archive-show-detail"].firstMatch.exists)
        let openFocused = app.buttons["archive-open-focused"].firstMatch
        XCTAssertTrue(openFocused.waitForExistence(timeout: 6))
        XCTAssertTrue(openFocused.isHittable)
        XCTAssertLessThanOrEqual(openFocused.frame.maxY, mainAction.frame.minY - 12)

        // Switching to 01 笔记 (different route from bottom main-action): keeps independent "archive-open-focused" cleanly above bottom bar
        focusArchiveSlice("archive-notes", expectedTitle: "笔记", in: app, actionButtonID: "archive-open-focused")
        let openNotes = app.buttons["archive-open-focused"].firstMatch
        XCTAssertTrue(openNotes.isHittable)
        XCTAssertLessThanOrEqual(openNotes.frame.maxY, mainAction.frame.minY - 12)
        let back = app.buttons["close-study"].firstMatch
        XCTAssertTrue(back.isHittable)
        XCTAssertGreaterThanOrEqual(back.frame.minY, spacesButton.frame.maxY)
        back.tap()
        XCTAssertTrue(app.buttons["home-status"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(spacesButton.label.contains("日常"))
    }

    @MainActor
    func testNoHorizontalSpaceSwipeAndFixedPullToStudyHall() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let spacesButton = app.buttons["spaces"].firstMatch
        XCTAssertTrue(spacesButton.waitForExistence(timeout: 10))
        XCTAssertTrue(spacesButton.label.contains("日常"))

        // R1: Horizontal drag on blank sky canvas must never switch space
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        center.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.45)))
        center.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.45)))
        XCTAssertTrue(spacesButton.label.contains("日常"))
        XCTAssertFalse(app.descendants(matching: .any)["study-hall"].firstMatch.exists)

        // Switch to "创作" then pull up on main-action -> still enters single "专升本" Study Hall and returns to "创作"
        spacesButton.tap()
        let makeSpace = app.buttons["space-make"].firstMatch
        XCTAssertTrue(makeSpace.waitForExistence(timeout: 6))
        makeSpace.tap()
        XCTAssertTrue(spacesButton.label.contains("创作"))

        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 8))
        let pullStart = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        pullStart.press(forDuration: 0.05, thenDragTo: pullStart.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "study-hall").count, 1)

        app.buttons["close-study"].firstMatch.tap()
        XCTAssertTrue(spacesButton.waitForExistence(timeout: 8))
        XCTAssertTrue(spacesButton.label.contains("创作"))

        spacesButton.tap()
        let learn = app.buttons["space-learn"].firstMatch
        XCTAssertTrue(learn.waitForExistence(timeout: 6))
        learn.tap()
        let back = app.buttons["close-study"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        XCTAssertTrue(back.label.contains("创作"))
        back.tap()
        XCTAssertTrue(app.buttons["home-status"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertTrue(spacesButton.label.contains("创作"))
        spacesButton.tap()
        let personal = app.buttons["space-personal"].firstMatch
        XCTAssertTrue(personal.waitForExistence(timeout: 6))
        personal.tap()
    }

    @MainActor
    func testFastArchiveSwitchesKeepSingleFocusConsistent() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let pullStart = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        pullStart.press(forDuration: 0.05, thenDragTo: pullStart.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))

        // Rapidly jump across >= 5 modules then reverse to 07 函数实验室 and verify settled label + route match
        let ruler = app.descendants(matching: .any)["archive-ruler"].firstMatch
        for index in [0, 7, 1, 5, 2] {
            ruler.coordinate(withNormalizedOffset: CGVector(dx: (CGFloat(index) + 0.5) / 8, dy: 0.5)).tap()
        }
        focusArchiveSlice("archive-math", expectedTitle: "函数实验室", in: app)
        openArchiveModule(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["graph-canvas"].firstMatch.waitForExistence(timeout: 8))
        returnToModules(in: app)
        let focusLabel = app.descendants(matching: .any)["archive-focus-label"].firstMatch
        XCTAssertTrue(focusLabel.waitForExistence(timeout: 6))
        XCTAssertTrue(focusLabel.label.contains("函数实验室"))

        // R4: Close-up inspect does not squeeze detail card out of bounds; close button returns to browse cleanly
        let stageBefore = app.descendants(matching: .any)["glass-archive"].firstMatch.frame
        focusLabel.tap()
        XCTAssertTrue(app.descendants(matching: .any)["archive-inspect"].firstMatch.waitForExistence(timeout: 5))
        let stageDuringInspect = app.descendants(matching: .any)["glass-archive"].firstMatch.frame
        XCTAssertEqual(stageBefore.height, stageDuringInspect.height, accuracy: 2.0)
        app.buttons["archive-inspect-close"].firstMatch.tap()
        XCTAssertFalse(app.descendants(matching: .any)["archive-inspect"].firstMatch.waitForExistence(timeout: 1.5))

        // R3: Closing from a non-default slice (07 函数实验室) returns cleanly to origin and same-session re-entry preserves focus
        app.buttons["close-study"].firstMatch.tap()
        XCTAssertTrue(mainAction.waitForExistence(timeout: 8))
        let rePull = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        rePull.press(forDuration: 0.05, thenDragTo: rePull.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(focusLabel.waitForExistence(timeout: 8))
        XCTAssertTrue(focusLabel.label.contains("函数实验室"))
    }

    @MainActor
    func testMistakesEmptyFullWidthAndSearchFilter() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let start = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))

        // 1. Empty Mistakes book: full-width container (no 36pt collapse) + "还没有错题"
        focusArchiveSlice("archive-mistakes", expectedTitle: "错题本", in: app)
        openArchiveModule(in: app)
        let mistakesView = app.descendants(matching: .any)["mistakes-view"].firstMatch
        XCTAssertTrue(mistakesView.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(mistakesView.frame.width, 320)
        XCTAssertTrue(app.staticTexts["还没有错题"].firstMatch.waitForExistence(timeout: 5))
        returnToModules(in: app)

        // 2. Bookmark 1 question in Practice so Mistakes has 1 item
        focusArchiveSlice("archive-practice", expectedTitle: "刷题", in: app)
        openArchiveModule(in: app)
        let bookmarkButton = app.buttons["标记到错题本"].firstMatch
        XCTAssertTrue(bookmarkButton.waitForExistence(timeout: 8))
        bookmarkButton.tap()
        returnToModules(in: app)

        // 3. Re-open Mistakes -> search unmatched keyword -> "没有匹配的错题" -> clear search -> restores item
        focusArchiveSlice("archive-mistakes", expectedTitle: "错题本", in: app)
        openArchiveModule(in: app)
        let retryAllButton = app.buttons["重新练习这 1 道错题"].firstMatch
        XCTAssertTrue(retryAllButton.waitForExistence(timeout: 8))

        let searchField = app.searchFields.firstMatch
        if !searchField.exists {
            app.swipeDown()
        }
        XCTAssertTrue(searchField.waitForExistence(timeout: 6))
        searchField.tap()
        searchField.typeText("ZZZ_NO_MATCH_999")
        XCTAssertTrue(app.staticTexts["没有匹配的错题"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(mistakesView.frame.width, 320)

        let clearSearchButton = searchField.buttons.firstMatch
        if clearSearchButton.exists {
            clearSearchButton.tap()
        }
        XCTAssertTrue(retryAllButton.waitForExistence(timeout: 6))

        retryAllButton.tap()
        let remove = app.buttons["取消错题标记"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 6))
        remove.tap()
        XCTAssertTrue(bookmarkButton.waitForExistence(timeout: 6))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["还没有错题"].firstMatch.waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home-status"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    func testCardRevealAndSubjectChange() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SL_CHECK_PATH"] = "/flashcards"
        app.launch()
        let reveal = app.buttons["reveal"].firstMatch
        XCTAssertTrue(reveal.waitForExistence(timeout: 8))
        reveal.tap()
        let rating = app.buttons["rate-3"].firstMatch
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        let subject = app.buttons["subject"].firstMatch
        let next = subject.label.contains("英语") ? "政治" : "英语"
        subject.tap()
        let option = app.buttons[next].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        XCTAssertFalse(rating.exists)
        subject.tap()
        let all = app.buttons["全部科目"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
    }

    @MainActor
    func testUniversalPanelLongPressAndSpaceDefaults() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        XCTAssertTrue(mainAction.label.contains("随手记"))

        // 380ms long press opens compact Universal Panel and strictly suppresses short-press compose editor
        mainAction.press(forDuration: 0.50)
        let panel = app.descendants(matching: .any)["universal-action-panel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let reset = app.buttons["universal-reset-primary"].firstMatch
        XCTAssertTrue(reset.exists)
        XCTAssertFalse(reset.isEnabled)
        XCTAssertFalse(app.textViews["note-editor"].firstMatch.exists)

        // Persistent space switch inside Universal Panel -> Make space default action is "新建草稿"
        let makeChip = app.buttons["universal-space-make"].firstMatch
        XCTAssertTrue(makeChip.waitForExistence(timeout: 4))
        makeChip.tap()
        XCTAssertTrue(app.buttons["spaces"].firstMatch.label.contains("创作"))
        XCTAssertTrue(mainAction.label.contains("新建草稿"))
        app.buttons["spaces"].firstMatch.tap()
        let personal = app.buttons["space-personal"].firstMatch
        XCTAssertTrue(personal.waitForExistence(timeout: 6))
        personal.tap()
    }

    @MainActor
    func testHallHasFourSubjectFoldersAndSwitchesToTopics() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let main = app.buttons["main-action"].firstMatch
        XCTAssertTrue(main.waitForExistence(timeout: 10))
        let start = main.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))
        let open = app.buttons["archive-open-focused"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        open.tap()
        let gallery = app.descendants(matching: .any)["hall-pocket-gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 8))
        let picker = app.descendants(matching: .any)["hall-pocket-kind"].firstMatch
        let filters = app.descendants(matching: .any)["hall-subject-filter"].firstMatch
        XCTAssertTrue(filters.buttons["全部"].firstMatch.isSelected)
        XCTAssertTrue(app.buttons["pocket-toggle-4"].firstMatch.isHittable)
        let settledGalleryMinY = gallery.frame.minY
        let all = app.buttons["hall-knowledge-list"].firstMatch
        XCTAssertEqual(all.label, "全部学科笔记")
        for subject in 1...4 {
            XCTAssertTrue(gallery.descendants(matching: .any)["note-pocket-\(subject)"].firstMatch.waitForExistence(timeout: 5))
        }
        let english = app.buttons["pocket-toggle-2"].firstMatch
        english.tap()
        XCTAssertTrue(english.label.hasPrefix("收起"))
        let action = app.buttons["hall-subject-module-open"].firstMatch
        XCTAssertTrue(filters.buttons["英语"].firstMatch.isSelected)
        XCTAssertTrue(action.label.contains("刷英语"))
        XCTAssertEqual(gallery.frame.minY, settledGalleryMinY, accuracy: 2)
        action.tap()
        let subject = app.buttons["subject"].firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 6))
        XCTAssertTrue(subject.label.contains("英语"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(english.waitForExistence(timeout: 6))
        XCTAssertTrue(filters.buttons["英语"].firstMatch.isSelected)
        filters.buttons["高数一"].firstMatch.tap()
        XCTAssertTrue(english.label.hasPrefix("展开"))
        XCTAssertTrue(action.label.contains("刷高数一"))
        let math = app.buttons["pocket-toggle-3"].firstMatch
        XCTAssertTrue(math.label.hasPrefix("收起"))
        action.tap()
        XCTAssertTrue(subject.waitForExistence(timeout: 6))
        XCTAssertTrue(subject.label.contains("高等数学"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(math.waitForExistence(timeout: 6))
        XCTAssertTrue(math.label.hasPrefix("收起"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        open.tap()
        XCTAssertTrue(gallery.waitForExistence(timeout: 6))
        XCTAssertTrue(filters.buttons["高数一"].firstMatch.isSelected)
        XCTAssertTrue(math.label.hasPrefix("收起"))
        filters.buttons["全部"].firstMatch.tap()
        picker.buttons["专题"].firstMatch.tap()
        XCTAssertEqual(all.label, "全部学科专题")
        XCTAssertTrue(app.buttons["pocket-toggle-2"].firstMatch.waitForExistence(timeout: 5))
        all.tap()
        let layout = app.buttons["knowledge-layout"].firstMatch
        XCTAssertTrue(layout.waitForExistence(timeout: 5))
        XCTAssertEqual(layout.label, "显示档案袋")
        layout.tap()
        XCTAssertTrue(app.descendants(matching: .any)["note-pocket-4"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testNotePocketExpandLiftOpenAndFilterReset() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 10))
        let pullStart = mainAction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        pullStart.press(forDuration: 0.05, thenDragTo: pullStart.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertTrue(app.descendants(matching: .any)["study-hall"].firstMatch.waitForExistence(timeout: 8))

        // The note action opens content directly. The knowledge toolbar can switch back to folders.
        focusArchiveSlice("archive-notes", expectedTitle: "笔记", in: app)
        openArchiveModule(in: app)
        let shelf = app.descendants(matching: .any)["note-pocket-shelf"].firstMatch
        let layout = app.buttons["knowledge-layout"].firstMatch
        XCTAssertTrue(layout.waitForExistence(timeout: 8))
        XCTAssertEqual(layout.label, "显示档案袋")
        XCTAssertFalse(shelf.exists)
        layout.tap()
        XCTAssertTrue(shelf.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["note-pocket-1"].firstMatch.exists)

        let expand = app.buttons["pocket-toggle-1"].firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        expand.tap()
        let noteButtons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pocket-note-'"))
        XCTAssertTrue(noteButtons.firstMatch.waitForExistence(timeout: 6))
        let topIdx = max(0, noteButtons.count - 1)
        noteButtons.element(boundBy: topIdx).tap()

        let openCard = app.buttons["pocket-open-card"].firstMatch
        XCTAssertTrue(openCard.waitForExistence(timeout: 6))
        openCard.tap()
        XCTAssertTrue(app.descendants(matching: .any)["article-detail-view"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(shelf.waitForExistence(timeout: 6))
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        XCTAssertTrue(expand.label.hasPrefix("收起"))
        XCTAssertFalse(openCard.exists)

        // Search hides pocket shelf cleanly and resets expansion; clearing search restores pocket shelf
        let searchField = app.searchFields.firstMatch
        if !searchField.exists {
            app.swipeDown()
        }
        XCTAssertTrue(searchField.waitForExistence(timeout: 6))
        searchField.tap()
        searchField.typeText("ZZZ_NO_MATCH_999")
        XCTAssertFalse(shelf.waitForExistence(timeout: 1.5))

        let clearButton = searchField.buttons.firstMatch
        if clearButton.exists {
            clearButton.tap()
        }
        XCTAssertTrue(shelf.waitForExistence(timeout: 6))
    }
}
