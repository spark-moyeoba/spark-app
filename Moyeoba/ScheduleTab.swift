import Foundation
import Observation
import SwiftUI

struct ScheduleFormDraft: Equatable {
  var title: String
  var start: Date
  var end: Date
  var repeatUntil: Date? = nil
  var weekdays: Set<Int> = []

  func repeatedInputs() throws -> [ScheduleBlockInput] {
    guard let repeatUntil else {
      return [ScheduleBlockInput(title: title, start: start, end: end)]
    }
    let calendar = MoyeobaTime.seoulCalendar()
    guard start.timeIntervalSinceReferenceDate.isFinite,
      end.timeIntervalSinceReferenceDate.isFinite,
      repeatUntil.timeIntervalSinceReferenceDate.isFinite,
      start < end,
      end <= CalendarPage.adding(.day, value: 1, to: calendar.startOfDay(for: start))
    else { throw ScheduleFormValidationError.invalidRepeatInterval }
    let firstDay = calendar.startOfDay(for: start)
    let lastDay = calendar.startOfDay(for: repeatUntil)
    let dayCount = calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? -1
    guard (0..<366).contains(dayCount) else {
      throw ScheduleFormValidationError.invalidRepeatRange
    }
    guard !weekdays.isEmpty, weekdays.isSubset(of: Set(1...7)) else {
      throw ScheduleFormValidationError.noRepeatDays
    }
    let time = calendar.dateComponents([.hour, .minute, .second], from: start)
    let duration = end.timeIntervalSince(start)
    let inputs = (0...dayCount).compactMap { offset -> ScheduleBlockInput? in
      let day = CalendarPage.adding(.day, value: offset, to: firstDay)
      guard weekdays.contains(calendar.component(.weekday, from: day)) else { return nil }
      let occurrence = calendar.date(
        bySettingHour: time.hour!, minute: time.minute!, second: time.second!, of: day
      )!
      return ScheduleBlockInput(
        title: title, start: occurrence, end: occurrence.addingTimeInterval(duration))
    }
    guard !inputs.isEmpty else { throw ScheduleFormValidationError.noRepeatDays }
    return inputs
  }
}

enum ScheduleCalendarMode: String, CaseIterable {
  case month = "월간"
  case week = "주간"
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
  case invalidRepeatRange
  case noRepeatDays
  case invalidRepeatInterval

  var message: String {
    switch self {
    case .emptyTitle:
      "일정 이름을 입력해 주세요."
    case .invalidInterval:
      "종료 시간은 시작 시간보다 늦어야 해요."
    case .invalidRepeatRange:
      "반복 종료일은 시작일 이후, 366일 이내로 선택해 주세요."
    case .noRepeatDays:
      "적용 기간에 포함되는 반복 요일을 선택해 주세요."
    case .invalidRepeatInterval:
      "정기 일정의 종료 시간은 시작 날짜의 자정까지 선택해 주세요."
    }
  }

