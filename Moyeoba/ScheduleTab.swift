import Foundation
import Observation
import SwiftUI

struct ScheduleFormDraft: Equatable {
  var title: String
  var start: Date
  var end: Date
}

enum ScheduleEditorSelection: Identifiable, Equatable {
  enum ID: Hashable {
    case create
    case edit(UUID)
  }

  case create
  case edit(UUID)

  var id: ID {
    switch self {
    case .create:
      .create
    case .edit(let scheduleID):
      .edit(scheduleID)
    }
  }
}

enum ScheduleMutationPhase: Equatable {
  case idle
  case saving
  case deleting
}

enum ScheduleFormValidationError: Error, Equatable {
  case emptyTitle
  case invalidInterval

  var message: String {
    switch self {
    case .emptyTitle:
      "일정 이름을 입력해 주세요."
    case .invalidInterval:
      "종료 시간은 시작 시간보다 늦어야 해요."
    }
  }

  var accessibilityIdentifier: String {
    switch self {
    case .emptyTitle:
      "schedule.form.validation.title"
    case .invalidInterval:
      "schedule.form.validation.interval"
    }
  }
}

enum ScheduleMutationFailure: Equatable {
  case permissionDenied
  case scheduleNotFound
  case saveFailed
  case deleteFailed

  var message: String {
    switch self {
    case .permissionDenied:
      "이 일정은 변경할 수 없어요."
    case .scheduleNotFound:
      "일정을 찾을 수 없어요. 목록을 다시 확인해 주세요."
    case .saveFailed:
      "일정을 저장하지 못했어요. 다시 시도해 주세요."
    case .deleteFailed:
      "일정을 삭제하지 못했어요. 다시 시도해 주세요."
    }
  }
}

@MainActor
@Observable
final class ScheduleTabModel {
  @ObservationIgnored
  private let currentUserID: UUID
  @ObservationIgnored
  private let scheduleRepository: any ScheduleRepository
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private var reloadGeneration = 0

  private(set) var phase: SnapshotPhase<[ScheduleBlock]> = .idle
  private(set) var editorSelection: ScheduleEditorSelection?
  var draft: ScheduleFormDraft
  private(set) var mutationPhase: ScheduleMutationPhase = .idle
  private(set) var validationError: ScheduleFormValidationError?
  private(set) var mutationFailure: ScheduleMutationFailure?

  var isMutating: Bool {
    mutationPhase != .idle
  }

  var canPresentEditor: Bool {
    guard case .loaded = phase else { return false }
    return !isMutating
  }

  init(
    currentUserID: UUID,
    scheduleRepository: any ScheduleRepository,
    clock: AppClock = .system()
  ) {
    self.currentUserID = currentUserID
    self.scheduleRepository = scheduleRepository
    self.clock = clock
    let start = Self.nextHalfHour(after: clock.now())
    draft = ScheduleFormDraft(
      title: "",
      start: start,
      end: start.addingTimeInterval(60 * 60)
    )
  }

  func reload() async {
    await reload(acceptCancelledResult: false)
  }

  func presentCreate() {
    guard canPresentEditor else { return }
    let start = Self.nextHalfHour(after: clock.now())
    draft = ScheduleFormDraft(
      title: "",
      start: start,
      end: start.addingTimeInterval(60 * 60)
    )
    validationError = nil
    mutationFailure = nil
    editorSelection = .create
  }

  func presentEdit(scheduleID: UUID) {
    guard !isMutating,
      case .loaded(let schedules) = phase,
      let schedule = schedules.first(where: { $0.id == scheduleID })
    else {
      return
    }

    draft = ScheduleFormDraft(
      title: schedule.title,
      start: schedule.start,
      end: schedule.end
    )
    validationError = nil
    mutationFailure = nil
    editorSelection = .edit(schedule.id)
  }

  func dismissEditor() {
    guard !isMutating else { return }
    editorSelection = nil
    validationError = nil
    mutationFailure = nil
  }

  func clearEditorErrors() {
    guard !isMutating else { return }
    validationError = nil
    mutationFailure = nil
  }

  func savePresentedSchedule() async {
    guard let editorSelection, !isMutating else { return }

    let input: ScheduleBlockInput
    do {
      input = try Self.validatedInput(from: draft)
    } catch let error as ScheduleFormValidationError {
      validationError = error
      mutationFailure = nil
      return
    } catch {
      preconditionFailure("Unexpected schedule validation error: \(error)")
    }

    reloadGeneration += 1
    mutationPhase = .saving
    validationError = nil
    mutationFailure = nil

    do {
      try Task.checkCancellation()
      switch editorSelection {
      case .create:
        _ = try await scheduleRepository.create(
          input,
          actingUserID: currentUserID
        )
      case .edit(let scheduleID):
        _ = try await scheduleRepository.update(
          id: scheduleID,
          input: input,
          actingUserID: currentUserID
        )
      }

      self.editorSelection = nil
      await reload(acceptCancelledResult: true)
      mutationPhase = .idle
    } catch is CancellationError {
      mutationPhase = .idle
    } catch {
      mutationPhase = .idle
      mutationFailure = Self.failure(forSavingError: error)
    }
  }

  func deletePresentedSchedule() async {
    guard case .edit(let scheduleID) = editorSelection,
      !isMutating
    else {
      return
    }

    reloadGeneration += 1
    mutationPhase = .deleting
    validationError = nil
    mutationFailure = nil

    do {
      try Task.checkCancellation()
      try await scheduleRepository.delete(
        id: scheduleID,
        actingUserID: currentUserID
      )
      editorSelection = nil
      await reload(acceptCancelledResult: true)
      mutationPhase = .idle
    } catch is CancellationError {
      mutationPhase = .idle
    } catch {
      mutationPhase = .idle
      mutationFailure = Self.failure(forDeletingError: error)
    }
  }

