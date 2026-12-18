import XCTest

final class SLBridgePairImportUITests: XCTestCase {
    @MainActor
    func testManualPasteShowsErrorsWithoutSavingOrOpeningNetwork() {
        continueAfterFailure = false
        // A fresh simulator installation only; this does not reset anybody's saved Bridge pairing.
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let options = app.buttons["options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        let entry = app.descendants(matching: .any)["sl-bridge-settings"].firstMatch
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        XCTAssertTrue(app.navigationBars["电脑更新"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["sl-bridge-pair"].exists)
        XCTAssertFalse(app.buttons["sl-bridge-update"].exists)
        let paste = app.buttons["sl-bridge-paste"]
        XCTAssertTrue(paste.isHittable)
        paste.tap()
        let editor = app.textViews["sl-bridge-paste-editor"]
        let validate = app.buttons["sl-bridge-validate-paste"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        XCTAssertTrue(validate.isHittable)
        validate.tap()
        let error = app.staticTexts["sl-bridge-sheet-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("没有配对资料"))
        editor.tap()
        editor.typeText("not a pairing JSON")
        for _ in 0..<3 where !validate.isHittable { app.swipeUp() }
        XCTAssertTrue(validate.isHittable)
        validate.tap()
        XCTAssertTrue(error.label.contains("不是 Windows 生成"))
        XCTAssertFalse(app.buttons["sl-bridge-confirm"].exists)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(app.buttons["sl-bridge-pair"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sl-bridge-update"].exists)
    }

    @MainActor
    func testCanonicalManualInputStillRequiresIndependentCode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let options = app.buttons["options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        let entry = app.descendants(matching: .any)["sl-bridge-settings"].firstMatch
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        XCTAssertTrue(app.navigationBars["电脑更新"].waitForExistence(timeout: 8))
        app.buttons["sl-bridge-paste"].tap()
        let editor = app.textViews["sl-bridge-paste-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        // Generated solely for this test. Public certificate only; no production device, endpoint, or imported account.
        let cert = "MIIBpDCCAUmgAwIBAgIUCQzqd81SWBzmvKuQ1ncsjp7GfS0wCgYIKoZIzj0EAwIwJjEkMCIGA1UEAwwbU0wgVUkgdGVzdCBjZXJ0aWZpY2F0ZSBvbmx5MCAXDTI2MTIxODEzNDIzOVoYDzIxMjYxMTI0MTM0MjM5WjAmMSQwIgYDVQQDDBtTTCBVSSB0ZXN0IGNlcnRpZmljYXRlIG9ubHkwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATGxBwPxr1ZiAJxZOT5LT2TKLXVvltCUMVXWdGlaKOFuML+460bOvDqtBe3l0/mL+uH4A4ZYWn5Wstj6ZF7qs2Go1MwUTAdBgNVHQ4EFgQUZ8d6GfBD7lN89RYbmToXuSb8V50wHwYDVR0jBBgwFoAUZ8d6GfBD7lN89RYbmToXuSb8V50wDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAgNJADBGAiEA1n71IeHVDAmw+rpHJhE+bbkexk6c8dljIcz9ScCiaAQCIQCnmESH4dpNMEQDNlHfPcAxC7TSsD9IqImBV2sllfLLqQ=="
        let source = #"{"host":"100.64.0.5","leafSHA256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","port":18754,"rootDER":"\#(cert)","signingKey":"AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=","version":1}"#
        editor.tap()
        editor.typeText(source)
        let validate = app.buttons["sl-bridge-validate-paste"]
        for _ in 0..<3 where !validate.isHittable { app.swipeUp() }
        XCTAssertTrue(validate.isHittable)
        validate.tap()
        let code = app.textFields["sl-bridge-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        XCTAssertEqual(code.value as? String ?? "", code.placeholderValue ?? "")
        XCTAssertFalse(app.buttons["sl-bridge-update"].exists)
        code.tap()
        code.typeText("ffffffffffff")
        let confirm = app.buttons["sl-bridge-confirm"]
        for _ in 0..<3 where !confirm.isHittable { app.swipeUp() }
        confirm.tap()
        let error = app.staticTexts["sl-bridge-sheet-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("核对码不符"))
        XCTAssertFalse(app.buttons["sl-bridge-update"].exists)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(app.buttons["sl-bridge-pair"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sl-bridge-update"].exists)
    }
}
