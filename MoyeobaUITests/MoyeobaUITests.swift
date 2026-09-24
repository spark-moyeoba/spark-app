import CoreImage
import XCTest

final class MoyeobaUITests: XCTestCase {
  @MainActor
  func testScheduleMenuOpensExportAndShareSelection() {
    let app = launch(scenario: "standard")
    app.tabBars.buttons["시간표"].tap()
    tap(app.buttons["schedule.add"], in: app)
    tap(app.buttons["schedule.export"], in: app)
    XCTAssertTrue(app.navigationBars["캘린더에 추가"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Apple 캘린더에 저장할 일정을 선택하세요"].exists)
    let exportRow = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "schedule.export.")
    ).firstMatch
    XCTAssertTrue(exportRow.waitForExistence(timeout: 5))
    exportRow.tap()
    XCTAssertTrue(
      app.textFields.matching(NSPredicate(format: "value == %@", "자료구조")).firstMatch
        .waitForExistence(timeout: 5))
    keepScreenshot(named: "Schedule Apple Calendar export editor", from: app)
    app.terminate()
    let reopened = launch(scenario: "standard")
    reopened.tabBars.buttons["시간표"].tap()
    tap(reopened.buttons["schedule.add"], in: reopened)
    tap(reopened.buttons["schedule.share"], in: reopened)
    XCTAssertTrue(reopened.navigationBars["일정 공유하기"].waitForExistence(timeout: 5))
    XCTAssertTrue(reopened.staticTexts["공유할 일정을 선택하세요"].exists)
    XCTAssertTrue(reopened.buttons.containing(.staticText, identifier: "자료구조").firstMatch.exists)
  }

  @MainActor
  func testGroupSelectionScopesActivitiesAndPreservesSelectionAcrossTabs() {
    let app = launch(scenario: "multiple-groups")
    openDemoGroupDetail(in: app)
    XCTAssertTrue(app.staticTexts["프로젝트 킥오프"].waitForExistence(timeout: 5))
    tap(app.buttons["group.selector"], in: app)
    tap(app.buttons["독서 모임"], in: app)
    XCTAssertTrue(app.staticTexts["아직 확정된 활동이 없어요."].waitForExistence(timeout: 5))
    assertDoesNotExist(app.staticTexts["프로젝트 킥오프"])
    app.tabBars.buttons["홈"].tap()
    app.tabBars.buttons["그룹"].tap()
    XCTAssertTrue(app.navigationBars["독서 모임"].waitForExistence(timeout: 5))
    tap(app.buttons["group.selector"], in: app)
    tap(app.buttons["캠퍼스 프로젝트"], in: app)
    XCTAssertTrue(app.staticTexts["프로젝트 킥오프"].waitForExistence(timeout: 5))
    keepScreenshot(named: "Design alignment group selector", from: app)
  }

