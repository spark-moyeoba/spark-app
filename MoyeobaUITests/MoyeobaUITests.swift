import XCTest

final class MoyeobaUITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  @MainActor
  func testStandardFixtureShowsFourTabsAndProfile() {
    let app = launch(scenario: "standard")

    XCTAssertTrue(app.navigationBars["홈"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["2026년 3월"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.descendants(matching: .any)["home.empty"]
        .waitForExistence(timeout: 5)
    )
    let eventDateButton = app.buttons["home.date.2026-03-03"]
    XCTAssertTrue(eventDateButton.waitForExistence(timeout: 5))
    eventDateButton.tap()
    XCTAssertTrue(eventDateButton.isSelected)

    let homeEvent = app.descendants(matching: .any)[
      "home.event.00000000-0000-4000-8000-000000000030"
    ]
    XCTAssertTrue(homeEvent.waitForExistence(timeout: 5))
    homeEvent.tap()
    XCTAssertTrue(
      app.navigationBars["모임 상세"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)[
        "event.detail.00000000-0000-4000-8000-000000000030"
      ].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.staticTexts["프로젝트 킥오프"].waitForExistence(timeout: 5)
    )
    let attendance = app.descendants(matching: .any)[
      "event.detail.attendance"
    ]
    XCTAssertTrue(attendance.waitForExistence(timeout: 5))
    XCTAssertEqual(attendance.label, "내 참석 상태")
    XCTAssertEqual(attendance.value as? String, "참석")
    let creator = app.descendants(matching: .any)["event.detail.creator"]
    XCTAssertTrue(creator.waitForExistence(timeout: 5))
    XCTAssertEqual(creator.label, "주최자")
    XCTAssertEqual(creator.value as? String, "김민서")
    let owned = app.descendants(matching: .any)["event.detail.owned"]
    XCTAssertTrue(owned.waitForExistence(timeout: 5))
    XCTAssertEqual(owned.label, "내가 만든 모임")
    app.navigationBars["모임 상세"].buttons["홈"].tap()

    let scheduleTab = app.tabBars.buttons["일정"]
    XCTAssertTrue(scheduleTab.exists)
    scheduleTab.tap()
    XCTAssertTrue(app.navigationBars["일정"].waitForExistence(timeout: 5))
    XCTAssertTrue(scheduleTab.isSelected)
    XCTAssertTrue(app.buttons["자료구조"].waitForExistence(timeout: 5))

    let eventsTab = app.tabBars.buttons["모임"]
    XCTAssertTrue(eventsTab.exists)
    eventsTab.tap()
    XCTAssertTrue(app.navigationBars["모임"].waitForExistence(timeout: 5))
    XCTAssertTrue(eventsTab.isSelected)
    let eventsEvent = app.descendants(matching: .any)[
      "events.event.00000000-0000-4000-8000-000000000030"
    ]
    XCTAssertTrue(eventsEvent.waitForExistence(timeout: 5))
    eventsEvent.tap()
    XCTAssertTrue(
      app.navigationBars["모임 상세"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)["event.detail.capacity"]
        .waitForExistence(timeout: 5)
    )
    app.navigationBars["모임 상세"].buttons["모임"].tap()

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

    XCTAssertTrue(app.staticTexts["2026년 3월"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.buttons["home.date.2026-03-02"].waitForExistence(timeout: 5)
    )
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
  func testScheduleCreateEditDeleteFlow() {
    let app = launch(scenario: "empty")
    app.tabBars.buttons["일정"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.empty"]
        .waitForExistence(timeout: 5)
    )

    let addButton = app.buttons["schedule.add"]
    XCTAssertTrue(addButton.waitForExistence(timeout: 5))
    addButton.tap()
    XCTAssertTrue(
      app.navigationBars["일정 등록"].waitForExistence(timeout: 5)
    )

    let titleField = app.textFields["schedule.form.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    XCTAssertTrue(app.datePickers["schedule.form.start"].exists)
    XCTAssertTrue(app.datePickers["schedule.form.end"].exists)
    app.buttons["schedule.form.save"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.form.validation.title"]
        .waitForExistence(timeout: 5)
    )
    titleField.tap()
    titleField.typeText("UI 테스트 일정")
    app.buttons["schedule.form.save"].tap()

    let createdRow = app.buttons["UI 테스트 일정"]
    XCTAssertTrue(createdRow.waitForExistence(timeout: 5))
    createdRow.tap()
    XCTAssertTrue(
      app.navigationBars["일정 수정"].waitForExistence(timeout: 5)
    )

    let editTitleField = app.textFields["schedule.form.title"]
    replaceText(in: editTitleField, with: "수정된 UI 일정")
    app.buttons["schedule.form.save"].tap()
    let updatedRow = app.buttons["수정된 UI 일정"]
    XCTAssertTrue(updatedRow.waitForExistence(timeout: 5))

    updatedRow.tap()
    XCTAssertTrue(
      app.buttons["schedule.form.delete"].waitForExistence(timeout: 5)
    )
    app.buttons["schedule.form.delete"].tap()
    let confirmDeleteButton = app.buttons["schedule.delete.confirm"].firstMatch
    XCTAssertTrue(
      confirmDeleteButton.waitForExistence(timeout: 5)
    )
    confirmDeleteButton.tap()

    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.empty"]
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

  @MainActor
  private func replaceText(in field: XCUIElement, with text: String) {
    field.tap()
    let currentValue = field.value as? String ?? ""
    field.typeText(
      String(
        repeating: XCUIKeyboardKey.delete.rawValue,
        count: currentValue.count
      )
    )
    field.typeText(text)
  }
}
