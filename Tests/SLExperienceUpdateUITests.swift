import XCTest

final class SLExperienceUpdateUITests: XCTestCase {
    @MainActor
    func testExperienceUpdatesNativeRoute() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let options = app.descendants(matching: .any)["options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        let route = app.descendants(matching: .any)["experience-updates"].firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 12))
        route.tap()
        XCTAssertTrue(app.navigationBars["体验更新"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any)["experience-import"].firstMatch.waitForExistence(timeout: 8))
    }
}
