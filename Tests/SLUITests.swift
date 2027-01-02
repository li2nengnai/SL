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
        slice.tap()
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
    func testStudyHallThreePocketsQuickButtonsAndOverflow() throws {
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
        XCTAssertTrue(app.descendants(matching: .any)["hall-pocket-gallery"].firstMatch.exists)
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
        XCTAssertTrue(app.buttons["hall-subject-module-open"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["archive-open-focused"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["graph-canvas"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()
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

        // 1. Default focus is 04 刷题 -> tapping focal slice enters close-up Inspect State (`archive-inspect` + `archive-open`)
        app.buttons["archive-practice"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["archive-inspect"].firstMatch.waitForExistence(timeout: 5))
        let openInspect = app.buttons["archive-open"].firstMatch
        XCTAssertTrue(openInspect.waitForExistence(timeout: 5))
        openInspect.tap()
        XCTAssertTrue(app.buttons["subject"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 2. Neighbor slice 02 知识图谱 -> tap once to focus, tap again for `archive-inspect`, enter -> direct /knowledge/map tab 2
        app.buttons["archive-map"].firstMatch.tap()
        app.buttons["archive-map"].firstMatch.tap()
        XCTAssertTrue(app.buttons["archive-open"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["archive-open"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["knowledge-map"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 3. Slice 08 信息演练 (/it-lab) -> wait until settled -> BinaryLab -128 two's complement boundary verification
        focusArchiveSlice("archive-it", expectedTitle: "信息演练", in: app)
        app.buttons["archive-open-focused"].firstMatch.tap()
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
        for sliceID in ["archive-notes", "archive-it", "archive-map", "archive-exam", "archive-cards"] {
            app.buttons[sliceID].firstMatch.tap()
        }
        focusArchiveSlice("archive-math", expectedTitle: "函数实验室", in: app)
        app.buttons["archive-open-focused"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["graph-canvas"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let focusLabel = app.descendants(matching: .any)["archive-focus-label"].firstMatch
        XCTAssertTrue(focusLabel.waitForExistence(timeout: 6))
        XCTAssertTrue(focusLabel.label.contains("函数实验室"))

        // R4: Close-up inspect does not squeeze detail card out of bounds; close button returns to browse cleanly
        let stageBefore = app.descendants(matching: .any)["glass-archive"].firstMatch.frame
        app.buttons["archive-math"].firstMatch.tap()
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
        app.buttons["archive-open-focused"].firstMatch.tap()
        let mistakesView = app.descendants(matching: .any)["mistakes-view"].firstMatch
        XCTAssertTrue(mistakesView.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(mistakesView.frame.width, 320)
        XCTAssertTrue(app.staticTexts["还没有错题"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 2. Bookmark 1 question in Practice so Mistakes has 1 item
        focusArchiveSlice("archive-practice", expectedTitle: "刷题", in: app)
        app.buttons["archive-open-focused"].firstMatch.tap()
        let bookmarkButton = app.buttons["标记到错题本"].firstMatch
        XCTAssertTrue(bookmarkButton.waitForExistence(timeout: 8))
        bookmarkButton.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 3. Re-open Mistakes -> search unmatched keyword -> "没有匹配的错题" -> clear search -> restores item
        focusArchiveSlice("archive-mistakes", expectedTitle: "错题本", in: app)
        app.buttons["archive-open-focused"].firstMatch.tap()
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

        // Cleanup bookmark so sandbox errors stay clean for subsequent runs
        retryAllButton.tap()
        if app.buttons["标记到错题本"].firstMatch.waitForExistence(timeout: 6) {
            app.buttons["标记到错题本"].firstMatch.tap()
        }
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
        XCTAssertFalse(app.textViews["note-editor"].firstMatch.exists)

        // Persistent space switch inside Universal Panel -> Make space default action is "新建草稿"
        let makeChip = app.buttons["universal-space-make"].firstMatch
        XCTAssertTrue(makeChip.waitForExistence(timeout: 4))
        makeChip.tap()
        XCTAssertTrue(app.buttons["spaces"].firstMatch.label.contains("创作"))
        XCTAssertTrue(mainAction.label.contains("新建草稿"))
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
        let gallery = app.descendants(matching: .any)["hall-pocket-gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 8))
        let initialGalleryMinY = gallery.frame.minY
        let picker = app.segmentedControls["hall-pocket-kind"].firstMatch
        let ruler = app.descendants(matching: .any)["archive-ruler"].firstMatch
        let finger = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        let end = finger.withOffset(CGVector(dx: 0, dy: -320))
        finger.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        XCTAssertTrue(picker.isHittable)
        XCTAssertTrue(app.buttons["pocket-toggle-4"].firstMatch.isHittable)
        let settledGalleryMinY = gallery.frame.minY
        XCTAssertLessThan(settledGalleryMinY, initialGalleryMinY - 120)
        let all = app.buttons["hall-knowledge-list"].firstMatch
        XCTAssertEqual(all.label, "全部学科笔记")
        for subject in 1...4 {
            XCTAssertTrue(gallery.descendants(matching: .any)["note-pocket-\(subject)"].firstMatch.waitForExistence(timeout: 5))
        }
        let english = app.buttons["pocket-toggle-2"].firstMatch
        english.tap()
        XCTAssertTrue(english.label.hasPrefix("收起"))
        XCTAssertTrue(app.buttons["hall-subject-module-open"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(gallery.frame.minY, settledGalleryMinY, accuracy: 16)
        english.tap()
        XCTAssertTrue(english.label.hasPrefix("展开"))
        picker.buttons["专题"].tap()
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

        // Open 01 笔记 -> Knowledge tab 0 hosts Reference B frosted pockets
        focusArchiveSlice("archive-notes", expectedTitle: "笔记", in: app)
        app.buttons["archive-open-focused"].firstMatch.tap()

        let shelf = app.descendants(matching: .any)["note-pocket-shelf"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 8))
        let pocket1 = app.descendants(matching: .any)["note-pocket-1"].firstMatch
        XCTAssertTrue(pocket1.waitForExistence(timeout: 6))

        let layout = app.buttons["knowledge-layout"].firstMatch
        XCTAssertTrue(layout.waitForExistence(timeout: 5))
        layout.tap()
        XCTAssertFalse(shelf.waitForExistence(timeout: 1))
        layout.tap()
        XCTAssertTrue(shelf.waitForExistence(timeout: 5))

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
