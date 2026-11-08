import Foundation
import SwiftUI
import UIKit
import XCTest

@testable import Moyeoba

final class ScheduleTabTests: XCTestCase {
  func testRollingSevenDaysCrossesMonthAndWeekHoursExpandForEvents() throws {
    let calendar = MoyeobaTime.seoulCalendar()
    let today = calendar.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 23))!
    let days = CalendarPage.nextSevenDays(from: today)
    XCTAssertEqual(days.count, 7)
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(days.first!), "2026-03-30")
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(days.last!), "2026-04-05")
    XCTAssertEqual(CalendarPage.sevenDayTitle(from: today), "2026년 3월 30일 – 4월 5일")
    let tomorrow = CalendarPage.adding(.day, value: 1, to: today)
    let previousDay = calendar.startOfDay(for: today)
    XCTAssertEqual(
      HomeCalendarSelection.validDate(previousDay, for: tomorrow),
      calendar.startOfDay(for: tomorrow))
    let selectedLater = CalendarPage.adding(.day, value: 2, to: today)
    XCTAssertEqual(HomeCalendarSelection.validDate(selectedLater, for: tomorrow), selectedLater)
    XCTAssertEqual(CalendarPage.visibleHours([], inWeekOf: today), 8..<18)
    let early = try schedule(
      id: uuid(901), ownerID: DemoCatalog.standard.currentUser.id,
      title: "이른 일정", start: date(hour: 6, minute: 30), end: date(hour: 7))
    let late = try schedule(
      id: uuid(902), ownerID: DemoCatalog.standard.currentUser.id,
      title: "늦은 일정", start: date(hour: 18), end: date(hour: 20, minute: 30))
    XCTAssertEqual(CalendarPage.visibleHours([early, late], inWeekOf: date(hour: 9)), 6..<21)
    XCTAssertEqual(CalendarPage.visibleHours([early, late], inWeekOf: today), 8..<18)
    let export = CalendarExportDraft(schedule: early)
    XCTAssertEqual(export.title, early.title)
    XCTAssertEqual(export.start, early.start)
    XCTAssertEqual(export.end, early.end)
    let shared = ScheduleShareText.text(for: early)
    XCTAssertTrue(shared.contains("2026-03-02 06:30 KST"))
    XCTAssertTrue(shared.contains("2026-03-02 07:00 KST"))
  }

  func testCalendarUsesMondayWeeksAndHandlesLeapMonthAndSeoulMidnight() throws {
    let calendar = MoyeobaTime.seoulCalendar()
    let leapDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2028, month: 2, day: 29)))
    let month = CalendarPage.monthDays(containing: leapDay)
    XCTAssertEqual(month.compactMap { $0 }.count, 29)
    XCTAssertEqual(month.prefix(while: { $0 == nil }).count, 1)
    let week = CalendarPage.weekDays(containing: leapDay)
    XCTAssertEqual(calendar.component(.weekday, from: week[0]), 2)
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(week[0]), "2028-02-28")
    let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 3)))
    XCTAssertFalse(
      CalendarPage.overlapsDay(
        start: midnight.addingTimeInterval(-3600), end: midnight, day: midnight))
    XCTAssertTrue(
      CalendarPage.overlapsDay(
        start: midnight.addingTimeInterval(-3600), end: midnight.addingTimeInterval(1),
        day: midnight))
  }

  func testWeeklyDraftExpandsSelectedDaysWithinInclusivePeriod() throws {
    let start = date(hour: 9, minute: 30)  // Monday, Seoul
    let until = CalendarPage.adding(.day, value: 9, to: start)  // Following Wednesday
    let draft = ScheduleFormDraft(
      title: "정기 수업", start: start, end: date(hour: 10, minute: 30),
      repeatUntil: until, weekdays: [2, 4]
    )
    let inputs = try draft.repeatedInputs()
    XCTAssertEqual(
      inputs.map { MoyeobaDateText.dateIdentifier($0.start) },
      [
        "2026-03-02", "2026-03-04", "2026-03-09", "2026-03-11",
      ])
    XCTAssertTrue(inputs.allSatisfy { $0.end.timeIntervalSince($0.start) == 3600 })
    XCTAssertTrue(
      inputs.allSatisfy { MoyeobaTime.seoulCalendar().component(.hour, from: $0.start) == 9 })
  }

  func testWeeklyDraftRejectsEmptyWeekdaysInvalidRangeAndOvernightTimes() throws {
    var draft = ScheduleFormDraft(
      title: "수업", start: date(hour: 9), end: date(hour: 10),
      repeatUntil: date(hour: 10), weekdays: []
    )
    XCTAssertThrowsError(try draft.repeatedInputs()) {
      XCTAssertEqual($0 as? ScheduleFormValidationError, .noRepeatDays)
    }
    draft.weekdays = [3]  // Tuesday is outside the one-day Monday range.
    XCTAssertThrowsError(try draft.repeatedInputs())
    draft.weekdays = [2]
    draft.repeatUntil = CalendarPage.adding(.day, value: 366, to: draft.start)
    XCTAssertThrowsError(try draft.repeatedInputs()) {
      XCTAssertEqual($0 as? ScheduleFormValidationError, .invalidRepeatRange)
    }
    draft.repeatUntil = draft.start.addingTimeInterval(-86400)
    XCTAssertThrowsError(try draft.repeatedInputs())
    draft.repeatUntil = draft.start
    draft.end = draft.start.addingTimeInterval(86400)
    XCTAssertThrowsError(try draft.repeatedInputs()) {
      XCTAssertEqual($0 as? ScheduleFormValidationError, .invalidRepeatInterval)
    }
  }

  @MainActor
  func testIndependentOverlapClustersUseTheirOwnWidth() throws {
    let owner = DemoCatalog.standard.currentUser.id
    let blocks = try [(9, 11), (10, 12), (15, 16)].enumerated().map { index, hours in
      try ScheduleBlock(
        id: uuid(980 + index), ownerID: owner, title: "일정",
        start: date(hour: hours.0, minute: 0), end: date(hour: hours.1, minute: 0)
      )
    }
    let placements = ScheduleDayPlacement.layout(blocks, on: blocks[0].start)
    XCTAssertEqual(placements.map(\.laneCount), [2, 2, 1])
    XCTAssertEqual(placements.map(\.lane), [0, 1, 0])
  }

  @MainActor
  func testRepeatedCreationPersistsOccurrencesAndAllowsOverlappingExtraSchedule() async throws {
    let owner = DemoCatalog.standard.currentUser.id
    let repository = try InMemoryScheduleRepository(
      currentUserID: owner, uuidGenerator: .deterministic([uuid(951), uuid(952), uuid(953)])
    )
    let model = ScheduleTabModel(
      currentUserID: owner, scheduleRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await model.reload()
    model.presentCreate()
    model.draft.title = "  정기 수업  "
    model.setWeeklyRepeat(true)
    model.draft.repeatUntil = CalendarPage.adding(.day, value: 7, to: model.draft.start)
    await model.savePresentedSchedule()
    XCTAssertNil(model.editorSelection)
    var snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.currentUserSchedules.map(\.title), ["정기 수업", "정기 수업"])
    let first = try XCTUnwrap(snapshot.currentUserSchedules.first)
    model.presentCreate(at: first.start)
    XCTAssertNil(model.draft.repeatUntil)
    model.draft.title = "별도 일정"
    await model.savePresentedSchedule()
    snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.currentUserSchedules.count, 3)
    let placements = ScheduleDayPlacement.layout(snapshot.currentUserSchedules, on: first.start)
    XCTAssertEqual(Set(placements.map(\.lane)).count, 2)
    model.presentEdit(scheduleID: first.id)
    await model.deletePresentedSchedule()
    snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.currentUserSchedules.count, 2)
    XCTAssertEqual(snapshot.currentUserSchedules.filter { $0.title == "정기 수업" }.count, 1)
  }

  @MainActor
  func testCRUDUsesCurrentUserAndReloadsEveryMutation() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let created = try schedule(
      id: uuid(600),
      ownerID: currentUserID,
      title: "새 일정",
      start: date(hour: 9, minute: 30),
      end: date(hour: 10, minute: 30)
    )
    let updated = try schedule(
      id: created.id,
      ownerID: currentUserID,
      title: "수정 일정",
      start: date(hour: 11),
      end: date(hour: 12)
    )
    let repository = RecordingScheduleRepository(
      snapshots: [
        .success(snapshot(schedules: [])),
        .success(snapshot(schedules: [created])),
        .success(snapshot(schedules: [updated])),
        .success(snapshot(schedules: [])),
      ],
      createResult: .success(created),
      updateResult: .success(updated)
    )
    let model = ScheduleTabModel(
      currentUserID: currentUserID,
      scheduleRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    model.presentCreate()
    XCTAssertEqual(model.draft.start, date(hour: 9, minute: 30))
    XCTAssertEqual(model.draft.end, date(hour: 10, minute: 30))
    model.draft.title = "  새 일정  "
    await model.savePresentedSchedule()

    XCTAssertNil(model.editorSelection)
    XCTAssertEqual(model.phase, .loaded([created]))

    model.presentEdit(scheduleID: created.id)
    model.draft = ScheduleFormDraft(
      title: "수정 일정",
      start: updated.start,
      end: updated.end
    )
    await model.savePresentedSchedule()

    XCTAssertNil(model.editorSelection)
    XCTAssertEqual(model.phase, .loaded([updated]))

    model.presentEdit(scheduleID: updated.id)
    await model.deletePresentedSchedule()

    XCTAssertNil(model.editorSelection)
    XCTAssertEqual(model.phase, .loaded([]))
    XCTAssertEqual(
      repository.calls,
      [
        .snapshot([]),
        .create(
          ScheduleBlockInput(
            title: "새 일정",
            start: created.start,
            end: created.end
          ),
          currentUserID
        ),
        .snapshot([]),
        .update(
          created.id,
          ScheduleBlockInput(
            title: updated.title,
            start: updated.start,
            end: updated.end
          ),
          currentUserID
        ),
        .snapshot([]),
        .delete(updated.id, currentUserID),
        .snapshot([]),
      ]
    )
  }

  @MainActor
  func testInvalidDraftsDoNotMutateOrConsumeGeneratedID() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let generatedID = uuid(610)
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([generatedID])
    )
    let model = ScheduleTabModel(
      currentUserID: currentUserID,
      scheduleRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await model.reload()
    model.presentCreate()

    model.draft.title = "   "
    await model.savePresentedSchedule()
    XCTAssertEqual(model.validationError, .emptyTitle)
    XCTAssertEqual(model.editorSelection, .create)

    model.draft.title = "Valid"
    model.draft.end = model.draft.start
    await model.savePresentedSchedule()
    XCTAssertEqual(model.validationError, .invalidInterval)
    XCTAssertEqual(model.editorSelection, .create)

    model.draft.end = model.draft.start.addingTimeInterval(-60)
    await model.savePresentedSchedule()
    XCTAssertEqual(model.validationError, .invalidInterval)

    model.draft.end = model.draft.start.addingTimeInterval(60 * 60)
    await model.savePresentedSchedule()

    guard case .loaded(let schedules) = model.phase else {
      return XCTFail("Expected a loaded schedule snapshot")
    }
    XCTAssertEqual(schedules.map(\.id), [generatedID])
    XCTAssertNil(model.editorSelection)
  }

  @MainActor
  func testReloadFailureCanRecoverToEmptyState() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let repository = RecordingScheduleRepository(
      snapshots: [
        .failure(ScheduleTabTestError.loadFailed),
        .success(snapshot(schedules: [])),
      ]
    )
    let model = ScheduleTabModel(
      currentUserID: currentUserID,
      scheduleRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let loadingImage = renderedContent(for: model)
    let loadingData = try XCTUnwrap(loadingImage.pngData())

    await model.reload()
    XCTAssertEqual(model.phase, .failed)
    let failureImage = renderedContent(for: model)
    let failureData = try XCTUnwrap(failureImage.pngData())
    XCTAssertNotEqual(loadingData, failureData)

    let loadingAttachment = XCTAttachment(image: loadingImage)
    loadingAttachment.name = "Schedule loading state"
    loadingAttachment.lifetime = .keepAlways
    add(loadingAttachment)
    let failureAttachment = XCTAttachment(image: failureImage)
    failureAttachment.name = "Schedule repository error state"
    failureAttachment.lifetime = .keepAlways
    add(failureAttachment)

    await model.reload()
    XCTAssertEqual(model.phase, .loaded([]))
    XCTAssertEqual(repository.calls, [.snapshot([]), .snapshot([])])
  }

  @MainActor
  private func renderedContent(for model: ScheduleTabModel) -> UIImage {
    let bounds = CGRect(x: 0, y: 0, width: 390, height: 844)
    let controller = UIHostingController(
      rootView: ScheduleTabContent(model: model)
        .environment(\.colorScheme, .light)
    )
    controller.view.bounds = bounds
    controller.view.backgroundColor = .systemBackground
    controller.view.setNeedsLayout()
    controller.view.layoutIfNeeded()

    return UIGraphicsImageRenderer(bounds: bounds).image { _ in
      controller.view.drawHierarchy(in: bounds, afterScreenUpdates: true)
    }
  }

  @MainActor
  func testMutationFailureKeepsLoadedListAndDraft() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let existing = try XCTUnwrap(DemoScenarios.standard.schedules.first)
    let repository = RecordingScheduleRepository(
      snapshots: [.success(snapshot(schedules: [existing]))],
      createResult: .failure(ScheduleTabTestError.saveFailed)
    )
    let model = ScheduleTabModel(
      currentUserID: currentUserID,
      scheduleRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await model.reload()
    model.presentCreate()
    model.draft.title = "보존할 입력"

    await model.savePresentedSchedule()

    XCTAssertEqual(model.phase, .loaded([existing]))
    XCTAssertEqual(model.editorSelection, .create)
    XCTAssertEqual(model.draft.title, "보존할 입력")
    XCTAssertEqual(model.mutationFailure, .saveFailed)
    XCTAssertEqual(repository.calls.count, 2)
    XCTAssertEqual(repository.calls.first, .snapshot([]))
  }

  @MainActor
  func testDeleteFailureMapsRepositoryErrorsAndPreservesEditor() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let existing = try XCTUnwrap(DemoScenarios.standard.schedules.first)
    let cases: [(error: Error, expected: ScheduleMutationFailure)] = [
      (
        ScheduleRepositoryError.permissionDenied,
        .permissionDenied
      ),
      (
        ScheduleRepositoryError.scheduleNotFound(existing.id),
        .scheduleNotFound
      ),
      (
        ScheduleTabTestError.deleteFailed,
        .deleteFailed
      ),
    ]

    for testCase in cases {
      let repository = RecordingScheduleRepository(
        snapshots: [.success(snapshot(schedules: [existing]))],
        deleteError: testCase.error
      )
      let model = ScheduleTabModel(
        currentUserID: currentUserID,
        scheduleRepository: repository,
        clock: .fixed(MoyeobaTime.testReferenceDate)
      )
      await model.reload()
      model.presentEdit(scheduleID: existing.id)
      let originalDraft = model.draft

      await model.deletePresentedSchedule()

      XCTAssertEqual(model.phase, .loaded([existing]))
      XCTAssertEqual(model.editorSelection, .edit(existing.id))
      XCTAssertEqual(model.draft, originalDraft)
      XCTAssertEqual(model.mutationPhase, .idle)
      XCTAssertEqual(model.mutationFailure, testCase.expected)
      XCTAssertEqual(
        repository.calls,
        [
          .snapshot([]),
          .delete(existing.id, currentUserID),
        ]
      )
    }
  }

  @MainActor
  func testCancelledReloadAfterCommittedMutationDoesNotRestoreStaleList()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let existing = try XCTUnwrap(DemoScenarios.standard.schedules.first)
    let created = try schedule(
      id: uuid(620),
      ownerID: currentUserID,
      title: "새 일정",
      start: date(hour: 13),
      end: date(hour: 14)
    )
    let repository = RecordingScheduleRepository(
      snapshots: [
        .success(snapshot(schedules: [existing])),
        .failure(CancellationError()),
      ],
      createResult: .success(created)
    )
    let model = ScheduleTabModel(
      currentUserID: currentUserID,
      scheduleRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    model.presentCreate()
    model.draft = ScheduleFormDraft(
      title: created.title,
      start: created.start,
      end: created.end
    )
    await model.savePresentedSchedule()

    XCTAssertEqual(model.phase, .failed)
    XCTAssertNil(model.editorSelection)
    XCTAssertEqual(model.mutationPhase, .idle)
    XCTAssertNil(model.mutationFailure)
    XCTAssertEqual(repository.calls.count, 3)
    XCTAssertEqual(repository.calls.last, .snapshot([]))
  }

  func testIntervalIncludesEndDateWhenScheduleCrossesSeoulDay() {
    let calendar = MoyeobaTime.seoulCalendar()
    let start = calendar.date(
      bySettingHour: 23,
      minute: 0,
      second: 0,
      of: MoyeobaTime.testReferenceDate
    )!
    let end = calendar.date(byAdding: .hour, value: 2, to: start)!

    let text = MoyeobaDateText.interval(start: start, end: end)

    XCTAssertTrue(text.contains("3월 2일"))
    XCTAssertTrue(text.contains("3월 3일"))
  }

  private func snapshot(schedules: [ScheduleBlock]) -> ScheduleSnapshot {
    ScheduleSnapshot(
      currentUserID: DemoCatalog.standard.currentUser.id,
      currentUserSchedules: schedules,
      participantBusyIntervals: []
    )
  }

  private func schedule(
    id: UUID,
    ownerID: UUID,
    title: String,
    start: Date,
    end: Date
  ) throws -> ScheduleBlock {
    try ScheduleBlock(
      id: id,
      ownerID: ownerID,
      title: title,
      start: start,
      end: end
    )
  }

  private func date(hour: Int, minute: Int = 0) -> Date {
    MoyeobaTime.seoulCalendar().date(
      bySettingHour: hour,
      minute: minute,
      second: 0,
      of: MoyeobaTime.testReferenceDate
    )!
  }

  private func uuid(_ suffix: Int) -> UUID {
    UUID(
      uuidString: String(
        format: "00000000-0000-4000-8000-%012d",
        suffix
      )
    )!
  }
}

