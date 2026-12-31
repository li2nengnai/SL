import XCTest

final class SLUITests: XCTestCase {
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
        XCTAssertTrue(app.descendants(matching: .any)["pocket-practice"].firstMatch.exists)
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

        XCTAssertTrue(app.descendants(matching: .any)["pocket-practice"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["pocket-memory"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["pocket-lab"].firstMatch.exists)

        // Quick 44x44 action button on lab pocket goes straight to GraphLab
        let quickGraph = app.buttons["pocket-quick-graph"].firstMatch
        if !quickGraph.isHittable { app.swipeUp() }
        XCTAssertTrue(quickGraph.waitForExistence(timeout: 6))
        quickGraph.tap()
        XCTAssertTrue(app.descendants(matching: .any)["graph-canvas"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Overflow menu ("study-more") exposes the remaining 7 routes
        let more = app.buttons["study-more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        more.tap()
        XCTAssertTrue(app.buttons["学习记录"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["学习偏好"].firstMatch.exists)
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

        // Pull out exposed card > 36pt from default-expanded pocket 01 to enter Practice
        let practiceCard = app.descendants(matching: .any)["pocket-card-/practice"].firstMatch
        XCTAssertTrue(practiceCard.waitForExistence(timeout: 8))
        let cardOrigin = practiceCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        cardOrigin.press(forDuration: 0.05, thenDragTo: cardOrigin.withOffset(CGVector(dx: 0, dy: -70)))
        XCTAssertTrue(app.buttons["subject"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Expand pocket 02 -> enter Knowledge -> switch to 2D Knowledge Map
        let memoryPocket = app.descendants(matching: .any)["pocket-memory"].firstMatch
        XCTAssertTrue(memoryPocket.waitForExistence(timeout: 8))
        memoryPocket.tap()
        let knowledgeCard = app.descendants(matching: .any)["pocket-card-/knowledge"].firstMatch
        XCTAssertTrue(knowledgeCard.waitForExistence(timeout: 6))
        knowledgeCard.tap()
        let mapTab = app.buttons["图谱"].firstMatch
        XCTAssertTrue(mapTab.waitForExistence(timeout: 8))
        mapTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["knowledge-map"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Expand pocket 03 -> enter BinaryLab -> test -128 preset
        let labPocket = app.descendants(matching: .any)["pocket-lab"].firstMatch
        if !labPocket.isHittable { app.swipeUp() }
        labPocket.tap()
        let itCard = app.descendants(matching: .any)["pocket-card-/it-lab"].firstMatch
        XCTAssertTrue(itCard.waitForExistence(timeout: 6))
        itCard.tap()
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
        let mainAction = app.buttons["main-action"].firstMatch
        XCTAssertTrue(mainAction.waitForExistence(timeout: 8))
        XCTAssertTrue(mainAction.label.contains("刷题"))
    }
}
