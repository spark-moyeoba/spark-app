import Foundation
import SwiftUI
import UIKit
import XCTest

@testable import Moyeoba

final class ScheduleTabTests: XCTestCase {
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
