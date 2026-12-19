import XCTest

final class SLExperienceUITests: XCTestCase {
    @MainActor
    private func open(_ path: String? = nil, fixture: UUID) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SL_EXPERIENCE_UI_FIXTURE"] = fixture.uuidString
        if let path { app.launchEnvironment["SL_CHECK_PATH"] = path }
        app.launch()
        return app
    }

    @MainActor
    @discardableResult
    private func visible(_ app: XCUIApplication, _ id: String,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), "Missing \(id)", file: file, line: line)
        return element
    }

    @MainActor
    func testWidgetLinksOpenOnlyTheirSLDestinations() {
        continueAfterFailure = false
        for (action, destination) in [("remote", "sl-remote-device"), ("note", "note-editor"),
                                      ("focus", "focus-start"), ("library", "tool-remote-desktop")] {
            let app = XCUIApplication()
            let appearance = action == "note" ? "Dark" : "Light"
            app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
                                   "-AppleInterfaceStyle", appearance]
            app.launchEnvironment["SL_EXPERIENCE_UI_FIXTURE"] = UUID().uuidString
            app.launchEnvironment["SL_WIDGET_PROOF"] = "1"
            app.launch()
            let button = visible(app, "widget-" + action)
            XCTAssertTrue(button.isHittable)
            if action == "remote" || action == "note" {
                let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                screenshot.name = "widget-" + appearance
                screenshot.lifetime = .keepAlways
                add(screenshot)
            }
            button.tap()
            visible(app, destination)
            XCTAssertFalse(app.buttons["sl-private-view-toolbar-disconnect"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testNoteUndoDiscardAndReturn() {
        continueAfterFailure = false
        let app = open(fixture: UUID())
        visible(app, "main-action").tap()
        let note = visible(app, "note-editor")
        note.tap()
        note.typeText("SL-123")
        app.buttons["清空"].tap()
        app.buttons["撤销清空"].tap()
        XCTAssertEqual(note.value as? String, "SL-123")
        app.buttons["取消"].firstMatch.tap()
        app.buttons["继续编辑"].firstMatch.tap()
        XCTAssertEqual(note.value as? String, "SL-123")
        visible(app, "save-tool").tap()
        visible(app, "pin-make").tap()
        XCTAssertFalse(app.buttons["pin-graph"].exists)
        visible(app, "return-home").tap()
        visible(app, "resume").tap()
        XCTAssertEqual(visible(app, "note-editor").value as? String, "SL-123")
    }

    @MainActor
    func testSpaceSettingsSearchReturnAndRelaunch() {
        continueAfterFailure = false
        let fixture = UUID()
        var app = open(fixture: fixture)
        visible(app, "pin-make").tap()
        visible(app, "options").tap()
        visible(app, "choose-primary").tap()
        visible(app, "folder-个人与创作").tap()
        visible(app, "tool-/ai-tools").tap()
        visible(app, "done").tap()
        XCTAssertTrue(visible(app, "main-action").label.contains("AI 工坊"))
        visible(app, "library").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("999999")
        visible(app, "clear-search").tap()
        XCTAssertFalse(app.buttons["tool-/practice"].exists)
        visible(app, "folder-个人与创作").tap()
        visible(app, "pin-toggle-/ai-tools").tap()
        visible(app, "done").tap()
        visible(app, "return-home").tap()
        XCTAssertTrue(visible(app, "main-action").label.contains("随手记"))
        app.terminate()
        app = open(fixture: fixture)
        visible(app, "pin-make").tap()
        XCTAssertTrue(visible(app, "main-action").label.contains("AI 工坊"))
        XCTAssertFalse(app.buttons["pin-/ai-tools"].exists)
        visible(app, "library").tap()
        visible(app, "folder-学习").tap()
        visible(app, "tool-/practice")
        XCTAssertFalse(app.buttons["tool-/ai-tools"].exists)
    }

    @MainActor
    func testRemoteTileCanBePlacedAndMovedInChosenSpace() {
        continueAfterFailure = false
        let fixture = UUID()
        var app = open(fixture: fixture)
        XCTAssertFalse(app.buttons["pin-remote-desktop"].exists)
        visible(app, "pin-learn").tap()
        visible(app, "pin-/flashcards").tap()
        visible(app, "close-study").tap()
        XCTAssertTrue(visible(app, "pin-/flashcards").exists)
        visible(app, "library").tap()
        visible(app, "pin-toggle-remote-desktop").tap()
        visible(app, "done").tap()
        XCTAssertTrue(app.buttons["pin-remote-desktop"].waitForExistence(timeout: 8))

        let options = app.buttons["options"]
        XCTAssertTrue(options.isHittable)
        options.press(forDuration: 0.8)
        let edit = visible(app, "sl-home-arrange-pins")
        edit.tap()
        let moving = visible(app, "move-remote-desktop")
        let original = moving.frame
        let from = moving.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.12, thenDragTo: from.withOffset(CGVector(dx: 55, dy: 65)))
        XCTAssertGreaterThan(abs(moving.frame.minY - original.minY), 20)
        visible(app, "finish-edit").tap()
        let saved = visible(app, "pin-remote-desktop").frame
        app.terminate()
        app = open(fixture: fixture)
        let restored = visible(app, "pin-remote-desktop").frame
        XCTAssertEqual(restored.minX, saved.minX, accuracy: 4)
        XCTAssertEqual(restored.minY, saved.minY, accuracy: 4)
        visible(app, "pin-remote-desktop").tap()
        XCTAssertTrue(visible(app, "sl-remote-native-unavailable").exists)
        visible(app, "sl-remote-device").tap()
        visible(app, "sl-remote-device-close").tap()
        visible(app, "sl-remote-native-close").tap()
        let collapsed = visible(app, "pin-remote-desktop").frame
        XCTAssertEqual(collapsed.minX, restored.minX, accuracy: 4)
        XCTAssertEqual(collapsed.minY, restored.minY, accuracy: 4)
    }

    @MainActor
    func testRemovedRemoteTileStaysRemovedAfterRelaunch() {
        continueAfterFailure = false
        let fixture = UUID()
        var app = open(fixture: fixture)
        XCTAssertFalse(app.buttons["pin-remote-desktop"].exists)
        visible(app, "library").tap()
        let control = visible(app, "pin-toggle-remote-desktop")
        control.tap()
        XCTAssertTrue(control.label.contains("从桌面移除"))
        visible(app, "done").tap()
        XCTAssertTrue(visible(app, "pin-remote-desktop").exists)

        visible(app, "library").tap()
        let existing = visible(app, "pin-toggle-remote-desktop")
        XCTAssertTrue(existing.label.contains("从桌面移除"))
        existing.tap()
        visible(app, "done").tap()
        XCTAssertFalse(app.buttons["pin-remote-desktop"].exists)
        app.terminate()
        app = open(fixture: fixture)
        XCTAssertFalse(app.buttons["pin-remote-desktop"].exists)
        XCTAssertTrue(visible(app, "main-action").label.contains("随手记"))
        visible(app, "library").tap()
        XCTAssertTrue(visible(app, "tool-remote-desktop").exists)
        XCTAssertTrue(visible(app, "pin-toggle-remote-desktop").label.contains("放到桌面"))
    }

    @MainActor
    func testUnifiedRemoteEntryPreviewsBeforeAnyExplicitConnection() {
        continueAfterFailure = false
        let app = open(fixture: UUID())
        visible(app, "library").tap()
        let remote = app.buttons["tool-remote-desktop"].firstMatch
        XCTAssertTrue(remote.waitForExistence(timeout: 8))
        XCTAssertTrue(remote.isHittable)
        XCTAssertFalse(app.buttons["tool-remote-desktop-preview"].exists)
        remote.tap()
        XCTAssertTrue(app.navigationBars["远程电脑"].waitForExistence(timeout: 8))
        let status = visible(app, "sl-remote-native-unavailable")
        XCTAssertTrue(status.label.contains("尚未核对电脑"))
        XCTAssertFalse(app.buttons["sl-private-view-connect"].exists)
        XCTAssertFalse(app.buttons["sl-remote-preview-connect"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["sl-remote-preview-canvas"].exists)
        XCTAssertEqual(app.state, .runningForeground)

        let example = app.buttons["sl-remote-native-example"].firstMatch
        XCTAssertTrue(example.isHittable)
        example.tap()
        XCTAssertTrue(app.navigationBars["缩放示例"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["离线示例"].exists)
        XCTAssertTrue(app.staticTexts["这是离线示例。查看预览不会连接你的电脑。"].exists)
        let canvas = visible(app, "sl-remote-preview-canvas")
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["sl-remote-preview-plus"].tap()
        XCTAssertEqual(canvas.value as? String, "130%")
        app.buttons["sl-remote-preview-fit"].tap()
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["sl-remote-preview-close"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["sl-remote-native-close"].tap()
        XCTAssertFalse(app.navigationBars["远程电脑"].exists)
    }

    @MainActor
    func testPrivateRemoteInvalidPairDoesNotSaveOrEnableConnection() {
        continueAfterFailure = false
        let fixture = UUID()
        var app = open(fixture: fixture)
        visible(app, "library").tap()
        visible(app, "tool-remote-desktop").tap()
        visible(app, "sl-private-view-pair").tap()
        let data = visible(app, "sl-private-view-pair-text")
        data.tap()
        data.typeText("{}")
        let code = visible(app, "sl-private-view-pair-code")
        code.tap()
        code.typeText("123456abcdef")
        visible(app, "sl-private-view-save").tap()
        let message = visible(app, "sl-private-view-message")
        XCTAssertTrue(message.label.contains("没有保存"))
        XCTAssertFalse(app.buttons["sl-private-view-connect"].exists)
        visible(app, "sl-private-view-cancel").tap()
        XCTAssertTrue(visible(app, "sl-remote-native-unavailable").label.contains("尚未核对"))
        app.terminate()
        app = open(fixture: fixture)
        visible(app, "library").tap()
        visible(app, "tool-remote-desktop").tap()
        XCTAssertTrue(visible(app, "sl-remote-native-unavailable").label.contains("尚未核对"))
        XCTAssertFalse(app.buttons["sl-private-view-connect"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["sl-private-view-image"].exists)
    }

    @MainActor
    func testPrivateRemoteLiveLayoutExpandsRestoresAndDisconnects() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SL_EXPERIENCE_UI_FIXTURE"] = UUID().uuidString
        app.launchEnvironment["SL_PRIVATE_REMOTE_CANVAS_FIXTURE"] = "1"
        app.launch()
        visible(app, "library").tap()
        visible(app, "tool-remote-desktop").tap()
        visible(app, "sl-private-view-canvas-fixture").tap()
        let canvas = visible(app, "sl-private-view-image")
        XCTAssertFalse(app.buttons["sl-remote-device"].exists)
        let normalFrame = canvas.frame
        XCTAssertGreaterThan(normalFrame.height, 160)
        XCTAssertEqual(canvas.value as? String, "100%")
        let control = visible(app, "sl-private-view-control-toggle")
        let right = visible(app, "sl-private-view-right")
        right.tap()
        XCTAssertTrue(right.isSelected)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let released = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == false"), object: right)
        XCTAssertEqual(XCTWaiter.wait(for: [released], timeout: 3), .completed)
        visible(app, "sl-private-view-wheel").tap()
        XCTAssertTrue(app.buttons["向上滚动"].isHittable)
        control.tap()
        XCTAssertFalse(right.exists)
        XCTAssertFalse(app.buttons["sl-private-view-keyboard"].exists)
        XCTAssertFalse(app.buttons["向上滚动"].exists)
        let plus = app.buttons["sl-private-view-plus"]
        XCTAssertFalse(plus.exists)
        visible(app, "sl-private-view-zoom").tap()
        if !plus.isHittable { app.swipeUp() }
        XCTAssertTrue(plus.isHittable)
        plus.tap()
        XCTAssertEqual(canvas.value as? String, "130%")

        let expand = app.buttons["sl-private-view-large"]
        XCTAssertTrue(expand.isHittable)
        expand.tap()
        XCTAssertTrue(app.navigationBars["大画面"].waitForExistence(timeout: 8))
        XCTAssertGreaterThan(canvas.frame.height, normalFrame.height + 50)
        XCTAssertGreaterThan(canvas.frame.width, normalFrame.width + 20)
        XCTAssertTrue(app.buttons["sl-private-view-toolbar-disconnect"].isHittable)
        expand.tap()
        XCTAssertTrue(app.navigationBars["远程电脑"].waitForExistence(timeout: 8))
        XCTAssertEqual(canvas.frame.height, normalFrame.height, accuracy: 3)
        XCTAssertEqual(canvas.value as? String, "130%")

        control.tap()
        visible(app, "sl-private-view-keyboard").tap()
        let input = visible(app, "sl-private-view-input")
        input.tap()
        input.typeText("SL")
        checkRemoteInput(app, input, name: "remote-portrait")
        app.buttons["sl-private-view-copy"].tap()
        app.buttons["sl-private-view-paste"].tap()
        XCTAssertEqual(input.value as? String, "SL")
        visible(app, "sl-private-view-hide-keyboard").tap()
        visible(app, "sl-private-view-keyboard").tap()
        XCTAssertEqual(input.value as? String, "SL")
        visible(app, "sl-private-view-hide-keyboard").tap()
        visible(app, "sl-private-view-landscape").tap()
        let exit = app.buttons["sl-private-view-exit-fullscreen"]
        XCTAssertTrue(exit.waitForExistence(timeout: 6))
        let horizontal = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [horizontal], timeout: 6), .completed)
        visible(app, "sl-private-view-keyboard").tap()
        let landscapeInput = visible(app, "sl-private-view-input")
        landscapeInput.tap()
        landscapeInput.typeText("27")
        checkRemoteInput(app, landscapeInput, name: "remote-landscape")
        XCTAssertEqual(landscapeInput.value as? String, "SL27")
        visible(app, "sl-private-view-hide-keyboard").tap()
        exit.tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 6))
        XCTAssertEqual(canvas.value as? String, "130%")

        expand.tap()
        app.buttons["sl-private-view-toolbar-disconnect"].tap()
        XCTAssertTrue(visible(app, "sl-remote-native-unavailable").label.contains("尚未核对"))
        XCTAssertFalse(canvas.exists)
        XCTAssertFalse(expand.exists)

        visible(app, "sl-private-view-canvas-fixture").tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["sl-private-view-toolbar-disconnect"].exists)
    }

    @MainActor
    private func checkRemoteInput(_ app: XCUIApplication, _ input: XCUIElement, name: String) {
        XCTAssertTrue(input.isHittable)
        XCTAssertFalse(app.buttons["sl-private-view-wheel"].exists)
        XCTAssertFalse(app.buttons["退格"].exists)
        var previous = input.frame
        for id in ["copy", "paste", "run", "hide-keyboard"] {
            let button = app.buttons["sl-private-view-" + id]
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.minX, previous.maxX - 1)
            XCTAssertEqual(button.frame.midY, input.frame.midY, accuracy: 2)
            previous = button.frame
        }
        if app.keyboards.firstMatch.exists {
            XCTAssertLessThanOrEqual(input.frame.maxY, app.keyboards.firstMatch.frame.minY + 1)
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testUnifiedRemoteLargeCanvasExpandsAndRestoresViewport() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = open(fixture: UUID())
        visible(app, "library").tap()
        visible(app, "tool-remote-desktop").tap()
        XCTAssertTrue(app.navigationBars["远程电脑"].waitForExistence(timeout: 8))
        app.buttons["sl-remote-native-example"].tap()
        XCTAssertTrue(app.navigationBars["缩放示例"].waitForExistence(timeout: 8))
        let canvas = visible(app, "sl-remote-preview-canvas")
        let normalFrame = canvas.frame
        XCTAssertGreaterThan(normalFrame.height, 100)
        app.buttons["sl-remote-preview-plus"].tap()
        XCTAssertEqual(canvas.value as? String, "130%")

        let mode = app.buttons["sl-remote-preview-large"]
        XCTAssertTrue(mode.isHittable)
        mode.tap()
        let expandedCanvas = visible(app, "sl-remote-preview-canvas")
        XCTAssertGreaterThan(expandedCanvas.frame.height, normalFrame.height + 60)
        XCTAssertGreaterThanOrEqual(expandedCanvas.frame.width, normalFrame.width)
        XCTAssertTrue(app.staticTexts["离线示例"].exists)
        XCTAssertTrue(app.buttons["sl-remote-preview-fit"].exists)
        XCTAssertFalse(app.buttons["sl-remote-preview-connect"].exists)
        app.buttons["sl-remote-preview-fit"].tap()
        XCTAssertEqual(expandedCanvas.value as? String, "100%")
        XCTAssertEqual(mode.label, "退出大画面")

        mode.tap()
        let restored = visible(app, "sl-remote-preview-canvas")
        XCTAssertEqual(restored.frame.height, normalFrame.height, accuracy: 3)
        XCTAssertEqual(restored.frame.width, normalFrame.width, accuracy: 3)
        XCTAssertEqual(restored.value as? String, "130%")
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testAllStudyPagesHaveLiveLayoutEntry() {
        let fixture = UUID()
        let paths = ["/", "/practice", "/flashcards", "/mock-exam", "/history",
                     "/wrong-book", "/knowledge", "/plan", "/policy", "/it-lab",
                     "/ai-tools", "/import-export", "/settings"]
        for path in paths {
            let app = open(path, fixture: fixture)
            visible(app, "page-layout-start").tap()
            visible(app, "layout-select-main")
            visible(app, "layout-select-context")
            visible(app, "layout-select-actions")
            visible(app, "page-layout-cancel").tap()
            XCTAssertFalse(app.descendants(matching: .any)["layout-select-main"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testLibraryDragSizeUndoRelaunchAndPageIsolation() {
        let fixture = UUID()
        var app = open(fixture: fixture)
        visible(app, "options").tap()
        visible(app, "home-layout-start").tap()
        visible(app, "page-layout-cancel").tap()
        visible(app, "library").tap()
        visible(app, "page-layout-start").tap()
        let action = visible(app, "layout-select-actions")
        let center = action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.12, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -80)))
        XCTAssertLessThan(visible(app, "layout-select-actions").frame.minY,
                          visible(app, "layout-select-main").frame.minY)
        visible(app, "layout-size").tap()
        app.buttons["适中"].tap()
        visible(app, "page-layout-save").tap()
        app.terminate()
        app = open(fixture: fixture)
        visible(app, "library").tap()
        visible(app, "page-layout-start").tap()
        XCTAssertLessThan(visible(app, "layout-select-actions").frame.minY,
                          visible(app, "layout-select-main").frame.minY)
        visible(app, "layout-select-actions").tap()
        visible(app, "layout-move-up").tap()
        visible(app, "layout-undo").tap()
        XCTAssertGreaterThan(visible(app, "layout-select-actions").frame.minY,
                             visible(app, "layout-select-context").frame.minY)
        visible(app, "page-layout-cancel").tap()
        app.terminate()

        app = open("/knowledge", fixture: fixture)
        visible(app, "page-layout-start").tap()
        XCTAssertGreaterThan(visible(app, "layout-select-actions").frame.minY,
                             visible(app, "layout-select-main").frame.minY)
        visible(app, "page-layout-cancel").tap()
    }

    @MainActor
    func testBusinessSaveAndTextFocusAreBlockedOnlyWhileComposing() {
        let fixture = UUID()
        let app = open(fixture: fixture)
        visible(app, "library").tap()
        visible(app, "tool-new").tap()
        let editor = app.textViews["note-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        editor.tap()
        editor.typeText("SL-layout-uncommitted")
        let businessSave = app.buttons["save-tool"].firstMatch
        XCTAssertTrue(businessSave.waitForExistence(timeout: 8))
        XCTAssertTrue(businessSave.isEnabled)
        let hadSoftwareKeyboard = app.keyboards.firstMatch.exists
        visible(app, "page-layout-start").tap()
        visible(app, "page-layout-cancel")
        let noSave = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                object: businessSave)
        XCTAssertEqual(XCTWaiter.wait(for: [noSave], timeout: 8), .completed,
                       "Editing layout must remove the real save command")
        if hadSoftwareKeyboard {
            let keyboardGone = NSPredicate(format: "exists == false")
            expectation(for: keyboardGone, evaluatedWith: app.keyboards.firstMatch)
            waitForExpectations(timeout: 5)
        }
        visible(app, "page-layout-cancel").tap()
        XCTAssertTrue(businessSave.waitForExistence(timeout: 8))
        XCTAssertTrue(businessSave.isEnabled)
        XCTAssertTrue((editor.value as? String)?.contains("SL-layout-uncommitted") == true)
        businessSave.tap()
        XCTAssertTrue(visible(app, "resume").exists)
    }

    @MainActor
    func testFocusPersistsInAppAndCanStopEvenWithoutLiveActivityAppearance() {
        let fixture = UUID()
        var app = open("/plan", fixture: fixture)
        visible(app, "focus-start").tap()
        visible(app, "focus-countdown")
        app.terminate()
        app = open("/plan", fixture: fixture)
        visible(app, "focus-countdown")
        visible(app, "focus-stop").tap()
        visible(app, "focus-start")
        XCTAssertFalse(app.descendants(matching: .any)["focus-countdown"].exists)
    }
}
