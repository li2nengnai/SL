import XCTest

final class SLUITests: XCTestCase {
    @MainActor
    func testStudioRotation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let device = XCUIDevice.shared
        defer {
            app.terminate()
            device.orientation = .portrait
        }
        device.orientation = .portrait
        app.launchEnvironment["SL_CHECK_REMOTE_DEMO"] = "workbench"
        app.launch()
        let stage = app.descendants(matching: .any)["studio-stage"].firstMatch
        let draft = app.descendants(matching: .any)["remote-draft"].firstMatch
        XCTAssertTrue(stage.waitForExistence(timeout: 12))
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(draft.frame.minY, stage.frame.maxY)
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.35)).tap()
        let board = app.navigationBars["Muse 任务看板"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        app.buttons["完成"].tap()

        device.orientation = .landscapeLeft
        XCTAssertGreaterThan(draft.frame.minX, stage.frame.maxX)
        XCTAssertEqual(stage.frame.width, stage.frame.height * 16 / 9, accuracy: 2)
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.35)).tap()
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(board.frame.minX, stage.frame.maxX)
        for (x, name) in [(0.38, "Codex"), (0.65, "DSH"), (0.50, "反重力")] {
            stage.coordinate(withNormalizedOffset: CGVector(dx: CGFloat(x), dy: 0.48)).tap()
            let terminal = app.staticTexts["\(name) · 实时终端"]
            XCTAssertTrue(terminal.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(terminal.frame.minX, stage.frame.maxX)
        }

        device.orientation = .landscapeRight
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        let before = stage.frame
        XCTAssertGreaterThan(draft.frame.minX, before.maxX)
        draft.tap()
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 3) {
            XCTAssertLessThanOrEqual(draft.frame.maxY, keyboard.frame.minY)
            XCTAssertEqual(stage.frame.midY, before.midY, accuracy: 2)
            XCTAssertEqual(stage.frame.height, before.height, accuracy: 2)
        }
    }

    @MainActor
    func testDraftReview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SL_CHECK_REMOTE_DEMO"] = "review"
        app.launch()
        let edit = app.buttons["继续编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["确认发送并回车"].exists)
        edit.tap()
        let draft = app.descendants(matching: .any)["remote-draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "请整理本轮测试结果，标出还需要我确认的项目。")
        app.buttons["review-draft"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        app.terminate()
    }

    @MainActor
    func testSpaceAndStudy() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        func tap(_ key: String) {
            let target = app.descendants(matching:.any)[key].firstMatch
            XCTAssertTrue(target.waitForExistence(timeout:12), "Missing control: \(key)")
            target.tap()
        }
        tap("pin-learn")
        tap("main-action")
        tap("answer-A")
        tap("submit")
        XCTAssertTrue(app.staticTexts["正确"].firstMatch.waitForExistence(timeout:8))
        tap("close-study")
        tap("pin-/flashcards")
        tap("reveal")
        tap("rate-3")
        tap("close-study")
        tap("pin-/mock-exam")
        tap("begin-exam")
        XCTAssertTrue(app.staticTexts["答题卡"].firstMatch.waitForExistence(timeout:10))
        tap("close-study")
        app.terminate()
        app.launch()
        tap("pin-/history")
        XCTAssertTrue(app.staticTexts["正确"].firstMatch.waitForExistence(timeout:10))
        tap("close-study")
        let cardButton = app.buttons["pin-/flashcards"].firstMatch
        XCTAssertTrue(cardButton.waitForExistence(timeout:10))
        let initialY = cardButton.frame.midY
        tap("options")
        tap("arrange")
        let tile = app.descendants(matching:.any)["move-/flashcards"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout:10))
        let cardX = tile.frame.midX
        let middle = tile.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        middle.press(forDuration:0.35,thenDragTo:middle.withOffset(CGVector(dx:180,dy:0)))
        XCTAssertEqual(tile.frame.midX, cardX, accuracy: 10)
        middle.press(forDuration:0.35,thenDragTo:middle.withOffset(CGVector(dx:15,dy:180)))
        tap("finish-edit")
        app.terminate()
        app.launch()
        let moved = app.buttons["pin-/flashcards"].firstMatch
        XCTAssertTrue(moved.waitForExistence(timeout:10))
        XCTAssertEqual(moved.frame.midY - initialY, 180, accuracy: 10)
        tap("library")
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("SL")
        tap("清除搜索")
        tap("tool-new")
        let editor = app.textViews["note-editor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout:8))
        editor.tap()
        editor.typeText("SL 15")
        XCUIDevice.shared.system.open(URL(string: "sl://remote")!)
        XCTAssertTrue(editor.exists)
        XCTAssertEqual(editor.value as? String, "SL 15")
        tap("save-tool")
        XCTAssertTrue(app.buttons["配对电脑"].firstMatch.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.descendants(matching:.any)["resume"].firstMatch.waitForExistence(timeout:8))
    }
}