  private func reload(acceptCancelledResult: Bool) async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let previousPhase = phase
    phase = .loading

    do {
      let snapshot = try await scheduleRepository.snapshot(
        includingBusyIntervalsFor: []
      )
      guard generation == reloadGeneration else { return }
      guard acceptCancelledResult || !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .loaded(snapshot.currentUserSchedules)
    } catch is CancellationError {
      guard generation == reloadGeneration else { return }
      phase = acceptCancelledResult ? .failed : previousPhase
    } catch {
      guard generation == reloadGeneration else { return }
      guard acceptCancelledResult || !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .failed
    }
  }

  private static func validatedInput(
    from draft: ScheduleFormDraft
  ) throws -> ScheduleBlockInput {
    let title = draft.title.trimmingCharacters(
      in: .whitespacesAndNewlines
    )
    guard !title.isEmpty else {
      throw ScheduleFormValidationError.emptyTitle
    }
    guard draft.start.timeIntervalSinceReferenceDate.isFinite,
      draft.end.timeIntervalSinceReferenceDate.isFinite,
      draft.start < draft.end
    else {
      throw ScheduleFormValidationError.invalidInterval
    }
    return ScheduleBlockInput(
      title: title,
      start: draft.start,
      end: draft.end
    )
  }

  private static func nextHalfHour(after date: Date) -> Date {
    let slotDuration = 30.0 * 60.0
    let nextSlot = (
      floor(date.timeIntervalSinceReferenceDate / slotDuration) + 1
    ) * slotDuration
    return Date(timeIntervalSinceReferenceDate: nextSlot)
  }

  private static func failure(
    forSavingError error: Error
  ) -> ScheduleMutationFailure {
    if let repositoryError = error as? ScheduleRepositoryError {
      switch repositoryError {
      case .permissionDenied:
        return .permissionDenied
      case .scheduleNotFound:
        return .scheduleNotFound
      default:
        break
      }
    }
    return .saveFailed
  }

  private static func failure(
    forDeletingError error: Error
  ) -> ScheduleMutationFailure {
    if let repositoryError = error as? ScheduleRepositoryError {
      switch repositoryError {
      case .permissionDenied:
        return .permissionDenied
      case .scheduleNotFound:
        return .scheduleNotFound
      default:
        break
      }
    }
    return .deleteFailed
  }
}

@MainActor
struct ScheduleTabRoot: View {
  private let isSelected: Bool
  @State private var model: ScheduleTabModel

  init(environment: AppEnvironment, isSelected: Bool) {
    self.isSelected = isSelected
    _model = State(
      initialValue: ScheduleTabModel(
        currentUserID: environment.catalog.currentUser.id,
        scheduleRepository: environment.scheduleRepository,
        clock: environment.clock
      )
    )
  }

  var body: some View {
    NavigationStack {
      ScheduleTabContent(model: model)
        .navigationTitle("일정")
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Button {
              model.presentCreate()
            } label: {
              Label("일정 등록", systemImage: "plus")
            }
            .accessibilityIdentifier("schedule.add")
            .disabled(!model.canPresentEditor)
          }
        }
    }
    .sheet(item: editorSelectionBinding) { _ in
      ScheduleEditorView(model: model)
    }
    .task(id: isSelected) {
      guard isSelected else { return }
      await model.reload()
    }
  }

  private var editorSelectionBinding: Binding<ScheduleEditorSelection?> {
    Binding(
      get: { model.editorSelection },
      set: { selection in
        if selection == nil {
          model.dismissEditor()
        }
      }
    )
  }
}

@MainActor
struct ScheduleTabContent: View {
  let model: ScheduleTabModel

  @ViewBuilder
  var body: some View {
    switch model.phase {
    case .idle, .loading:
      SnapshotLoadingView()
    case .failed:
      ContentUnavailableView {
        Label("불러오지 못했어요", systemImage: "exclamationmark.triangle")
      } description: {
        Text("일정 목록을 다시 불러와 주세요.")
      } actions: {
        Button("다시 시도") {
          Task { await model.reload() }
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("schedule.failure.retry")
      }
      .accessibilityIdentifier("schedule.failure")
    case .loaded(let schedules):
      if schedules.isEmpty {
        ContentUnavailableView {
          Label("등록된 일정이 없어요", systemImage: "calendar")
        } description: {
          Text("내 일정을 직접 등록해 보세요.")
        } actions: {
          Button("일정 등록") {
            model.presentCreate()
          }
          .buttonStyle(.borderedProminent)
        }
        .accessibilityIdentifier("schedule.empty")
      } else {
        List(schedules) { schedule in
          Button {
            model.presentEdit(scheduleID: schedule.id)
          } label: {
            VStack(alignment: .leading, spacing: 7) {
              Text(schedule.title)
                .font(.headline)
                .foregroundStyle(.primary)
              Label(
                MoyeobaDateText.interval(
                  start: schedule.start,
                  end: schedule.end
                ),
                systemImage: "clock"
              )
              .font(.subheadline)
              .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(schedule.title)
          .accessibilityValue(
            MoyeobaDateText.interval(
              start: schedule.start,
              end: schedule.end
            )
          )
          .accessibilityHint("두 번 탭하여 일정을 수정합니다.")
          .accessibilityIdentifier(
            "schedule.block.\(schedule.id.uuidString.lowercased())"
          )
        }
        .accessibilityIdentifier("schedule.content")
      }
    }
  }
}