  @MainActor
  func testRecurringScheduleMonthWeekAndRelaunch() {
    let storeID = UUID().uuidString.lowercased()
    let app = launchPersistence(scenario: "empty", storeID: storeID)
    app.tabBars.buttons["시간표"].tap()
    tap(app.buttons["schedule.add"], in: app)
    XCTAssertTrue(app.buttons["schedule.export"].exists)
    XCTAssertTrue(app.buttons["schedule.share"].exists)
    tap(app.buttons["schedule.add.recurring"], in: app)
    let title = "정기 수업 UI"
    let field = app.textFields["schedule.form.title"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText(title)
    tap(app.buttons["schedule.form.save"], in: app)
    XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
    keepScreenshot(named: "Design alignment monthly calendar", from: app)
    tap(app.segmentedControls.buttons["주간"], in: app)
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.week.grid"].waitForExistence(timeout: 5))
    keepScreenshot(named: "Design alignment weekly timetable", from: app)
    tap(app.buttons["다음 주"], in: app)
    XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 5))
    app.terminate()
    let relaunched = launchPersistence(scenario: "standard", storeID: storeID)
    relaunched.tabBars.buttons["시간표"].tap()
    XCTAssertTrue(relaunched.buttons[title].waitForExistence(timeout: 5))
    assertDoesNotExist(relaunched.buttons["자료구조"])
    tap(relaunched.segmentedControls.buttons["주간"], in: relaunched)
    tap(relaunched.buttons["다음 주"], in: relaunched)
    XCTAssertTrue(relaunched.buttons[title].firstMatch.waitForExistence(timeout: 5))
  }

  @MainActor
  func testWeekGridDragOpensEditableRecurringDraft() {
    let app = launch(scenario: "empty")
    app.tabBars.buttons["시간표"].tap()
    tap(app.segmentedControls.buttons["주간"], in: app)
    tap(app.switches["schedule.week.draw"], in: app)
    let grid = app.descendants(matching: .any)["schedule.week.grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 5))
    let start = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.35))
    let end = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.23, dy: 0.55))
    start.press(forDuration: 0.1, thenDragTo: end)
    XCTAssertTrue(app.textFields["schedule.form.title"].waitForExistence(timeout: 5))
    scrollToHittable(app.switches["schedule.form.weekly"], in: app)
    XCTAssertEqual(app.switches["schedule.form.weekly"].value as? String, "1")
    tap(app.buttons["schedule.form.cancel"], in: app)
  }

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  @MainActor
  func testStandardFixtureShowsFourTabsAndProfile() {
    let app = launch(scenario: "standard")

    XCTAssertTrue(app.navigationBars["홈"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.descendants(matching: .any)["home.content"]
        .waitForExistence(timeout: 5)
    )
    XCTAssertEqual(app.tabBars.buttons.count, 4)
    assertDoesNotExist(app.tabBars.buttons["모임"])
    XCTAssertTrue(app.tabBars.buttons["그룹"].exists)
    XCTAssertTrue(app.descendants(matching: .any)["home.calendar"].exists)
    XCTAssertEqual(
      app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "home.calendar.day."))
        .count, 7)
    keepScreenshot(
      named: "Design alignment home calendar",
      from: app
    )

    let homeEvent = app.descendants(matching: .any)[
      "home.event.00000000-0000-4000-8000-000000000030"
    ]
    scrollToHittable(homeEvent, in: app)
    homeEvent.tap()
    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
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
    XCTAssertEqual(attendance.label, "내 참여 상태")
    XCTAssertEqual(attendance.value as? String, "참여 중")
    let creator = app.descendants(matching: .any)["event.detail.creator"]
    XCTAssertTrue(creator.waitForExistence(timeout: 5))
    XCTAssertEqual(creator.label, "주최자")
    XCTAssertEqual(creator.value as? String, "김민서")
    let owned = app.descendants(matching: .any)["event.detail.owned"]
    XCTAssertTrue(owned.waitForExistence(timeout: 5))
    XCTAssertEqual(owned.label, "내가 만든 활동")
    let participants = elements(
      in: app,
      identifierPrefix: "event.detail.participant."
    )
    XCTAssertEqual(participants.count, 2)
    XCTAssertEqual(
      participants.element(boundBy: 0).identifier,
      "event.detail.participant.00000000-0000-4000-8000-000000000001"
    )
    XCTAssertEqual(
      participants.element(boundBy: 0).label,
      "김민서, 나, 운영진, 참여"
    )
    XCTAssertEqual(
      participants.element(boundBy: 1).label,
      "이도윤, 운영진, 참여"
    )
    scrollToHittable(participants.element(boundBy: 1), in: app)
    keepScreenshot(
      named: "P0.4 E activity detail participant hierarchy",
      from: app
    )
    app.navigationBars["활동 상세"].buttons["홈"].tap()

    let scheduleTab = app.tabBars.buttons["시간표"]
    XCTAssertTrue(scheduleTab.exists)
    scheduleTab.tap()
    XCTAssertTrue(app.navigationBars["시간표"].waitForExistence(timeout: 5))
    XCTAssertTrue(scheduleTab.isSelected)
    XCTAssertTrue(app.buttons["자료구조"].waitForExistence(timeout: 5))

    let profileTab = app.tabBars.buttons["설정"]
    XCTAssertTrue(profileTab.exists)
    profileTab.tap()
    XCTAssertTrue(
      app.navigationBars["설정"].waitForExistence(timeout: 5)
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
    XCTAssertTrue(
      app.descendants(matching: .any)[
        "profile.group.00000000-0000-4000-8000-000000000010.role"
      ].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(app.staticTexts["운영진"].exists)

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

    scrollToHittable(
      app.descendants(matching: .any)["home.upcoming.empty"],
      in: app
    )
    tap(app.buttons["일정 조율 중"], in: app)
    scrollToHittable(
      app.descendants(matching: .any)["home.sessions.empty"],
      in: app
    )

    app.tabBars.buttons["시간표"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.empty"]
        .waitForExistence(timeout: 5)
    )

    app.tabBars.buttons["설정"].tap()
    XCTAssertTrue(app.staticTexts["김민서"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.descendants(matching: .any)["profile.verified"]
        .waitForExistence(timeout: 5)
    )
  }

  @MainActor
  func testHomeShowsGuidanceWhenUserHasNoGroups() {
    let app = launch(scenario: "no-groups")

    XCTAssertTrue(
      app.descendants(matching: .any)["home.no-groups"]
        .waitForExistence(timeout: 5)
    )
    assertDoesNotExist(app.buttons["group.detail.add"])
    assertDoesNotExist(app.tabBars.buttons["모임"])
  }

  @MainActor
  func testHomeResumesCoordinatingSessionDirectly() {
    let app = launch(scenario: "coordinating-session")
    tap(app.buttons["일정 조율 중"], in: app)
    let session = app.descendants(matching: .any)[
      "home.session.00000000-0000-4000-8000-000000000040"
    ]

    scrollToHittable(session, in: app)
    assertValueContains("캠퍼스 프로젝트", for: session)
    tap(session, in: app)

    XCTAssertTrue(
      app.navigationBars["일정 만들기"].waitForExistence(timeout: 5)
    )
    assertValue(
      "접근성 일정 조율",
      for: app.textFields["event.creation.title"]
    )
    tap(app.buttons["event.creation.cancel"], in: app)
    assertDoesNotExist(app.navigationBars["일정 만들기"])
  }

  @MainActor
  func testEmptyStatesRenderInLightAndDarkAppearances() throws {
    var luminanceByAppearance: [String: Double] = [:]

    for appearance in ["Light", "Dark"] {
      let app = launch(scenario: "empty", appearance: appearance)

      scrollToHittable(
        app.descendants(matching: .any)["home.upcoming.empty"],
        in: app
      )
      app.tabBars.buttons["시간표"].tap()
      XCTAssertTrue(
        app.descendants(matching: .any)["schedule.empty"]
          .waitForExistence(timeout: 5)
      )

      let screenshot = app.screenshot()
      luminanceByAppearance[appearance] = try averageLuminance(
        of: screenshot
      )
      let attachment = XCTAttachment(screenshot: screenshot)
      attachment.name = "Empty states - \(appearance)"
      attachment.lifetime = .keepAlways
      add(attachment)
      app.terminate()
    }

    let lightLuminance = try XCTUnwrap(luminanceByAppearance["Light"])
    let darkLuminance = try XCTUnwrap(luminanceByAppearance["Dark"])
    XCTAssertGreaterThan(
      lightLuminance,
      darkLuminance + 0.2,
      "Light and Dark launches should render visibly different appearances"
    )
  }

  @MainActor
  func testP04ReconfiguredScreensPassAccessibilityAuditAtLargestDynamicType()
    throws
  {
    let contentSizeCategory =
      "UICTContentSizeCategoryAccessibilityXXXL"
    let renderedAuditTypes: XCUIAccessibilityAuditType = [
      .sufficientElementDescription,
      .textClipped,
      .trait,
    ]
    var xxxlSessionRowHeight: CGFloat?
    var xxxlActivityHeaderHeight: CGFloat?
    var xxxlSchedulingHeaderHeight: CGFloat?

    for appearance in ["Light", "Dark"] {
      let app = launch(
        scenario: "coordinating-session",
        appearance: appearance,
        contentSizeCategory: contentSizeCategory
      )
      XCTAssertTrue(
        app.descendants(matching: .any)["home.content"]
          .waitForExistence(timeout: 5)
      )
      try app.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 home - accessibility XXXL - \(appearance)",
        from: app
      )

      openDemoGroupDetail(in: app)

      XCTAssertTrue(
        app.descendants(matching: .any)["group.detail.content"]
          .waitForExistence(timeout: 5)
      )
      XCTAssertTrue(app.staticTexts["활동"].exists)
      try app.performAccessibilityAudit(for: renderedAuditTypes)

      let schedulingHeader = app.staticTexts["일정 조율 중"]
      for _ in 0..<6 where !schedulingHeader.exists {
        app.swipeUp()
      }
      XCTAssertTrue(schedulingHeader.waitForExistence(timeout: 5))
      let sessionRow = app.descendants(matching: .any)[
        "group.detail.session.00000000-0000-4000-8000-000000000040"
      ]
      scrollToHittable(sessionRow, in: app)
      assertLabel("[일정 조율 중] 접근성 일정 조율", for: sessionRow)
      assertValueContains("기한", for: sessionRow)
      if appearance == "Light" {
        xxxlSessionRowHeight = sessionRow.frame.height
      }
      try app.performAccessibilityAudit(for: renderedAuditTypes)

      let membersHeader = app.staticTexts["구성원"]
      for _ in 0..<6 where !membersHeader.exists {
        app.swipeUp()
      }
      XCTAssertTrue(membersHeader.waitForExistence(timeout: 5))
      let firstMember = app.descendants(matching: .any)[
        "group.detail.member.00000000-0000-4000-8000-000000000001"
      ]
      XCTAssertTrue(
        firstMember.waitForExistence(timeout: 5)
      )
      scrollToHittable(firstMember, in: app)
      // A row can be hittable while its bottom is still behind the floating tab bar.
      if firstMember.frame.maxY > app.tabBars.firstMatch.frame.minY {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.64))
        start.press(forDuration: 0.1, thenDragTo: end)
      }
      XCTAssertTrue(firstMember.waitForExistence(timeout: 5))
      let visibleTop = app.navigationBars.firstMatch.frame.maxY
      let visibleBottom = app.tabBars.firstMatch.frame.minY
      XCTAssertGreaterThanOrEqual(firstMember.frame.minY, visibleTop)
      XCTAssertLessThanOrEqual(firstMember.frame.maxY, visibleBottom)
      assertLabel("김민서, 운영진", for: firstMember)
      try app.performAccessibilityAudit(
        for: [.sufficientElementDescription, .trait]
      )
      keepScreenshot(
        named: "P0.4 group detail - accessibility XXXL - \(appearance)",
        from: app
      )

      let groupEvent = app.descendants(matching: .any)[
        "group.detail.event.00000000-0000-4000-8000-000000000030"
      ]
      for _ in 0..<6 where !groupEvent.exists || !groupEvent.isHittable {
        app.swipeDown()
      }
      XCTAssertTrue(groupEvent.waitForExistence(timeout: 5))
      XCTAssertTrue(groupEvent.isHittable)
      groupEvent.tap()
      XCTAssertTrue(app.navigationBars["활동 상세"].waitForExistence(timeout: 5))
      let participationAction = app.buttons[
        "event.detail.participation.leave"
      ]
      scrollToHittable(participationAction, in: app)
      XCTAssertTrue(app.buttons["event.detail.more"].exists)
      try app.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 activity detail - accessibility XXXL - \(appearance)",
        from: app
      )
      app.terminate()
    }

    for appearance in ["Light", "Dark"] {
      let creationApp = launch(
        scenario: "empty",
        appearance: appearance,
        contentSizeCategory: contentSizeCategory
      )
      openDemoGroupDetail(in: creationApp)
      openActivityCreation(in: creationApp)
      XCTAssertTrue(
        creationApp.descendants(matching: .any)["activity.creation.form"]
          .waitForExistence(timeout: 5)
      )
      let activityGroupContext = creationApp.descendants(matching: .any)[
        "activity.creation.group"
      ]
      XCTAssertTrue(activityGroupContext.waitForExistence(timeout: 5))
      assertLabel("그룹", for: activityGroupContext)
      assertValue("캠퍼스 프로젝트", for: activityGroupContext)
      if appearance == "Light" {
        let activityHeader = creationApp.staticTexts["활동 정보"]
        XCTAssertTrue(activityHeader.waitForExistence(timeout: 5))
        xxxlActivityHeaderHeight = activityHeader.frame.height
      }
      try creationApp.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 activity creation - accessibility XXXL - \(appearance)",
        from: creationApp
      )

      tap(creationApp.buttons["activity.creation.cancel"], in: creationApp)
      assertDoesNotExist(
        creationApp.navigationBars["활동 만들기"],
        timeout: 10
      )
      openSchedulingCreation(in: creationApp)
      XCTAssertTrue(
        creationApp.descendants(matching: .any)["event.creation.form"]
          .waitForExistence(timeout: 5)
      )
      let schedulingGroupContext = creationApp.descendants(matching: .any)[
        "event.creation.group"
      ]
      XCTAssertTrue(schedulingGroupContext.waitForExistence(timeout: 5))
      assertLabel("그룹", for: schedulingGroupContext)
      assertValue("캠퍼스 프로젝트", for: schedulingGroupContext)
      if appearance == "Light" {
        let schedulingHeader = creationApp.staticTexts["일정 기본 정보"]
        XCTAssertTrue(schedulingHeader.waitForExistence(timeout: 5))
        xxxlSchedulingHeaderHeight = schedulingHeader.frame.height
      }
      try creationApp.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 scheduling creation - accessibility XXXL - \(appearance)",
        from: creationApp
      )
      creationApp.terminate()
    }

    let groupDynamicTypeApp = launch(scenario: "coordinating-session")
    openDemoGroupDetail(in: groupDynamicTypeApp)
    XCTAssertTrue(
      groupDynamicTypeApp.descendants(matching: .any)["group.detail.content"]
        .waitForExistence(timeout: 5)
    )
    let defaultSessionRow = groupDynamicTypeApp.descendants(matching: .any)[
      "group.detail.session.00000000-0000-4000-8000-000000000040"
    ]
    scrollToHittable(defaultSessionRow, in: groupDynamicTypeApp)
    XCTAssertGreaterThan(
      try XCTUnwrap(xxxlSessionRowHeight),
      defaultSessionRow.frame.height + 4
    )
    groupDynamicTypeApp.terminate()

    let creationDynamicTypeApp = launch(scenario: "empty")
    openDemoGroupDetail(in: creationDynamicTypeApp)
    openActivityCreation(in: creationDynamicTypeApp)
    XCTAssertTrue(
      creationDynamicTypeApp.descendants(matching: .any)[
        "activity.creation.form"
      ].waitForExistence(timeout: 5)
    )
    let defaultActivityHeader = creationDynamicTypeApp.staticTexts[
      "활동 정보"
    ]
    XCTAssertTrue(defaultActivityHeader.waitForExistence(timeout: 5))
    XCTAssertGreaterThan(
      try XCTUnwrap(xxxlActivityHeaderHeight),
      defaultActivityHeader.frame.height + 4
    )
    tap(
      creationDynamicTypeApp.buttons["activity.creation.cancel"],
      in: creationDynamicTypeApp
    )
    openSchedulingCreation(in: creationDynamicTypeApp)
    XCTAssertTrue(
      creationDynamicTypeApp.descendants(matching: .any)[
        "event.creation.form"
      ].waitForExistence(timeout: 5)
    )
    let defaultSchedulingHeader = creationDynamicTypeApp.staticTexts[
      "일정 기본 정보"
    ]
    XCTAssertTrue(defaultSchedulingHeader.waitForExistence(timeout: 5))
    XCTAssertGreaterThan(
      try XCTUnwrap(xxxlSchedulingHeaderHeight),
      defaultSchedulingHeader.frame.height + 4
    )
  }

  @MainActor
  func testP04StateScreensRenderInLightAndDarkAppearances() throws {
    let renderedAuditTypes: XCUIAccessibilityAuditType = [
      .sufficientElementDescription,
      .textClipped,
      .trait,
    ]

    for appearance in ["Light", "Dark"] {
      let availabilityApp = launch(
        scenario: "empty",
        appearance: appearance
      )
      openDemoGroupDetail(in: availabilityApp)
      openSchedulingCreation(in: availabilityApp)
      tap(availabilityApp.buttons["오늘 포함 3일"], in: availabilityApp)
      tap(
        availabilityApp.buttons[
          "event.creation.availability-overrides"
        ],
        in: availabilityApp
      )
      XCTAssertTrue(
        availabilityApp.navigationBars["내 가능 시간 수정"]
          .waitForExistence(timeout: 5)
      )
      let availabilityCells = elements(
        in: availabilityApp,
        identifierPrefix: "event.creation.availability."
      )
      let automaticCell = availabilityCells.element(boundBy: 0)
      let availableCell = availabilityCells.element(boundBy: 1)
      let unavailableCell = availabilityCells.element(boundBy: 2)
      assertValue("일정 자동 반영", for: automaticCell)
      tap(availableCell, in: availabilityApp)
      assertValue("직접 가능", for: availableCell)
      tap(unavailableCell, in: availabilityApp)
      tap(unavailableCell, in: availabilityApp)
      assertValue("직접 불가능", for: unavailableCell)
      try availabilityApp.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 availability three states - \(appearance)",
        from: availabilityApp
      )
      availabilityApp.terminate()

      let recommendationApp = launch(
        scenario: "empty",
        appearance: appearance
      )
      openDemoGroupDetail(in: recommendationApp)
      openSchedulingCreation(in: recommendationApp)
      let titleField = recommendationApp.textFields[
        "event.creation.title"
      ]
      XCTAssertTrue(titleField.waitForExistence(timeout: 5))
      titleField.tap()
      titleField.typeText("시각 검증 활동")
      titleField.typeText("\n")
      tap(
        recommendationApp.buttons["event.creation.find"],
        in: recommendationApp
      )
      XCTAssertTrue(
        recommendationApp.descendants(matching: .any)[
          "event.creation.recommendations"
        ].waitForExistence(timeout: 15)
      )
      tap(
        recommendationApp.buttons["event.creation.other-times.toggle"],
        in: recommendationApp
      )
      let otherCandidate = elements(
        in: recommendationApp,
        identifierPrefix: "event.creation.other-times.candidate."
      ).matching(NSPredicate(format: "enabled == true")).firstMatch
      tapOtherTimesCandidate(otherCandidate, in: recommendationApp)
      XCTAssertTrue(otherCandidate.isSelected)
      XCTAssertTrue(
        recommendationApp.buttons["event.creation.confirm"].isEnabled
      )
      try recommendationApp.performAccessibilityAudit(
        for: renderedAuditTypes
      )
      keepScreenshot(
        named: "P0.4 recommendation and other times - \(appearance)",
        from: recommendationApp
      )
      recommendationApp.terminate()

      let rescheduleApp = launch(
        scenario: "standard",
        appearance: appearance
      )
      openDemoEventDetail(in: rescheduleApp)
      openEventMoreMenu(in: rescheduleApp)
      tap(
        rescheduleApp.buttons["event.detail.reschedule"],
        in: rescheduleApp
      )
      tap(
        rescheduleApp.buttons["event.reschedule.find"],
        in: rescheduleApp
      )
      XCTAssertTrue(
        rescheduleApp.descendants(matching: .any)[
          "event.reschedule.recommendations"
        ].waitForExistence(timeout: 10)
      )
      let rescheduleCandidate = elements(
        in: rescheduleApp,
        identifierPrefix: "event.reschedule.candidate."
      ).firstMatch
      tap(rescheduleCandidate, in: rescheduleApp)
      XCTAssertTrue(rescheduleCandidate.isSelected)
      let resetNotice = rescheduleApp.descendants(matching: .any)[
        "event.reschedule.reset-notice"
      ]
      XCTAssertTrue(resetNotice.waitForExistence(timeout: 5))
      XCTAssertTrue(
        rescheduleApp.buttons["event.reschedule.confirm"].isEnabled
      )
      try rescheduleApp.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 reschedule recommendation - \(appearance)",
        from: rescheduleApp
      )
      rescheduleApp.terminate()

      let offeredApp = launch(
        scenario: "offered",
        appearance: appearance
      )
      openDemoEventDetail(in: offeredApp)
      let offerDeadline = offeredApp.descendants(matching: .any)[
        "event.detail.offer.deadline"
      ]
      scrollToHittable(offerDeadline, in: offeredApp)
      let acceptOffer = offeredApp.buttons["event.detail.offer.accept"]
      scrollToHittable(acceptOffer, in: offeredApp)
      XCTAssertTrue(
        offeredApp.buttons["event.detail.offer.decline"].exists
      )
      try offeredApp.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 waitlist offer - \(appearance)",
        from: offeredApp
      )
      offeredApp.terminate()

      let recoveryApp = launchPersistence(
        scenario: "empty",
        storeID: UUID().uuidString.lowercased(),
        fixture: "corrupt",
        appearance: appearance
      )
      XCTAssertTrue(
        recoveryApp.descendants(matching: .any)["recovery.screen"]
          .waitForExistence(timeout: 10)
      )
      XCTAssertTrue(
        recoveryApp.buttons["앱 데이터 초기화"].firstMatch.isHittable
      )
      try recoveryApp.performAccessibilityAudit(for: renderedAuditTypes)
      keepScreenshot(
        named: "P0.4 recovery - \(appearance)",
        from: recoveryApp
      )
      recoveryApp.terminate()
    }
  }

  @MainActor
  func testCapacityFullShowsWaitlistAsPrimaryAction() {
    let app = launch(scenario: "capacity-full")
    openDemoEventDetail(in: app)

    let attendance = app.descendants(matching: .any)[
      "event.detail.attendance"
    ]
    assertValue("미참여", for: attendance)

    let joinWaitlistButton = app.buttons["event.detail.waitlist.join"]
    XCTAssertTrue(joinWaitlistButton.waitForExistence(timeout: 5))
    assertDoesNotExist(app.buttons["event.detail.participation.join"])
    tap(joinWaitlistButton, in: app)

    assertValue("대기 중", for: attendance)
    let leaveWaitlistButton = app.buttons["event.detail.waitlist.leave"]
    XCTAssertTrue(leaveWaitlistButton.waitForExistence(timeout: 5))
    assertDoesNotExist(joinWaitlistButton)

    app.navigationBars["활동 상세"].buttons["홈"].tap()
    let eventRow = app.descendants(matching: .any)[
      "home.event.00000000-0000-4000-8000-000000000030"
    ]
    assertValueContains("내 상태 대기 중", for: eventRow)
    eventRow.tap()
    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
    )
    assertValue("대기 중", for: attendance)

    tap(leaveWaitlistButton, in: app)

    assertValue("미참여", for: attendance)
    XCTAssertTrue(joinWaitlistButton.waitForExistence(timeout: 5))
    assertDoesNotExist(app.buttons["event.detail.participation.join"])
    assertDoesNotExist(leaveWaitlistButton)

    app.navigationBars["활동 상세"].buttons["홈"].tap()
    assertValueContains("내 상태 미참여", for: eventRow)
  }

  @MainActor
  func testOrganizerReviewsWaitlistAndCapacityIncreaseCreatesOffer() {
    let app = launch(scenario: "waitlist-management")
    openDemoEventDetail(in: app)

    let waitlistCount = app.descendants(matching: .any)[
      "event.detail.waitlist.count"
    ]
    assertValue("2명", for: waitlistCount)

    let firstParticipantID = "00000000-0000-4000-8000-000000000002"
    let secondParticipantID = "00000000-0000-4000-8000-000000000003"
    let firstEntry = app.descendants(matching: .any)[
      "event.detail.waitlist.entry.\(firstParticipantID)"
    ]
    let secondEntry = app.descendants(matching: .any)[
      "event.detail.waitlist.entry.\(secondParticipantID)"
    ]
    assertValue("승인 대기", for: firstEntry)
    assertValue("승인 대기", for: secondEntry)

    // Bring the management section above the pinned participation controls.
    // XCTest can report partially covered buttons as hittable.
    app.scrollViews.firstMatch.swipeUp()
    tap(
      app.buttons["event.detail.waitlist.approve.\(firstParticipantID)"],
      in: app
    )
    assertValue("승인됨 · 좌석 대기", for: firstEntry)

    tap(
      app.buttons["event.detail.waitlist.reject.\(secondParticipantID)"],
      in: app
    )
    assertDoesNotExist(secondEntry)
    for _ in 0..<6 where !waitlistCount.exists {
      app.swipeDown()
    }
    assertValue("1명", for: waitlistCount)

    openEventMoreMenu(in: app)
    tap(app.buttons["event.detail.edit"], in: app)
    XCTAssertTrue(
      app.navigationBars["활동 정보 수정"].waitForExistence(timeout: 5)
    )
    let capacityStepper = app.steppers["event.edit.capacity"]
    XCTAssertTrue(capacityStepper.waitForExistence(timeout: 5))
    capacityStepper.coordinate(
      withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)
    ).tap()
    tap(app.buttons["event.edit.save"], in: app)

    assertDoesNotExist(app.navigationBars["활동 정보 수정"])
    let capacity = app.descendants(matching: .any)["event.detail.capacity"]
    for _ in 0..<6 where !capacity.exists {
      app.swipeDown()
    }
    assertValue(
      "참여 1명, 제안 예약 1명, 정원 2명",
      for: capacity
    )
    for _ in 0..<6 where !firstEntry.exists {
      app.swipeUp()
    }
    assertValueContains("참석 제안 중", for: firstEntry)
  }

  @MainActor
  func testOfferedParticipantAcceptsSeat() {
    let app = launch(scenario: "offered")
    openDemoEventDetail(in: app)

    let waitlistState = app.descendants(matching: .any)[
      "event.detail.waitlist.state"
    ]
    assertValueContains("참석 제안 중", for: waitlistState)
    let deadline = app.descendants(matching: .any)[
      "event.detail.offer.deadline"
    ]
    for _ in 0..<6 where !deadline.exists {
      app.swipeUp()
    }
    assertValue("3월 3일 (화) 09:00", for: deadline)

    let accept = app.buttons["event.detail.offer.accept"]
    let decline = app.buttons["event.detail.offer.decline"]
    tap(accept, in: app)

    let attendance = app.descendants(matching: .any)[
      "event.detail.attendance"
    ]
    assertValue("참여 중", for: attendance)
    assertValue(
      "참여 2명, 제안 예약 0명, 정원 2명",
      for: app.descendants(matching: .any)["event.detail.capacity"]
    )
    assertDoesNotExist(waitlistState)
    assertDoesNotExist(accept)
    assertDoesNotExist(decline)
  }

  @MainActor
  func testOfferedParticipantDeclinesAndAdvancesReservation() {
    let app = launch(scenario: "offered")
    openDemoEventDetail(in: app)

    let decline = app.buttons["event.detail.offer.decline"]
    tap(decline, in: app)

    assertValue(
      "미참여",
      for: app.descendants(matching: .any)["event.detail.attendance"]
    )
    assertValue(
      "참여 1명, 제안 예약 1명, 정원 2명",
      for: app.descendants(matching: .any)["event.detail.capacity"]
    )
    assertDoesNotExist(
      app.descendants(matching: .any)["event.detail.waitlist.state"]
    )
    assertDoesNotExist(app.buttons["event.detail.offer.accept"])
    assertDoesNotExist(decline)
  }

  @MainActor
  func testOfferExpiryEqualityCatchesUpOnReload() {
    let app = launch(scenario: "offer-expired")
    openDemoEventDetail(in: app)

    assertValue(
      "미참여",
      for: app.descendants(matching: .any)["event.detail.attendance"]
    )
    assertValue(
      "참여 1명, 제안 예약 1명, 정원 2명",
      for: app.descendants(matching: .any)["event.detail.capacity"]
    )
    assertDoesNotExist(
      app.descendants(matching: .any)["event.detail.waitlist.state"]
    )
    assertDoesNotExist(
      app.descendants(matching: .any)["event.detail.offer.deadline"]
    )
    assertDoesNotExist(app.buttons["event.detail.offer.accept"])
    assertDoesNotExist(app.buttons["event.detail.offer.decline"])
  }

  @MainActor
  func testDirectActivityCreationAndParticipationRoundTrip() {
    let title = "UI 테스트 활동"
    let location = "중앙도서관 3층"
    let app = launch(scenario: "empty")

    openDemoGroupDetail(in: app)
    openActivityCreation(in: app)

    XCTAssertTrue(
      app.navigationBars["활동 만들기"].waitForExistence(timeout: 5)
    )
    let titleField = app.textFields["activity.creation.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    assertValue(
      "캠퍼스 프로젝트",
      for: app.descendants(matching: .any)["activity.creation.group"]
    )
    titleField.tap()
    titleField.typeText(title)
    titleField.typeText("\n")
    let locationField = app.textFields["activity.creation.location"]
    locationField.tap()
    locationField.typeText(location)
    locationField.typeText("\n")
    tap(app.buttons["activity.creation.save"], in: app)

    assertDoesNotExist(app.navigationBars["활동 만들기"])
    XCTAssertTrue(
      app.navigationBars["캠퍼스 프로젝트"].waitForExistence(timeout: 5)
    )
    let eventRows = elements(
      in: app,
      identifierPrefix: "group.detail.event."
    )
    let createdEventRow = eventRows.firstMatch
    XCTAssertTrue(createdEventRow.waitForExistence(timeout: 5))
    XCTAssertEqual(eventRows.count, 1)
    XCTAssertEqual(createdEventRow.label, title)
    createdEventRow.tap()

    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(app.staticTexts[location].waitForExistence(timeout: 5))
    let attendance = app.descendants(matching: .any)[
      "event.detail.attendance"
    ]
    assertValue("참여 중", for: attendance)
    let participantCount = app.descendants(matching: .any)[
      "event.detail.participants.count"
    ]
    assertLabel("참여자 1명", for: participantCount)
    let currentParticipant = app.descendants(matching: .any)[
      "event.detail.participant.00000000-0000-4000-8000-000000000001"
    ]
    XCTAssertTrue(currentParticipant.waitForExistence(timeout: 5))
    XCTAssertEqual(
      currentParticipant.label,
      "김민서, 나, 운영진, 참여"
    )
    assertDoesNotExist(
      app.descendants(matching: .any)["event.detail.capacity"]
    )

    tap(app.buttons["event.detail.participation.leave"], in: app)
    assertValue("미참여", for: attendance)
    assertLabel("참여자 0명", for: participantCount)
    assertDoesNotExist(currentParticipant)

    tap(app.buttons["event.detail.participation.join"], in: app)
    assertValue("참여 중", for: attendance)
    assertLabel("참여자 1명", for: participantCount)
    XCTAssertTrue(currentParticipant.waitForExistence(timeout: 5))
  }

  @MainActor
  func testSchedulingCreationHappyPathAppearsAcrossHomeAndDetail() {
    let title = "UI 테스트 활동"
    let app = launch(scenario: "empty")

    openDemoGroupDetail(in: app)
    openSchedulingCreation(in: app)

    XCTAssertTrue(
      app.navigationBars["일정 만들기"].waitForExistence(timeout: 5)
    )
    let titleField = app.textFields["event.creation.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    assertValue(
      "캠퍼스 프로젝트",
      for: app.descendants(matching: .any)["event.creation.group"]
    )
    titleField.tap()
    titleField.typeText(title)
    titleField.typeText("\n")
    let policyPicker = app.buttons["event.creation.attendance-policy"]
    XCTAssertTrue(policyPicker.waitForExistence(timeout: 5))
    assertValue("전원 가능한 시간", for: policyPicker)
    tap(app.buttons["event.creation.find"], in: app)

    XCTAssertTrue(
      app.navigationBars["추천 시간"].waitForExistence(timeout: 15)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)["event.creation.recommendations"]
        .waitForExistence(timeout: 10)
    )
    let recommendedCandidates = elements(
      in: app,
      identifierPrefix: "event.creation.candidate."
    )
    let recommendedCandidate = recommendedCandidates.firstMatch
    XCTAssertTrue(recommendedCandidate.waitForExistence(timeout: 5))
    let facts = recommendedCandidate.value as? String ?? ""
    XCTAssertTrue(facts.contains("총 4명 중 4명 참석 가능"))
    XCTAssertTrue(facts.contains("참가자 전원 가능"))

    tap(app.buttons["event.creation.other-times.toggle"], in: app)

    XCTAssertTrue(app.navigationBars["추천 시간"].exists)
    XCTAssertTrue(
      app.staticTexts["날짜별 가능 시간"].waitForExistence(timeout: 5)
    )
    let firstCandidate = elements(
      in: app,
      identifierPrefix: "event.creation.other-times.candidate."
    ).matching(NSPredicate(format: "enabled == true")).firstMatch
    XCTAssertTrue(firstCandidate.waitForExistence(timeout: 5))
    let selectedCandidateIdentifier = firstCandidate.identifier
    tapOtherTimesCandidate(firstCandidate, in: app)
    XCTAssertTrue(firstCandidate.isSelected)
    let selectedCandidate = app.descendants(matching: .any)[
      selectedCandidateIdentifier
    ]
    XCTAssertTrue(selectedCandidate.waitForExistence(timeout: 5))
    XCTAssertTrue(selectedCandidate.isSelected)
    let confirmButton = app.buttons["event.creation.confirm"]
    XCTAssertTrue(confirmButton.isEnabled)
    tap(confirmButton, in: app)

    assertDoesNotExist(app.navigationBars["추천 시간"])
    XCTAssertTrue(
      app.navigationBars["캠퍼스 프로젝트"].waitForExistence(timeout: 5)
    )
    let eventRows = elements(
      in: app,
      identifierPrefix: "group.detail.event."
    )
    let createdEventRow = eventRows.firstMatch
    XCTAssertTrue(createdEventRow.waitForExistence(timeout: 5))
    XCTAssertEqual(eventRows.count, 1)
    XCTAssertEqual(createdEventRow.label, title)

    let eventsPrefix = "group.detail.event."
    let eventsIdentifier = createdEventRow.identifier
    XCTAssertTrue(eventsIdentifier.hasPrefix(eventsPrefix))
    let eventIDSuffix = String(eventsIdentifier.dropFirst(eventsPrefix.count))

    app.tabBars.buttons["홈"].tap()
    XCTAssertTrue(app.navigationBars["홈"].waitForExistence(timeout: 5))

    let homeEvent = app.descendants(matching: .any)[
      "home.event.\(eventIDSuffix)"
    ]
    scrollToHittable(homeEvent, in: app)
    XCTAssertEqual(homeEvent.label, title)
    homeEvent.tap()

    XCTAssertTrue(
      app.descendants(matching: .any)[
        "event.detail.\(eventIDSuffix)"
      ].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
    let owned = app.descendants(matching: .any)["event.detail.owned"]
    XCTAssertTrue(owned.waitForExistence(timeout: 5))
    XCTAssertEqual(owned.label, "내가 만든 활동")
    let attendance = app.descendants(matching: .any)[
      "event.detail.attendance"
    ]
    assertValue("참여 중", for: attendance)
  }

  @MainActor
  func testSchedulingFormHorizonAndAvailabilityTimelineInteraction() {
    let app = launch(scenario: "empty")

    openDemoGroupDetail(in: app)
    openSchedulingCreation(in: app)

    XCTAssertTrue(
      app.staticTexts["언제까지 만나야 하나요?"]
        .waitForExistence(timeout: 5)
    )
    app.swipeUp()
    let customPreset = app.buttons["event.creation.search-preset.custom"]
    tap(customPreset, in: app)
    XCTAssertTrue(customPreset.isSelected)
    XCTAssertTrue(
      app.descendants(matching: .any)["event.creation.search-custom-end"]
        .waitForExistence(timeout: 5)
    )

    tap(app.buttons["오늘 포함 3일"], in: app)
    let availabilityLink = app.buttons[
      "event.creation.availability-overrides"
    ]
    tap(availabilityLink, in: app)

    XCTAssertTrue(
      app.navigationBars["내 가능 시간 수정"]
        .waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.staticTexts[
        "이 일정에만 적용돼요. 시간을 탭하면 자동 → 가능 → 불가능 순서로 바뀝니다."
      ].waitForExistence(timeout: 5)
    )
    let cell = elements(
      in: app,
      identifierPrefix: "event.creation.availability."
    ).firstMatch
    XCTAssertTrue(cell.waitForExistence(timeout: 5))
    assertValue("일정 자동 반영", for: cell)

    tap(cell, in: app)
    assertValue("직접 가능", for: cell)
    tap(cell, in: app)
    assertValue("직접 불가능", for: cell)
    tap(cell, in: app)
    assertValue("일정 자동 반영", for: cell)
  }

  @MainActor
  func testAppleCalendarFetchFailureOffersExplicitManualFallback() {
    let app = launch(
      scenario: "empty",
      calendarSource: "fetch-failure"
    )

    openDemoGroupDetail(in: app)
    openSchedulingCreation(in: app)

    let titleField = app.textFields["event.creation.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    titleField.tap()
    titleField.typeText("Calendar 실패 테스트")
    titleField.typeText("\n")

    app.swipeUp()
    tap(app.buttons["event.creation.advanced"], in: app)
    XCTAssertTrue(
      app.navigationBars["세부 조건"].waitForExistence(timeout: 5)
    )

    let calendarToggle = app.switches["event.creation.calendar.toggle"]
    XCTAssertTrue(calendarToggle.waitForExistence(timeout: 5))
    // SwiftUI Form의 Toggle은 행 라벨이 아니라 트레일링 스위치에만 반응하므로
    // 요소 중앙 대신 스위치가 있는 오른쪽 끝을 탭한다.
    calendarToggle
      .coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
      .tap()
    XCTAssertTrue(
      app.staticTexts["다음 계산에 Calendar 반영"]
        .waitForExistence(timeout: 5)
    )

    app.navigationBars["세부 조건"].buttons["일정 만들기"].tap()
    tap(app.buttons["event.creation.find"], in: app)

    XCTAssertTrue(
      app.navigationBars["Calendar 확인 필요"]
        .waitForExistence(timeout: 10)
    )
    let fallback = app.buttons["event.creation.calendar.fallback"]
    XCTAssertTrue(fallback.waitForExistence(timeout: 5))
    fallback.tap()

    XCTAssertTrue(
      app.navigationBars["추천 시간"].waitForExistence(timeout: 10)
    )
    XCTAssertTrue(
      app.buttons["event.creation.calendar.retry"]
        .waitForExistence(timeout: 5)
    )
  }

  @MainActor
  func testEventCreationNoCandidatesPreservesDraftAndCancels() {
    let title = "후보 없는 UI 활동"
    let app = launch(scenario: "no-candidates")

    openDemoGroupDetail(in: app)
    openSchedulingCreation(in: app)

    let titleField = app.textFields["event.creation.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 10))
    titleField.tap()
    titleField.typeText(title)
    titleField.typeText("\n")
    tap(app.buttons["event.creation.find"], in: app)

    XCTAssertTrue(
      app.navigationBars["가능한 시간"].waitForExistence(timeout: 15)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)["event.creation.no-candidates"]
        .waitForExistence(timeout: 10)
    )
    XCTAssertTrue(
      app.staticTexts["가능한 시간이 없어요"]
        .waitForExistence(timeout: 10)
    )
    XCTAssertTrue(
      app.staticTexts["참가자 전원이 가능한 시간이 없어요."]
        .waitForExistence(timeout: 10)
    )

    let otherTimesToggle = app.buttons[
      "event.creation.other-times.toggle"
    ]
    XCTAssertTrue(otherTimesToggle.waitForExistence(timeout: 5))
    tap(otherTimesToggle, in: app)
    XCTAssertTrue(
      app.staticTexts["날짜별 가능 시간"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      elements(
        in: app,
        identifierPrefix: "event.creation.other-times.candidate."
      ).firstMatch.waitForExistence(timeout: 5)
    )

    tap(app.buttons["event.creation.modify"], in: app)

    XCTAssertTrue(
      app.navigationBars["일정 만들기"].waitForExistence(timeout: 10)
    )
    XCTAssertTrue(titleField.waitForExistence(timeout: 10))
    assertValue(title, for: titleField)
    tap(app.buttons["event.creation.cancel"], in: app)

    assertDoesNotExist(
      app.navigationBars["일정 만들기"],
      timeout: 10
    )
    let matchingRows = elements(
      in: app,
      identifierPrefix: "group.detail.event."
    ).matching(NSPredicate(format: "label == %@", title))
    XCTAssertEqual(matchingRows.count, 0)
    XCTAssertFalse(app.staticTexts[title].exists)

    XCTAssertTrue(
      app.descendants(matching: .any)["group.detail.content"]
        .waitForExistence(timeout: 10)
    )
    let coordinatingTitle = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
        "group.detail.session.",
        "group.detail.session.cancel."
      )
    ).firstMatch
    XCTAssertTrue(coordinatingTitle.waitForExistence(timeout: 10))
    assertLabel("[일정 조율 중] \(title)", for: coordinatingTitle)
    tap(coordinatingTitle, in: app)

    XCTAssertTrue(
      app.navigationBars["일정 만들기"].waitForExistence(timeout: 10)
    )
    XCTAssertTrue(titleField.waitForExistence(timeout: 10))
    assertValue(title, for: titleField)
    tap(app.buttons["event.creation.cancel"], in: app)

    // row는 sheet 뒤에서도 exists == true이므로 존재 확인만으로는
    // 다음 탭이 안전한지 알 수 없다. sheet 해제를 먼저 확인한 뒤,
    // List cell의 재개 action과 분리된 취소 button을 탭한다.
    assertDoesNotExist(app.navigationBars["일정 만들기"], timeout: 10)
    XCTAssertTrue(coordinatingTitle.waitForExistence(timeout: 10))
    tap(app.buttons["세션 취소"], in: app)
    assertDoesNotExist(
      coordinatingTitle,
      timeout: 10,
      diagnosingIn: app,
      diagnosticName: "조율 세션 row"
    )
  }

  @MainActor
  func testCreatorEditsKeepsThenReschedulesCandidateAndCancelsEvent() {
    let app = launch(scenario: "standard")
    openDemoEventDetail(in: app)

    openEventMoreMenu(in: app)
    tap(app.buttons["event.detail.edit"], in: app)
    XCTAssertTrue(
      app.navigationBars["활동 정보 수정"].waitForExistence(timeout: 5)
    )
    let titleField = app.textFields["event.edit.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    replaceText(in: titleField, with: "수정된 프로젝트 킥오프")
    tap(app.buttons["event.edit.save"], in: app)

    assertDoesNotExist(app.navigationBars["활동 정보 수정"])
    let updatedTitle = app.staticTexts["수정된 프로젝트 킥오프"]
    for _ in 0..<6 where !updatedTitle.exists {
      app.swipeDown()
    }
    XCTAssertTrue(
      updatedTitle.waitForExistence(timeout: 5)
    )

    openEventMoreMenu(in: app)
    tap(app.buttons["event.detail.reschedule"], in: app)
    XCTAssertTrue(
      app.navigationBars["시간 다시 정하기"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)["event.reschedule.form"]
        .waitForExistence(timeout: 5)
    )
    let participant = app.descendants(matching: .any)[
      "event.reschedule.participants.00000000-0000-4000-8000-000000000001"
    ]
    assertValue("참가자", for: participant)
    XCTAssertFalse(app.textFields["event.creation.title"].exists)
    tap(app.buttons["event.reschedule.find"], in: app)

    XCTAssertTrue(
      app.descendants(matching: .any)["event.reschedule.recommendations"]
        .waitForExistence(timeout: 5)
    )
    tap(app.buttons["event.reschedule.cancel"], in: app)
    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
    )

    openEventMoreMenu(in: app)
    tap(app.buttons["event.detail.reschedule"], in: app)
    XCTAssertTrue(
      app.descendants(matching: .any)["event.reschedule.form"]
        .waitForExistence(timeout: 5)
    )
    tap(app.buttons["event.reschedule.find"], in: app)
    XCTAssertTrue(
      app.descendants(matching: .any)["event.reschedule.recommendations"]
        .waitForExistence(timeout: 5)
    )
    let baseline = app.buttons["event.reschedule.baseline"]
    tap(baseline, in: app)
    XCTAssertTrue(baseline.isSelected)
    let baselineAccessibility = [
      baseline.label,
      baseline.value as? String ?? "",
    ].joined(separator: ", ")
    XCTAssertFalse(baselineAccessibility.contains("가능"))
    let confirm = app.buttons["event.reschedule.confirm"]
    XCTAssertTrue(confirm.isEnabled)
    tap(confirm, in: app)

    assertDoesNotExist(app.navigationBars["추천 시간"])
    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
    )
    for _ in 0..<6 where !updatedTitle.exists {
      app.swipeDown()
    }
    XCTAssertTrue(
      updatedTitle.waitForExistence(timeout: 5)
    )

    openEventMoreMenu(in: app)
    tap(app.buttons["event.detail.reschedule"], in: app)
    XCTAssertTrue(
      app.navigationBars["시간 다시 정하기"].waitForExistence(timeout: 5)
    )
    tap(app.buttons["event.reschedule.find"], in: app)
    XCTAssertTrue(
      app.descendants(matching: .any)["event.reschedule.recommendations"]
        .waitForExistence(timeout: 10)
    )

    let rescheduleCandidate = elements(
      in: app,
      identifierPrefix: "event.reschedule.candidate."
    ).firstMatch
    XCTAssertTrue(rescheduleCandidate.waitForExistence(timeout: 5))
    let rescheduledInterval = rescheduleCandidate.label
    tap(rescheduleCandidate, in: app)
    XCTAssertTrue(rescheduleCandidate.isSelected)

    let rescheduleConfirm = app.buttons["event.reschedule.confirm"]
    XCTAssertEqual(rescheduleConfirm.label, "이 시간으로 변경")
    tap(rescheduleConfirm, in: app)

    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
    )
    let rescheduledIntervalText = app.staticTexts[rescheduledInterval]
    for _ in 0..<6 where !rescheduledIntervalText.exists {
      app.swipeDown()
    }
    XCTAssertTrue(
      rescheduledIntervalText.waitForExistence(timeout: 5)
    )

    openEventMoreMenu(in: app)
    tap(app.buttons["event.detail.cancel"], in: app)
    let confirmCancel = app.buttons["event.detail.cancel.confirm"].firstMatch
    XCTAssertTrue(confirmCancel.waitForExistence(timeout: 5))
    confirmCancel.tap()

    XCTAssertTrue(
      app.descendants(matching: .any)["event.detail.cancelled"]
        .waitForExistence(timeout: 5)
    )
    XCTAssertFalse(app.buttons["event.detail.edit"].exists)
    XCTAssertFalse(app.buttons["event.detail.reschedule"].exists)
    XCTAssertFalse(app.buttons["event.detail.cancel"].exists)
    XCTAssertFalse(app.buttons["event.detail.more"].exists)
    XCTAssertFalse(app.buttons["event.detail.participation.join"].exists)
    XCTAssertFalse(app.buttons["event.detail.participation.leave"].exists)
    XCTAssertFalse(app.buttons["event.detail.waitlist.join"].exists)
  }

  @MainActor
  func testScheduleCreateEditDeleteFlow() {
    let app = launch(scenario: "empty")
    app.tabBars.buttons["시간표"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.empty"]
        .waitForExistence(timeout: 5)
    )

    let addButton = app.buttons["schedule.add"]
    XCTAssertTrue(addButton.waitForExistence(timeout: 5))
    addButton.tap()
    app.buttons["schedule.add.single"].tap()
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
  func testPersistedScheduleSurvivesRelaunchWithoutSeedMerge() {
    let storeID = UUID().uuidString.lowercased()
    let persistedTitle = "영속 UI 일정"
    let app = launchPersistence(
      scenario: "empty",
      storeID: storeID
    )

    XCTAssertTrue(app.navigationBars["홈"].waitForExistence(timeout: 10))
    app.tabBars.buttons["시간표"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["schedule.empty"]
        .waitForExistence(timeout: 5)
    )
    tap(app.buttons["schedule.add"], in: app)
    tap(app.buttons["schedule.add.single"], in: app)

    let titleField = app.textFields["schedule.form.title"]
    XCTAssertTrue(titleField.waitForExistence(timeout: 5))
    titleField.tap()
    titleField.typeText(persistedTitle)
    tap(app.buttons["schedule.form.save"], in: app)
    XCTAssertTrue(
      app.buttons[persistedTitle].waitForExistence(timeout: 5)
    )
    app.terminate()

    let relaunchedApp = launchPersistence(
      scenario: "standard",
      storeID: storeID
    )
    XCTAssertTrue(
      relaunchedApp.navigationBars["홈"].waitForExistence(timeout: 10)
    )
    relaunchedApp.tabBars.buttons["시간표"].tap()
    XCTAssertTrue(
      relaunchedApp.buttons[persistedTitle]
        .waitForExistence(timeout: 5)
    )
    assertDoesNotExist(relaunchedApp.buttons["자료구조"])

    relaunchedApp.tabBars.buttons["홈"].tap()
    scrollToHittable(
      relaunchedApp.descendants(matching: .any)["home.upcoming.empty"],
      in: relaunchedApp
    )
    assertDoesNotExist(
      relaunchedApp.descendants(matching: .any)[
        "home.event.00000000-0000-4000-8000-000000000030"
      ]
    )
  }

  @MainActor
  func testCorruptPersistenceRequiresResetAndReopensReady() {
    assertPersistenceRecoveryResetAndRelaunch(
      fixture: "corrupt",
      expectedTitle: "저장된 데이터를 열 수 없어요",
      expectedKind: "corrupt"
    )
  }

  @MainActor
  func testUnsupportedPersistenceRequiresResetAndReopensReady() {
    assertPersistenceRecoveryResetAndRelaunch(
      fixture: "unsupported",
      expectedTitle: "앱 업데이트가 필요해요",
      expectedKind: "unsupported-version-999"
    )
  }

  @MainActor
  func testLegacyPersistenceRequiresResetAndReopensReady() {
    assertPersistenceRecoveryResetAndRelaunch(
      fixture: "legacy",
      expectedTitle: "이전 개발 데이터를 열 수 없어요",
      expectedKind: "unsupported-version-1"
    )
  }

  @MainActor
  private func launch(
    scenario: String,
    appearance: String? = nil,
    calendarSource: String? = nil,
    contentSizeCategory: String? = nil
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-testing"]
    if let contentSizeCategory {
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName", contentSizeCategory,
      ]
    }
    if let appearance {
      app.launchEnvironment["MOYEOBA_APPEARANCE"] = appearance.lowercased()
    }
    if let calendarSource {
      app.launchEnvironment["MOYEOBA_CALENDAR_SOURCE"] = calendarSource
    }
    app.launchEnvironment["MOYEOBA_SCENARIO"] = scenario
    app.launch()

    XCTAssertTrue(
      app.wait(for: .runningForeground, timeout: 5)
    )
    return app
  }

  @MainActor
  private func launchPersistence(
    scenario: String,
    storeID: String,
    fixture: String? = nil,
    appearance: String? = nil
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-testing-persistence"]
    app.launchEnvironment["MOYEOBA_SCENARIO"] = scenario
    app.launchEnvironment["MOYEOBA_STORE_ID"] = storeID
    if let fixture {
      app.launchEnvironment["MOYEOBA_STORE_FIXTURE"] = fixture
    }
    if let appearance {
      app.launchEnvironment["MOYEOBA_APPEARANCE"] = appearance.lowercased()
    }
    app.launch()

    XCTAssertTrue(
      app.wait(for: .runningForeground, timeout: 5)
    )
    return app
  }

  @MainActor
  private func assertPersistenceRecoveryResetAndRelaunch(
    fixture: String,
    expectedTitle: String,
    expectedKind: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    let storeID = UUID().uuidString.lowercased()
    let app = launchPersistence(
      scenario: "empty",
      storeID: storeID,
      fixture: fixture
    )

    let recoveryScreen = app.descendants(matching: .any)["recovery.screen"]
    XCTAssertTrue(
      recoveryScreen.waitForExistence(timeout: 10),
      file: file,
      line: line
    )
    XCTAssertTrue(
      app.staticTexts[expectedTitle].waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    let recoveryKind = app.staticTexts["recovery.kind"]
    XCTAssertTrue(
      recoveryKind.waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    XCTAssertEqual(recoveryKind.label, expectedKind, file: file, line: line)

    let resetButton = app.buttons["앱 데이터 초기화"].firstMatch
    XCTAssertTrue(
      resetButton.waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    XCTAssertTrue(resetButton.isHittable, file: file, line: line)
    resetButton.tap()
    let confirmReset = app.buttons["recovery.reset.confirm"].firstMatch
    XCTAssertTrue(
      confirmReset.waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    confirmReset.tap()
    XCTAssertTrue(
      app.navigationBars["홈"].waitForExistence(timeout: 10),
      file: file,
      line: line
    )
    scrollToHittable(
      app.descendants(matching: .any)["home.upcoming.empty"],
      in: app,
      file: file,
      line: line
    )
    app.terminate()

    let relaunchedApp = launchPersistence(
      scenario: "standard",
      storeID: storeID,
      fixture: fixture
    )
    XCTAssertTrue(
      relaunchedApp.navigationBars["홈"].waitForExistence(timeout: 10),
      file: file,
      line: line
    )
    assertDoesNotExist(
      relaunchedApp.descendants(matching: .any)["recovery.screen"],
      file: file,
      line: line
    )
    scrollToHittable(
      relaunchedApp.descendants(matching: .any)["home.upcoming.empty"],
      in: relaunchedApp,
      file: file,
      line: line
    )
    assertDoesNotExist(
      relaunchedApp.tabBars.buttons["모임"],
      file: file,
      line: line
    )
  }

  @MainActor
  private func openDemoEventDetail(in app: XCUIApplication) {
    let event = app.descendants(matching: .any)[
      "home.event.00000000-0000-4000-8000-000000000030"
    ]
    scrollToHittable(event, in: app)
    event.tap()
    XCTAssertTrue(
      app.navigationBars["활동 상세"].waitForExistence(timeout: 5)
    )
    XCTAssertTrue(
      app.descendants(matching: .any)[
        "event.detail.00000000-0000-4000-8000-000000000030"
      ].waitForExistence(timeout: 5)
    )
  }

  @MainActor
  private func openDemoGroupDetail(in app: XCUIApplication) {
    app.tabBars.buttons["그룹"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["group.detail.content"]
        .waitForExistence(timeout: 5)
    )
  }

  @MainActor
  private func openActivityCreation(in app: XCUIApplication) {
    tap(app.buttons["group.detail.add"], in: app)
    tap(app.buttons["group.detail.add.activity"], in: app)
  }

  @MainActor
  private func openSchedulingCreation(in app: XCUIApplication) {
    tap(app.buttons["group.detail.add"], in: app)
    tap(app.buttons["group.detail.add.scheduling"], in: app)
  }

  @MainActor
  private func openEventMoreMenu(in app: XCUIApplication) {
    tap(app.buttons["event.detail.more"], in: app)
    XCTAssertTrue(
      app.buttons["event.detail.share"].waitForExistence(timeout: 5)
    )
  }

  @MainActor
  private func elements(
    in app: XCUIApplication,
    identifierPrefix: String
  ) -> XCUIElementQuery {
    app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@",
        identifierPrefix
      )
    )
  }

  @MainActor
  private func tap(
    _ element: XCUIElement,
    in app: XCUIApplication,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    scrollToHittable(element, in: app, file: file, line: line)
    element.tap()
  }

  @MainActor
  private func tapOtherTimesCandidate(
    _ candidate: XCUIElement,
    in app: XCUIApplication,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    let confirm = app.buttons["event.creation.confirm"]
    XCTAssertTrue(candidate.waitForExistence(timeout: 5), file: file, line: line)
    XCTAssertTrue(confirm.waitForExistence(timeout: 5), file: file, line: line)
    for _ in 0..<6 where candidate.frame.midY >= confirm.frame.minY - 12 {
      app.swipeUp()
    }
    XCTAssertTrue(candidate.isHittable, file: file, line: line)
    XCTAssertLessThan(candidate.frame.midY, confirm.frame.minY - 12, file: file, line: line)
    candidate.tap()
  }

  @MainActor
  private func scrollToHittable(
    _ element: XCUIElement,
    in app: XCUIApplication,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    for _ in 0..<6 where !element.exists || !element.isHittable {
      app.swipeUp()
    }
    XCTAssertTrue(
      element.waitForExistence(timeout: 2),
      file: file,
      line: line
    )
    XCTAssertTrue(element.isHittable, file: file, line: line)
  }

  @MainActor
  private func keepScreenshot(
    named name: String,
    from app: XCUIApplication
  ) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  @MainActor
  private func assertValue(
    _ value: String,
    for element: XCUIElement,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertTrue(
      element.waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", value),
      object: element
    )
    let result = XCTWaiter.wait(for: [expectation], timeout: 5)
    XCTAssertEqual(
      result,
      .completed,
      result == .completed
        ? ""
        : "기대 value=\(value), 실제 value=\(element.value ?? "nil")",
      file: file,
      line: line
    )
  }

  @MainActor
  private func assertLabel(
    _ label: String,
    for element: XCUIElement,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertTrue(
      element.waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label == %@", label),
      object: element
    )
    let result = XCTWaiter.wait(for: [expectation], timeout: 5)
    XCTAssertEqual(
      result,
      .completed,
      result == .completed
        ? ""
        : "기대 label=\(label), 실제 label=\(element.label)",
      file: file,
      line: line
    )
  }

  @MainActor
  private func averageLuminance(of screenshot: XCUIScreenshot) throws
    -> Double
  {
    let image = try XCTUnwrap(CIImage(image: screenshot.image))
    let filter = try XCTUnwrap(CIFilter(name: "CIAreaAverage"))
    filter.setValue(image, forKey: kCIInputImageKey)
    filter.setValue(
      CIVector(cgRect: image.extent),
      forKey: kCIInputExtentKey
    )
    let outputImage = try XCTUnwrap(filter.outputImage)
    var pixel = [UInt8](repeating: 0, count: 4)
    CIContext().render(
      outputImage,
      toBitmap: &pixel,
      rowBytes: 4,
      bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
      format: .RGBA8,
      colorSpace: CGColorSpaceCreateDeviceRGB()
    )

    return
      ((0.2126 * Double(pixel[0]))
      + (0.7152 * Double(pixel[1]))
      + (0.0722 * Double(pixel[2]))) / 255
  }

  @MainActor
  private func assertValueContains(
    _ value: String,
    for element: XCUIElement,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertTrue(
      element.waitForExistence(timeout: 5),
      file: file,
      line: line
    )
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value CONTAINS %@", value),
      object: element
    )
    XCTAssertEqual(
      XCTWaiter.wait(for: [expectation], timeout: 5),
      .completed,
      file: file,
      line: line
    )
  }

  // 원격 gate의 진단 step은 xcresult test tree만 출력하므로 screenshot이나
  // activity는 log에 남지 않는다. 사라지지 않은 이유를 원격에서도 구분하려면
  // 상태 요약이 실패 message 본문에 들어가야 한다.
  @MainActor
  private func assertDoesNotExist(
    _ element: XCUIElement,
    timeout: TimeInterval = 5,
    diagnosingIn app: XCUIApplication? = nil,
    diagnosticName: String = "element",
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == false"),
      object: element
    )
    let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
    var message = ""
    if result != .completed, let app {
      message = disappearanceDiagnostics(
        for: element,
        named: diagnosticName,
        in: app
      )
    }
    XCTAssertEqual(
      result,
      .completed,
      message,
      file: file,
      line: line
    )
  }

  @MainActor
  private func disappearanceDiagnostics(
    for element: XCUIElement,
    named name: String,
    in app: XCUIApplication
  ) -> String {
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "\(name) 미삭제 시점 화면"
    screenshot.lifetime = .keepAlways
    add(screenshot)

    let cancellationAlert = app.alerts["세션을 취소하지 못했어요"]
    let alertState: String
    if cancellationAlert.exists {
      alertState = "취소 실패 alert 있음"
    } else if app.alerts.count > 0 {
      alertState = "다른 alert 있음(\(app.alerts.firstMatch.label))"
    } else {
      alertState = "alert 없음"
    }
    let cancelButtons = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "identifier BEGINSWITH %@",
        "group.detail.session.cancel."
      )
    ).count

    return """
      \(name)이(가) 사라지지 않음. \(alertState), \
      element.exists=\(element.exists), \
      element.isHittable=\(element.isHittable), \
      element.label=\(element.label), \
      남은 세션 취소 button=\(cancelButtons)
      """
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