  var accessibilityIdentifier: String {
    switch self {
    case .emptyTitle:
      "schedule.form.validation.title"
    case .invalidInterval:
      "schedule.form.validation.interval"
    case .invalidRepeatRange, .noRepeatDays, .invalidRepeatInterval:
      "schedule.form.validation.repeat"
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
  var selectedDate: Date
  var calendarMode: ScheduleCalendarMode = .month
  var today: Date { clock.now() }
  private(set) var mutationPhase: ScheduleMutationPhase = .idle
  private(set) var validationError: ScheduleFormValidationError?
  private(set) var mutationFailure: ScheduleMutationFailure?

  var isMutating: Bool {
    mutationPhase != .idle
  }

  var editingAllowed = true
  var canPresentEditor: Bool {
    guard case .loaded = phase else { return false }
    return !isMutating && editingAllowed
  }

  init(
    currentUserID: UUID,
    scheduleRepository: any ScheduleRepository,
    clock: AppClock = .system()
  ) {
    self.currentUserID = currentUserID
    self.scheduleRepository = scheduleRepository
    self.clock = clock
    selectedDate = clock.now()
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

  func presentCreate(at date: Date? = nil) {
    guard canPresentEditor else { return }
    let start = date ?? Self.nextHalfHour(after: clock.now())
    draft = ScheduleFormDraft(
      title: "",
      start: start,
      end: start.addingTimeInterval(60 * 60)
    )
    validationError = nil
    mutationFailure = nil
    editorSelection = .create
  }

  func setWeeklyRepeat(_ enabled: Bool) {
    draft.repeatUntil = enabled ? CalendarPage.adding(.day, value: 111, to: draft.start) : nil
    draft.weekdays =
      enabled ? [MoyeobaTime.seoulCalendar().component(.weekday, from: draft.start)] : []
  }

  func presentCreateOnSelectedDay() {
    let calendar = MoyeobaTime.seoulCalendar()
    let start =
      calendar.isDate(selectedDate, inSameDayAs: clock.now())
      ? Self.nextHalfHour(after: clock.now())
      : calendar.date(bySettingHour: 9, minute: 0, second: 0, of: selectedDate)!
    presentCreate(at: start)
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
    let repeatingInputs: [ScheduleBlockInput]?
    do {
      input = try Self.validatedInput(from: draft)
      if draft.repeatUntil != nil, case .create = editorSelection {
        var normalizedDraft = draft
        normalizedDraft.title = input.title
        repeatingInputs = try normalizedDraft.repeatedInputs()
      } else {
        repeatingInputs = nil
      }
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
        if let repeatingInputs {
          let seriesID = scheduleRepository is any ScheduleBatchDeleting ? UUID() : nil
          let linked = repeatingInputs.map { input in
            ScheduleBlockInput(title: input.title, start: input.start, end: input.end, seriesID: seriesID)
          }
          _ = try await scheduleRepository.createBatch(linked, actingUserID: currentUserID)
        } else {
          _ = try await scheduleRepository.create(input, actingUserID: currentUserID)
        }
      case .edit(let scheduleID):
        _ = try await scheduleRepository.update(
          id: scheduleID,
          input: input,
          actingUserID: currentUserID
        )
      }

      selectedDate = draft.start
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

  var relatedSchedules: [ScheduleBlock] {
    guard scheduleRepository is any ScheduleBatchDeleting,
      case .edit(let id) = editorSelection, case .loaded(let all) = phase,
      let selected = all.first(where: { $0.id == id }) else { return [] }
    return ScheduleSeries.related(to: selected, in: all)
  }
  var inferredSeries: Bool {
    guard case .edit(let id) = editorSelection else { return false }
    return relatedSchedules.first { $0.id == id }?.seriesID == nil
  }
  func deletionCount(_ scope: ScheduleDeleteScope) -> Int {
    ScheduleSeries.selected(relatedSchedules, date: draft.start, scope: scope).count
  }

  func deletePresentedSchedule(scope: ScheduleDeleteScope = .single) async {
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
      if scope != .single, let repository = scheduleRepository as? any ScheduleBatchDeleting {
        let ids = Set(ScheduleSeries.selected(relatedSchedules, date: draft.start, scope: scope).map(\.id))
        try await repository.deleteBatch(ids: ids, actingUserID: currentUserID)
      } else {
        try await scheduleRepository.delete(id: scheduleID, actingUserID: currentUserID)
      }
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
    let nextSlot = (floor(date.timeIntervalSinceReferenceDate / slotDuration) + 1) * slotDuration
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
  private var reloadRevision: UInt64 = 0
  private let isSelected: Bool
  private let editingAllowed: Bool
  @State private var model: ScheduleTabModel
  @State private var action: ScheduleMenuAction?
  @Environment(\.scenePhase) private var scenePhase

  init(environment: AppEnvironment, isSelected: Bool) {
    self.isSelected = isSelected
    editingAllowed = true
    _model = State(
      initialValue: ScheduleTabModel(
        currentUserID: environment.catalog.currentUser.id,
        scheduleRepository: environment.scheduleRepository,
        clock: environment.clock
      )
    )
  }

  init(accountID: UUID, repository: any ScheduleRepository, clock: AppClock, isSelected: Bool, reloadRevision: UInt64 = 0, editingAllowed: Bool) {
    self.isSelected = isSelected; self.editingAllowed = editingAllowed; self.reloadRevision = reloadRevision
    _model = State(initialValue: ScheduleTabModel(currentUserID: accountID, scheduleRepository: repository, clock: clock))
  }

  var body: some View {
    NavigationStack {
      ScheduleTabContent(model: model)
        .onChange(of: reloadRevision) { _, _ in if !model.isMutating { Task { await model.reload() } } }
        .navigationTitle("시간표")
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Menu {
              Button("일정 추가", systemImage: "calendar.badge.plus") {
                model.presentCreateOnSelectedDay()
              }
              .accessibilityIdentifier("schedule.add.single")
              Button("정기 시간표 등록", systemImage: "repeat") {
                model.presentCreateOnSelectedDay()
                model.setWeeklyRepeat(true)
              }
              .accessibilityIdentifier("schedule.add.recurring")
              Divider()
              Button("캘린더에 추가", systemImage: "calendar") { action = .export }
                .accessibilityIdentifier("schedule.export")
              Button("일정 공유하기", systemImage: "square.and.arrow.up") { action = .share }
                .accessibilityIdentifier("schedule.share")
            } label: {
              Label("시간표 메뉴", systemImage: "plus")
            }
            .accessibilityIdentifier("schedule.add")
            .disabled(!model.canPresentEditor)
          }
        }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active, isSelected { Task { await model.reload() } }
    }
    .sheet(item: $action) { action in
      if case .loaded(let schedules) = model.phase {
        ScheduleActionSheet(action: action, schedules: schedules)
      }
    }
    .sheet(item: editorSelectionBinding) { _ in
      ScheduleEditorView(model: model)
    }
    .task(id: isSelected) {
      model.editingAllowed = editingAllowed
      guard isSelected else { return }
      await model.reload()
    }
    .onChange(of: editingAllowed) { _, allowed in
      model.editingAllowed = allowed
      if !allowed { model.dismissEditor() }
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
  @Bindable var model: ScheduleTabModel
  @State private var drawing = false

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
        Button("다시 시도") { Task { await model.reload() } }
          .accessibilityIdentifier("schedule.failure.retry")
      }
      .accessibilityIdentifier("schedule.failure")
    case .loaded(let schedules):
      loadedContent(schedules)
    }
  }

  private func loadedContent(_ schedules: [ScheduleBlock]) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Picker("보기", selection: $model.calendarMode) {
          ForEach(ScheduleCalendarMode.allCases, id: \.self) { mode in
            Text(mode.rawValue).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("schedule.calendar.mode")

        if model.calendarMode == .month {
          MonthCalendarView(
            selectedDate: $model.selectedDate, today: { model.today },
            markedDates: CalendarPage.markedDays(schedules, in: model.selectedDate),
            identifier: "schedule.calendar"
          )
        } else {
          weekNavigation
          Toggle("시간표 그리기", isOn: $drawing)
            .accessibilityIdentifier("schedule.week.draw")
          Text(
            drawing
              ? "시간표에서 위아래로 드래그해 시간을 정하세요. 이동하려면 그리기를 꺼 주세요."
              : "주간 시간표에서 겹친 일정도 함께 확인할 수 있어요."
          )
          .font(.caption).foregroundStyle(.secondary)
          WeekScheduleView(
            selectedDate: model.selectedDate, schedules: schedules, drawing: drawing, today: model.today,
            onEdit: { model.presentEdit(scheduleID: $0) },
            onDraw: { start, end in
              model.presentCreate(at: start)
              model.draft.end = end
              model.setWeeklyRepeat(true)
              drawing = false
            }
          )
        }

        Button {
          model.presentCreateOnSelectedDay()
          model.setWeeklyRepeat(true)
        } label: {
          Label("정기 시간표 등록", systemImage: "repeat")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("schedule.add-weekly")

        Text(model.calendarMode == .month ? "선택한 날짜의 일정" : "이번 주 일정")
          .font(.headline)
        let visible = visibleSchedules(schedules)
        if visible.isEmpty {
          Text(schedules.isEmpty ? "등록된 일정이 없어요" : "이 기간에 등록된 일정이 없어요")
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("schedule.empty")
        }
        ForEach(visible) { schedule in
          Button {
            model.presentEdit(scheduleID: schedule.id)
          } label: {
            VStack(alignment: .leading, spacing: 7) {
              Text(schedule.title).font(.headline).foregroundStyle(.primary)
              Label(
                MoyeobaDateText.interval(start: schedule.start, end: schedule.end),
                systemImage: "clock"
              )
              .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(schedule.title)
          .accessibilityValue(MoyeobaDateText.interval(start: schedule.start, end: schedule.end))
          .accessibilityHint("두 번 탭하여 이 날짜의 일정을 수정합니다.")
          .accessibilityIdentifier("schedule.block.\(schedule.id.uuidString.lowercased())")
        }
      }
      .padding(16)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .accessibilityIdentifier("schedule.content")
  }

  private var weekNavigation: some View {
    HStack {
      Button {
        moveWeek(-1)
      } label: {
        Image(systemName: "chevron.left")
      }
      .accessibilityLabel("이전 주")
      Spacer()
      Text(
        "\(MoyeobaDateText.dateIdentifier(CalendarPage.weekDays(containing: model.selectedDate)[0])) 주"
      )
      .font(.subheadline.bold())
      Spacer()
      Button {
        moveWeek(1)
      } label: {
        Image(systemName: "chevron.right")
      }
      .accessibilityLabel("다음 주")
      Button("오늘") { model.selectedDate = model.today }
    }
    .buttonStyle(.borderless)
  }

  private func moveWeek(_ offset: Int) {
    model.selectedDate = CalendarPage.adding(.day, value: offset * 7, to: model.selectedDate)
  }

  private func visibleSchedules(_ schedules: [ScheduleBlock]) -> [ScheduleBlock] {
    if model.calendarMode == .month {
      return CalendarPage.schedules(schedules, on: model.selectedDate)
    }
    let days = CalendarPage.weekDays(containing: model.selectedDate)
    return schedules.filter { schedule in
      days.contains { CalendarPage.overlapsDay(start: schedule.start, end: schedule.end, day: $0) }
    }
  }
}

private enum ScheduleMenuAction: String, Identifiable {
  case export, share
  var id: String { rawValue }
  var title: String { self == .export ? "캘린더에 추가" : "일정 공유하기" }
}

enum ScheduleShareText {
  static func text(for schedule: ScheduleBlock) -> String {
    func dateTime(_ date: Date) -> String {
      let components = MoyeobaTime.seoulCalendar().dateComponents([.hour, .minute], from: date)
      return String(
        format: "%@ %02d:%02d KST", MoyeobaDateText.dateIdentifier(date),
        components.hour!, components.minute!)
    }
    return "\(schedule.title)\n시작: \(dateTime(schedule.start))\n종료: \(dateTime(schedule.end))"
  }
}

private struct ScheduleActionSheet: View {
  let action: ScheduleMenuAction
  let schedules: [ScheduleBlock]
  @Environment(\.dismiss) private var dismiss
  @State private var exportSchedule: ScheduleBlock?

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(schedules.sorted { $0.start < $1.start }) { schedule in
            if action == .export {
              Button {
                exportSchedule = schedule
              } label: {
                row(schedule)
              }
              .accessibilityIdentifier("schedule.export.\(schedule.id)")
            } else {
              ShareLink(
                item: ScheduleShareText.text(for: schedule)
              ) {
                row(schedule)
              }
            }
          }
        } header: {
          Text(action == .export ? "Apple 캘린더에 저장할 일정을 선택하세요" : "공유할 일정을 선택하세요")
        }
      }
      .overlay {
        if schedules.isEmpty {
          ContentUnavailableView(
            "등록된 일정이 없어요", systemImage: "calendar",
            description: Text("일정을 먼저 등록해 주세요."))
        }
      }
      .navigationTitle(action.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
      .sheet(item: $exportSchedule) { schedule in
        CalendarEventEditorSheet(
          draft: CalendarExportDraft(schedule: schedule), onFinish: { exportSchedule = nil })
      }
    }
  }

  private func row(_ schedule: ScheduleBlock) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(schedule.title).foregroundStyle(.primary)
      Text(MoyeobaDateText.interval(start: schedule.start, end: schedule.end))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}
