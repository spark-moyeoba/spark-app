import XCTest

final class MoyeobaUITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  @MainActor
  func testStandardFixtureShowsFourTabsAndProfile() {
    let app = launch(scenario: "standard")

    XCTAssertTrue(app.navigationBars["홈"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.staticTexts["프로젝트 킥오프"].waitForExistence(timeout: 5)
    )

    let scheduleTab = app.tabBars.buttons["일정"]
    XCTAssertTrue(scheduleTab.exists)
    scheduleTab.tap()
    XCTAssertTrue(app.navigationBars["일정"].waitForExistence(timeout: 5))
    XCTAssertTrue(scheduleTab.isSelected)
    XCTAssertTrue(app.staticTexts["자료구조"].waitForExistence(timeout: 5))

    let eventsTab = app.tabBars.buttons["모임"]
    XCTAssertTrue(eventsTab.exists)
    eventsTab.tap()
    XCTAssertTrue(app.navigationBars["모임"].waitForExistence(timeout: 5))
    XCTAssertTrue(eventsTab.isSelected)
    XCTAssertTrue(
      app.staticTexts["프로젝트 킥오프"].waitForExistence(timeout: 5)
    )

    let profileTab = app.tabBars.buttons["내 정보"]
    XCTAssertTrue(profileTab.exists)
    profileTab.tap()
    XCTAssertTrue(
      app.navigationBars["내 정보"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(profileTab.isSelected)
    XCTAssertTrue(app.staticTexts["김민서"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.staticTexts["minseo@moyeoba.invalid"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)["profile.verified"]
        .waitForExistence(timeout: 5)
    )

    let homeTab = app.tabBars.buttons["홈"]
    homeTab.tap()
    XCTAssertTrue(app.navigationBars["홈"].waitForExistence(timeout: 5))
    XCTAssertTrue(homeTab.isSelected)
    XCTAssertTrue(
      app.staticTexts["프로젝트 킥오프"].waitForExistence(timeout: 5)
    )
  }

  @MainActor
  func testEmptyFixtureShowsRealEmptyStates() {
    let app = launch(scenario: "empty")

    XCTAssertTrue(
      app.descendants(matching: .any)["home.empty"]
        .waitForExistence(timeout: 5)
    )

    app.tabBars.buttons["일정"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.empty"]
        .waitForExistence(timeout: 5)
    )

    app.tabBars.buttons["모임"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["events.empty"]
        .waitForExistence(timeout: 5)
    )

    app.tabBars.buttons["내 정보"].tap()
    XCTAssertTrue(app.staticTexts["김민서"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.descendants(matching: .any)["profile.verified"]
        .waitForExistence(timeout: 5)
    )
  }

  @MainActor
  private func launch(scenario: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-testing"]
    app.launchEnvironment["MOYEOBA_SCENARIO"] = scenario
    app.launch()

    XCTAssertTrue(
      app.wait(for: .runningForeground, timeout: 5)
    )
    return app
  }
}