private enum ScheduleTabTestError: Error {
  case deleteFailed
  case loadFailed
  case saveFailed
  case unsupported
}

private enum ScheduleRepositoryCall: Equatable {
  case snapshot(Set<UUID>)
  case create(ScheduleBlockInput, UUID)
  case update(UUID, ScheduleBlockInput, UUID)
  case delete(UUID, UUID)
}

@MainActor
private final class RecordingScheduleRepository: ScheduleRepository {
  private var snapshots: [Result<ScheduleSnapshot, Error>]
  private let createResult: Result<ScheduleBlock, Error>
  private let updateResult: Result<ScheduleBlock, Error>
  private let deleteError: Error?
  private(set) var calls: [ScheduleRepositoryCall] = []

  init(
    snapshots: [Result<ScheduleSnapshot, Error>],
    createResult: Result<ScheduleBlock, Error> = .failure(
      ScheduleTabTestError.unsupported
    ),
    updateResult: Result<ScheduleBlock, Error> = .failure(
      ScheduleTabTestError.unsupported
    ),
    deleteError: Error? = nil
  ) {
    self.snapshots = snapshots
    self.createResult = createResult
    self.updateResult = updateResult
    self.deleteError = deleteError
  }

  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID>
  ) async throws -> ScheduleSnapshot {
    calls.append(.snapshot(participantIDs))
    guard !snapshots.isEmpty else {
      throw ScheduleTabTestError.unsupported
    }
    return try snapshots.removeFirst().get()
  }

  func createBatch(
    _ inputs: [ScheduleBlockInput], actingUserID: UUID
  ) async throws -> [ScheduleBlock] {
    throw ScheduleTabTestError.unsupported
  }

  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    calls.append(.create(input, actingUserID))
    return try createResult.get()
  }

  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    calls.append(.update(id, input, actingUserID))
    return try updateResult.get()
  }

  func delete(id: UUID, actingUserID: UUID) async throws {
    calls.append(.delete(id, actingUserID))
    if let deleteError {
      throw deleteError
    }
  }
}
