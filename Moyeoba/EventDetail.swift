import Foundation
import Observation
import SwiftUI
import UIKit

enum EventDetailMutationState: Equatable {
  case idle
  case responding(AttendanceResponse)
  case joiningWaitlist
  case leavingWaitlist
  case reviewingWaitlist(UUID, WaitlistReviewDecision)
  case respondingToWaitlistOffer(WaitlistOfferResponse)
  case updatingDetails
  case cancelling
}

enum EventDetailActionNotice: Equatable {
  case capacityFull
  case cancelWaitlistFirst
  case capacityAvailable
  case offerExpired
  case actionFailed
}

struct ReminderTarget: Identifiable, Equatable, Sendable {
  let id: UUID
  let displayName: String
}

struct ReminderPreview: Equatable, Sendable {
  let targetIDs: [UUID]
  let targetNames: [String]
  let message: String
}

enum ReminderStage: Equatable, Sendable {
  case selecting
  case preview(ReminderPreview)
  case success(ReminderPreview)
}

struct ReminderFlowState: Equatable, Sendable {
  let targets: [ReminderTarget]
  var selectedTargetIDs: Set<UUID>
  var stage: ReminderStage
}

enum ReminderTemplate {
  static func message(for event: Event) -> String {
    "‘\(event.title)’ 모임 참석 여부를 알려 주세요.\n일시: \(MoyeobaDateText.interval(start: event.start, end: event.end))"
  }
}

@MainActor
@Observable
final class EventDetailModel {
  @ObservationIgnored
  private let eventID: UUID
  @ObservationIgnored
  private let currentUserID: UUID
  @ObservationIgnored
  private let catalog: DemoCatalog
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private let onEventChanged: @MainActor () -> Void
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<Event?> = .idle

  private(set) var phase: SnapshotPhase<Event?> = .idle
  private(set) var mutationState: EventDetailMutationState = .idle
  private(set) var actionNotice: EventDetailActionNotice?
  private(set) var reminderFlow: ReminderFlowState?

  init(
    eventID: UUID,
    currentUserID: UUID,
    catalog: DemoCatalog,
    eventRepository: any EventRepository,
    clock: AppClock = .system(),
    onEventChanged: @escaping @MainActor () -> Void = {}
  ) {
    self.eventID = eventID
    self.currentUserID = currentUserID
    self.catalog = catalog
    self.eventRepository = eventRepository
    self.clock = clock
    self.onEventChanged = onEventChanged
  }

  var currentEvent: Event? {
    guard case .loaded(let event) = phase else { return nil }
    return event
  }

  var currentAttendanceStatus: AttendanceStatus? {
    currentEvent?.participant(withID: currentUserID)?.status
  }

  var currentWaitlistEntry: WaitlistEntry? {
    currentEvent?.waitlistEntry(for: currentUserID)
  }

  var isMutating: Bool {
    mutationState != .idle
  }

  var canJoinWaitlist: Bool {
    guard let event = currentEvent,
      event.lifecycle == .active,
      let participant = event.participant(withID: currentUserID)
    else {
      return false
    }
    return event.isAtCapacity
      && participant.status != .attending
      && participant.status != .waitlisted
  }

  var canManageEvent: Bool {
    guard let event = currentEvent else { return false }
    return event.creatorID == currentUserID
      && event.lifecycle == .active
      && event.start >= clock.now()
  }

  var hasPendingReminderTargets: Bool {
    guard let event = currentEvent, event.lifecycle == .active else {
      return false
    }
    return !pendingReminderTargets(for: event).isEmpty
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let previousPhase: SnapshotPhase<Event?>
    if case .loading = phase {
      previousPhase = settledPhase
    } else {
      previousPhase = phase
    }
    phase = .loading

    do {
      let snapshot = try await eventRepository.snapshot()
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      let loadedPhase = SnapshotPhase.loaded(
        snapshot.events.first(where: { $0.id == eventID })
      )
      settledPhase = loadedPhase
      phase = loadedPhase
    } catch is CancellationError {
      guard generation == reloadGeneration else { return }
      phase = previousPhase
    } catch {
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      settledPhase = .failed
      phase = .failed
    }
  }

  func respond(with response: AttendanceResponse) async {
    guard mutationState == .idle,
      currentEvent?.lifecycle == .active,
      let participant = currentEvent?.participant(withID: currentUserID)
    else {
      return
    }
    guard participant.status != .waitlisted else {
      actionNotice = .cancelWaitlistFirst
      return
    }
    guard participant.status != response.status else {
      actionNotice = nil
      return
    }

    mutationState = .responding(response)
    actionNotice = nil
    reminderFlow = nil
    defer {
      mutationState = .idle
      onEventChanged()
    }

    do {
      try Task.checkCancellation()
      let result = try await eventRepository.respond(
        to: eventID,
        with: response,
        actingUserID: currentUserID
      )
      switch result {
      case .updated:
        await reload()
      case .capacityFull:
        await reload()
        if currentEvent?.isAtCapacity == true {
          actionNotice = .capacityFull
        }
      }
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled else { return }
      if error as? EventRepositoryError == .waitlistCancellationRequired {
        actionNotice = .cancelWaitlistFirst
      } else if case .eventEnded? = error as? EventRepositoryError {
        actionNotice = .actionFailed
        await reload()
      } else {
        actionNotice = .actionFailed
      }
    }
  }

  func joinWaitlist() async {
    guard mutationState == .idle,
      currentEvent?.lifecycle == .active,
      canJoinWaitlist
    else { return }

    mutationState = .joiningWaitlist
    actionNotice = nil
    reminderFlow = nil
    defer {
      mutationState = .idle
      onEventChanged()
    }

    do {
      try Task.checkCancellation()
      let event = try await eventRepository.joinWaitlist(
        for: eventID,
        actingUserID: currentUserID
      )
      apply(event)
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled else { return }
      if let repositoryError = error as? EventRepositoryError {
        switch repositoryError {
        case .capacityAvailable:
          actionNotice = .capacityAvailable
          await reload()
        case .alreadyWaitlisted, .eventNotFound:
          await reload()
        case .eventEnded:
          actionNotice = .actionFailed
          await reload()
        default:
          actionNotice = .actionFailed
        }
      } else {
        actionNotice = .actionFailed
      }
    }
  }

  func leaveWaitlist() async {
    guard mutationState == .idle,
      currentEvent?.lifecycle == .active,
      currentAttendanceStatus == .waitlisted
    else {
      return
    }

    mutationState = .leavingWaitlist
    actionNotice = nil
    reminderFlow = nil
    defer {
      mutationState = .idle
      onEventChanged()
    }

    do {
      try Task.checkCancellation()
      let event = try await eventRepository.leaveWaitlist(
        for: eventID,
        actingUserID: currentUserID
      )
      apply(event)
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled else { return }
      if let repositoryError = error as? EventRepositoryError {
        switch repositoryError {
        case .notWaitlisted, .eventNotFound:
          await reload()
        case .eventEnded:
          actionNotice = .actionFailed
          await reload()
        default:
          actionNotice = .actionFailed
        }
      } else {
        actionNotice = .actionFailed
      }
    }
  }

  func reviewWaitlist(
    participantID: UUID,
    decision: WaitlistReviewDecision
  ) async {
    guard mutationState == .idle,
      let event = currentEvent,
      event.lifecycle == .active,
      event.creatorID == currentUserID,
      let entry = event.waitlistEntry(for: participantID)
    else {
      return
    }
    if decision == .approve, entry.status != .requested {
      return
    }

    mutationState = .reviewingWaitlist(participantID, decision)
    actionNotice = nil
    reminderFlow = nil
    defer { mutationState = .idle }

    do {
      try Task.checkCancellation()
      let updatedEvent = try await eventRepository.reviewWaitlist(
        for: eventID,
        participantID: participantID,
        decision: decision,
        actingUserID: currentUserID
      )
      apply(updatedEvent)
      onEventChanged()
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled else { return }
      actionNotice = .actionFailed
      if case .eventEnded? = error as? EventRepositoryError {
        await reload()
      }
    }
  }

  func respondToWaitlistOffer(with response: WaitlistOfferResponse) async {
    guard mutationState == .idle,
      currentEvent?.lifecycle == .active,
      currentWaitlistEntry?.status.isOffered == true
    else {
      return
    }

    mutationState = .respondingToWaitlistOffer(response)
    actionNotice = nil
    reminderFlow = nil
    defer { mutationState = .idle }

    do {
      try Task.checkCancellation()
      let result = try await eventRepository.respondToWaitlistOffer(
        for: eventID,
        with: response,
        actingUserID: currentUserID
      )
      apply(result.event)
      if result.resolution == .expired {
        actionNotice = .offerExpired
      }
      onEventChanged()
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled else { return }
      actionNotice = .actionFailed
      if case .eventEnded? = error as? EventRepositoryError {
        await reload()
      }
    }
  }

  func clearActionNotice() {
    actionNotice = nil
  }

  func beginReminder() {
    guard mutationState == .idle,
      let event = currentEvent,
      event.lifecycle == .active,
      event.creatorID == currentUserID
    else {
      return
    }
    let targets = pendingReminderTargets(for: event)
    guard !targets.isEmpty else { return }

    reminderFlow = ReminderFlowState(
      targets: targets,
      selectedTargetIDs: Set(targets.map(\.id)),
      stage: .selecting
    )
  }

  func setReminderTarget(_ targetID: UUID, isSelected: Bool) {
    guard var flow = reminderFlow,
      flow.targets.contains(where: { $0.id == targetID }),
      flow.stage == .selecting
    else {
      return
    }
    if isSelected {
      flow.selectedTargetIDs.insert(targetID)
    } else {
      flow.selectedTargetIDs.remove(targetID)
    }
    reminderFlow = flow
  }

  func showReminderPreview() {
    guard var flow = reminderFlow,
      flow.stage == .selecting,
      let event = currentEvent
    else {
      return
    }
    let selectedTargets = flow.targets.filter {
      flow.selectedTargetIDs.contains($0.id)
    }
    guard !selectedTargets.isEmpty else { return }

    let preview = ReminderPreview(
      targetIDs: selectedTargets.map(\.id),
      targetNames: selectedTargets.map(\.displayName),
      message: ReminderTemplate.message(for: event)
    )
    flow.stage = .preview(preview)
    reminderFlow = flow
  }

  func backToReminderSelection() {
    guard var flow = reminderFlow else { return }
    guard case .preview = flow.stage else { return }
    flow.stage = .selecting
    reminderFlow = flow
  }

  func showMockReminderSuccess() {
    guard var flow = reminderFlow,
      case .preview(let preview) = flow.stage
    else {
      return
    }
    flow.stage = .success(preview)
    reminderFlow = flow
  }

  func resetReminderFlow() {
    reminderFlow = nil
  }

  @discardableResult
  func updateDetails(title: String, capacity: Int) async -> Bool {
    guard mutationState == .idle, canManageEvent else { return false }

    mutationState = .updatingDetails
    actionNotice = nil
    reminderFlow = nil
    defer { mutationState = .idle }

    do {
      let event = try await eventRepository.updateDetails(
        for: eventID,
        with: EventDetailsUpdateInput(title: title, capacity: capacity),
        actingUserID: currentUserID
      )
      apply(event)
      onEventChanged()
      return true
    } catch is CancellationError {
      return false
    } catch {
      guard !Task.isCancelled else { return false }
      actionNotice = .actionFailed
      return false
    }
  }

  @discardableResult
  func cancelEvent() async -> Bool {
    guard mutationState == .idle, canManageEvent else { return false }

    mutationState = .cancelling
    actionNotice = nil
    reminderFlow = nil
    defer { mutationState = .idle }

    do {
      let event = try await eventRepository.cancel(
        eventID: eventID,
        actingUserID: currentUserID
      )
      apply(event)
      onEventChanged()
      return true
    } catch is CancellationError {
      return false
    } catch {
      guard !Task.isCancelled else { return false }
      actionNotice = .actionFailed
      return false
    }
  }

  func applyExternalMutation(_ event: Event) {
    guard event.id == eventID else { return }
    actionNotice = nil
    reminderFlow = nil
    apply(event)
    onEventChanged()
  }

  private func apply(_ event: Event) {
    let loadedPhase = SnapshotPhase<Event?>.loaded(event)
    settledPhase = loadedPhase
    phase = loadedPhase
  }

  private func pendingReminderTargets(for event: Event) -> [ReminderTarget] {
    event.participants.compactMap { participant in
      guard participant.status == .pending,
        participant.userID != currentUserID,
        let user = catalog.user(withID: participant.userID)
      else {
        return nil
      }
      return ReminderTarget(id: user.id, displayName: user.displayName)
    }
  }
}

@MainActor
struct EventDetailRoot: View {
  private let environment: AppEnvironment
  private let catalog: DemoCatalog
  private let currentUserID: UUID
  private let isSelected: Bool
  @State private var model: EventDetailModel
  @State private var managementPresentation: EventManagementPresentation?
  @State private var showsCancelConfirmation = false
  @State private var calendarExportDraft: CalendarExportDraft?

  init(
    environment: AppEnvironment,
    eventID: UUID,
    isSelected: Bool,
    onEventChanged: @escaping @MainActor () -> Void = {}
  ) {
    self.environment = environment
    catalog = environment.catalog
    currentUserID = environment.catalog.currentUser.id
    self.isSelected = isSelected
    _model = State(
      initialValue: EventDetailModel(
        eventID: eventID,
        currentUserID: environment.catalog.currentUser.id,
        catalog: environment.catalog,
        eventRepository: environment.eventRepository,
        clock: environment.clock,
        onEventChanged: onEventChanged
      )
    )
    _managementPresentation = State(initialValue: nil)
    _calendarExportDraft = State(initialValue: nil)
  }

  var body: some View {
    content
      .navigationTitle("모임 상세")
      .navigationBarTitleDisplayMode(.inline)
      .task(id: isSelected) {
        guard isSelected else { return }
        await model.reload()
      }
      .sheet(isPresented: reminderPresentation) {
        ReminderFlowView(model: model)
      }
      .sheet(item: $managementPresentation) { presentation in
        managementSheet(for: presentation)
      }
      .sheet(isPresented: calendarExportPresentation) {
        if let calendarExportDraft {
          CalendarEventEditorSheet(
            draft: calendarExportDraft,
            onFinish: { self.calendarExportDraft = nil }
          )
        }
      }
      .toolbar {
        if let event = model.currentEvent, event.lifecycle == .active {
          ToolbarItem(placement: .topBarTrailing) {
            ShareLink(
              item: EventSharePayload.text(for: event, catalog: catalog)
            ) {
              Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("모임 공유")
            .accessibilityHint("제목, 일시와 그룹명만 공유합니다.")
            .accessibilityIdentifier("event.detail.share")
          }

          ToolbarItem(placement: .topBarTrailing) {
            Button {
              calendarExportDraft = CalendarExportDraft(event: event)
            } label: {
              Image(systemName: "calendar.badge.plus")
            }
            .accessibilityLabel("Apple Calendar에 추가")
            .accessibilityHint("시스템 Calendar 편집기를 엽니다.")
            .accessibilityIdentifier("event.detail.calendar-export")
          }
        }
      }
      .confirmationDialog(
        "모임을 취소할까요?",
        isPresented: $showsCancelConfirmation,
        titleVisibility: .visible
      ) {
        Button("모임 취소", role: .destructive) {
          Task { @MainActor [model] in
            _ = await model.cancelEvent()
          }
        }
        .accessibilityIdentifier("event.detail.cancel.confirm")
        Button("돌아가기", role: .cancel) {}
      } message: {
        Text("참가자는 더 이상 응답할 수 없고 대기 명단은 비워집니다.")
      }
  }

  private var reminderPresentation: Binding<Bool> {
    Binding(
      get: { model.reminderFlow != nil },
      set: { isPresented in
        if !isPresented {
          model.resetReminderFlow()
        }
      }
    )
  }

  private var calendarExportPresentation: Binding<Bool> {
    Binding(
      get: { calendarExportDraft != nil },
      set: { isPresented in
        if !isPresented {
          calendarExportDraft = nil
        }
      }
    )
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .idle, .loading:
      SnapshotLoadingView()
    case .failed:
      EventSnapshotFailureView(
        description: "모임 상세를 다시 불러와 주세요.",
        accessibilityIdentifier: "event.detail.error"
      ) {
        Task { @MainActor [model] in await model.reload() }
      }
    case .loaded(let event):
      if let event {
        EventDetailContent(
          event: event,
          catalog: catalog,
          currentUserID: currentUserID,
          model: model,
          onEdit: { presentEditor(for: event) },
          onReschedule: { presentRescheduling(for: event) },
          onCancel: { showsCancelConfirmation = true }
        )
      } else {
        ContentUnavailableView(
          "모임을 찾을 수 없어요",
          systemImage: "questionmark.folder",
          description: Text("목록으로 돌아가 최신 모임을 확인해 주세요.")
        )
        .accessibilityIdentifier("event.detail.missing")
      }
    }
  }

  @ViewBuilder
  private func managementSheet(
    for presentation: EventManagementPresentation
  ) -> some View {
    switch presentation.content {
    case .edit(let event):
      EventDetailsEditorView(
        event: event,
        model: model,
        onCancel: { managementPresentation = nil },
        onSaved: { managementPresentation = nil }
      )
    case .reschedule(let schedulingModel):
      EventCreationFlowView(
        model: schedulingModel,
        catalog: catalog,
        onCancel: { managementPresentation = nil },
        onCreated: { event in
          managementPresentation = nil
          model.applyExternalMutation(event)
        }
      )
    }
  }

  private func presentEditor(for event: Event) {
    guard model.canManageEvent else { return }
    managementPresentation = EventManagementPresentation(content: .edit(event))
  }

  private func presentRescheduling(for event: Event) {
    guard model.canManageEvent else { return }
    let schedulingModel = EventCreationModel(
      draft: EventCreationModel.rescheduleDraft(
        for: event,
        catalog: catalog,
        clock: environment.clock
      ),
      operation: .reschedule(event),
      catalog: catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )
    managementPresentation = EventManagementPresentation(
      content: .reschedule(schedulingModel)
    )
  }
}

@MainActor
private struct EventManagementPresentation: Identifiable {
  enum Content {
    case edit(Event)
    case reschedule(EventCreationModel)
  }

  let id = UUID()
  let content: Content
}

@MainActor
private struct EventDetailContent: View {
  let event: Event
  let catalog: DemoCatalog
  let currentUserID: UUID
  let model: EventDetailModel
  let onEdit: () -> Void
  let onReschedule: () -> Void
  let onCancel: () -> Void

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 10) {
          Text(event.title)
            .font(.title.bold())
            .accessibilityAddTraits(.isHeader)
          Label(
            MoyeobaDateText.interval(start: event.start, end: event.end),
            systemImage: "clock"
          )
          Label(
            EventPresentation.groupName(for: event, catalog: catalog),
            systemImage: "person.3"
          )

          if event.lifecycle == .cancelled {
            Divider()
            Label("취소된 모임", systemImage: "calendar.badge.exclamationmark")
              .font(.headline)
              .foregroundStyle(.red)
              .accessibilityIdentifier("event.detail.cancelled")
            Text("이 모임은 취소되어 참석 응답과 일정 변경을 할 수 없어요.")
              .foregroundStyle(.secondary)
          }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          Color(uiColor: .secondarySystemGroupedBackground),
          in: RoundedRectangle(cornerRadius: 20)
        )

        if event.lifecycle == .active {
          attendanceActions
        }

        VStack(alignment: .leading, spacing: 14) {
          Text("참여 현황")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)

          LabeledContent("내 참석 상태") {
            Label(
              EventPresentation.attendanceText(
                for: event,
                currentUserID: currentUserID
              ),
              systemImage: EventPresentation.statusSymbolName(
                event.participant(withID: currentUserID)?.status
              )
            )
          }
          .accessibilityElement(children: .combine)
          .accessibilityLabel("내 참석 상태")
          .accessibilityValue(
            Text(
              EventPresentation.attendanceText(
                for: event,
                currentUserID: currentUserID
              )
            )
          )
          .accessibilityIdentifier("event.detail.attendance")

          if let entry = event.waitlistEntry(for: currentUserID) {
            LabeledContent("대기 상태") {
              Label(
                EventPresentation.waitlistStateText(entry.status),
                systemImage: EventPresentation.waitlistStateSymbolName(entry.status)
              )
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("대기 상태")
            .accessibilityValue(
              Text(EventPresentation.waitlistStateText(entry.status))
            )
            .accessibilityIdentifier("event.detail.waitlist.state")
          }

          LabeledContent("좌석 현황") {
            Text(EventPresentation.capacityText(for: event))
          }
          .accessibilityElement(children: .combine)
          .accessibilityLabel("좌석 현황")
          .accessibilityValue(
            Text(EventPresentation.capacityText(for: event))
          )
          .accessibilityIdentifier("event.detail.capacity")

          if !event.waitlist.isEmpty {
            LabeledContent("대기 인원") {
              Text("\(event.waitlist.count)명")
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("대기 인원")
            .accessibilityValue(Text("\(event.waitlist.count)명"))
            .accessibilityIdentifier("event.detail.waitlist.count")
          }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          Color(uiColor: .secondarySystemGroupedBackground),
          in: RoundedRectangle(cornerRadius: 16)
        )

        if event.creatorID == currentUserID,
          event.lifecycle == .active,
          !event.waitlist.isEmpty
        {
          waitlistManagementSection
        }

        VStack(alignment: .leading, spacing: 12) {
          Text("주최자")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)

          LabeledContent("주최자") {
            Text(EventPresentation.creatorName(for: event, catalog: catalog))
          }
          .accessibilityElement(children: .combine)
          .accessibilityLabel("주최자")
          .accessibilityValue(
            Text(EventPresentation.creatorName(for: event, catalog: catalog))
          )
          .accessibilityIdentifier("event.detail.creator")

          if event.creatorID == currentUserID {
            Label("내가 만든 모임", systemImage: "crown")
              .foregroundStyle(.secondary)
              .accessibilityElement(children: .combine)
              .accessibilityLabel("내가 만든 모임")
              .accessibilityIdentifier("event.detail.owned")
          }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          Color(uiColor: .secondarySystemGroupedBackground),
          in: RoundedRectangle(cornerRadius: 16)
        )

        if event.creatorID == currentUserID && event.lifecycle == .active {
          reminderSection
        }

        if model.canManageEvent {
          managementSection
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .accessibilityIdentifier(
      "event.detail.\(event.id.uuidString.lowercased())"
    )
  }

  private var managementSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("모임 관리")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("event.detail.management")

      Text("필요할 때만 모임 정보나 시간을 변경할 수 있어요.")
        .font(.subheadline)
        .foregroundStyle(.secondary)

      HStack(spacing: 10) {
        Button {
          onEdit()
        } label: {
          Label("정보 수정", systemImage: "pencil")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(model.isMutating)
        .accessibilityLabel("모임 정보 수정")
        .accessibilityIdentifier("event.detail.edit")

        Button {
          onReschedule()
        } label: {
          Label("시간 변경", systemImage: "calendar.badge.clock")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(model.isMutating)
        .accessibilityLabel("시간 다시 정하기")
        .accessibilityIdentifier("event.detail.reschedule")
      }

      Divider()

      Button(role: .destructive, action: onCancel) {
        Label("모임 취소", systemImage: "trash")
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(model.isMutating)
      .accessibilityIdentifier("event.detail.cancel")
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      Color(uiColor: .secondarySystemGroupedBackground),
      in: RoundedRectangle(cornerRadius: 16)
    )
  }

  private var waitlistManagementSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("대기 명단 관리")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("event.detail.waitlist.management")

      ForEach(event.waitlist, id: \.participantID) { entry in
        waitlistManagementEntry(entry)
      }

      Text("승인된 참가자는 빈 좌석이 생기면 신청 순서대로 참석 제안을 받아요.")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      Color(uiColor: .secondarySystemGroupedBackground),
      in: RoundedRectangle(cornerRadius: 16)
    )
  }

  private func waitlistManagementEntry(_ entry: WaitlistEntry) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      let participantName = participantName(for: entry.participantID)
      let participantIdentifier = entry.participantID.uuidString.lowercased()

      LabeledContent(participantName) {
        Label(
          EventPresentation.waitlistStateText(entry.status),
          systemImage: EventPresentation.waitlistStateSymbolName(entry.status)
        )
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel(participantName)
      .accessibilityValue(
        Text(EventPresentation.waitlistStateText(entry.status))
      )
      .accessibilityIdentifier(
        "event.detail.waitlist.entry.\(participantIdentifier)"
      )

      HStack {
        if entry.status == .requested {
          Button("승인") {
            Task { @MainActor [model] in
              await model.reviewWaitlist(
                participantID: entry.participantID,
                decision: .approve
              )
            }
          }
          .buttonStyle(.borderless)
          .disabled(model.isMutating)
          .accessibilityLabel("\(participantName) 대기 승인")
          .accessibilityIdentifier(
            "event.detail.waitlist.approve.\(participantIdentifier)"
          )
        }

        Button("거절", role: .destructive) {
          Task { @MainActor [model] in
            await model.reviewWaitlist(
              participantID: entry.participantID,
              decision: .reject
            )
          }
        }
        .buttonStyle(.borderless)
        .disabled(model.isMutating)
        .accessibilityLabel("\(participantName) 대기 거절")
        .accessibilityIdentifier(
          "event.detail.waitlist.reject.\(participantIdentifier)"
        )
      }
    }
  }

  private func participantName(for participantID: UUID) -> String {
    catalog.user(withID: participantID)?.displayName ?? "알 수 없는 참가자"
  }

  @ViewBuilder
  private var attendanceActions: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("내 참석 응답")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)

      if let participant = event.participant(withID: currentUserID) {
        if let entry = event.waitlistEntry(for: currentUserID) {
          waitlistActions(for: entry)
        } else {
          Text("지금 가능한 상태를 선택해 주세요.")
            .font(.subheadline)
            .foregroundStyle(.secondary)

          HStack(alignment: .top, spacing: 8) {
            attendanceButton(
              title: "참석",
              systemImage: "checkmark.circle",
              response: .attending,
              currentStatus: participant.status
            )
            attendanceButton(
              title: "미정",
              systemImage: "questionmark.circle",
              response: .maybe,
              currentStatus: participant.status
            )
            attendanceButton(
              title: "불참",
              systemImage: "xmark.circle",
              response: .declined,
              currentStatus: participant.status
            )
          }

          if model.canJoinWaitlist {
            Button {
              Task { @MainActor [model] in await model.joinWaitlist() }
            } label: {
              Label("대기 신청", systemImage: "hourglass")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isMutating)
            .accessibilityIdentifier("event.detail.waitlist.join")
          }
        }

        if model.isMutating {
          ProgressView("변경하는 중")
            .accessibilityIdentifier("event.detail.action.progress")
        }

        if let notice = model.actionNotice {
          actionNotice(notice)
        }
      } else {
        Text("이 모임의 참여 대상이 아니어서 참석 상태를 변경할 수 없어요.")
          .foregroundStyle(.secondary)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      Color.accentColor.opacity(0.08),
      in: RoundedRectangle(cornerRadius: 16)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 16)
        .stroke(Color.accentColor.opacity(0.2), lineWidth: 1)
    }
  }

  @ViewBuilder
  private func waitlistActions(for entry: WaitlistEntry) -> some View {
    switch entry.status {
    case .requested:
      Label("주최자 승인을 기다리고 있어요.", systemImage: "clock")
        .foregroundStyle(.secondary)
      leaveWaitlistButton
    case .approved:
      Label(
        "승인됐어요. 빈 좌석이 생기면 참석 제안을 보내 드려요.",
        systemImage: "checkmark.seal"
      )
      .foregroundStyle(.secondary)
      leaveWaitlistButton
    case .offered(let expiresAt):
      Label("참석 제안을 받았어요.", systemImage: "envelope")
        .font(.headline)

      LabeledContent("응답 기한") {
        Text(MoyeobaDateText.dateAndTime(expiresAt))
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel("응답 기한")
      .accessibilityValue(Text(MoyeobaDateText.dateAndTime(expiresAt)))
      .accessibilityIdentifier("event.detail.offer.deadline")

      Button {
        Task { @MainActor [model] in
          await model.respondToWaitlistOffer(with: .accept)
        }
      } label: {
        Label("참석하기", systemImage: "checkmark.circle")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(model.isMutating)
      .accessibilityIdentifier("event.detail.offer.accept")

      Button("제안 거절", role: .destructive) {
        Task { @MainActor [model] in
          await model.respondToWaitlistOffer(with: .decline)
        }
      }
      .buttonStyle(.bordered)
      .disabled(model.isMutating)
      .accessibilityIdentifier("event.detail.offer.decline")
    }
  }

  private var leaveWaitlistButton: some View {
    Button("대기 취소", role: .destructive) {
      Task { @MainActor [model] in await model.leaveWaitlist() }
    }
    .buttonStyle(.bordered)
    .disabled(model.isMutating)
    .accessibilityIdentifier("event.detail.waitlist.leave")
  }

  private func attendanceButton(
    title: String,
    systemImage: String,
    response: AttendanceResponse,
    currentStatus: AttendanceStatus
  ) -> some View {
    let isSelected = currentStatus == response.status

    return Button {
      Task { @MainActor [model] in
        await model.respond(with: response)
      }
    } label: {
      VStack(spacing: 6) {
        Image(systemName: systemImage)
          .font(.title3)
        Text(title)
          .font(.subheadline.weight(.semibold))
      }
      .foregroundStyle(isSelected ? Color.white : Color.accentColor)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, minHeight: 56)
      .background(
        isSelected ? Color.accentColor : Color.accentColor.opacity(0.1),
        in: RoundedRectangle(cornerRadius: 12)
      )
    }
    .buttonStyle(.plain)
    .disabled(model.isMutating || isSelected)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier("event.detail.response.\(response.identifier)")
  }

  @ViewBuilder
  private func actionNotice(_ notice: EventDetailActionNotice) -> some View {
    switch notice {
    case .capacityFull:
      Label(
        "정원이 가득 찼어요. 대기를 신청할 수 있어요.",
        systemImage: "person.2.slash"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier("event.detail.capacity-full")
    case .cancelWaitlistFirst:
      Label(
        "대기를 먼저 취소해 주세요.",
        systemImage: "hourglass"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier("event.detail.action.error")
    case .capacityAvailable:
      Label(
        "자리가 생겼어요. 참석을 선택해 주세요.",
        systemImage: "checkmark.circle"
      )
      .foregroundStyle(.secondary)
      .accessibilityIdentifier("event.detail.action.notice")
    case .offerExpired:
      Label(
        "참석 제안 응답 기한이 지나 대기에서 제외됐어요.",
        systemImage: "clock.badge.exclamationmark"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier("event.detail.offer.expired")
    case .actionFailed:
      Label(
        "변경하지 못했어요. 다시 시도해 주세요.",
        systemImage: "exclamationmark.triangle"
      )
      .foregroundStyle(.red)
      .accessibilityIdentifier("event.detail.action.error")
    }
  }

  @ViewBuilder
  private var reminderSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("참가자 응답 확인")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)

      if model.hasPendingReminderTargets {
        Button {
          model.beginReminder()
        } label: {
          Label("응답 리마인더", systemImage: "bell")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(model.isMutating)
        .accessibilityIdentifier("event.detail.reminder.open")
      } else {
        Label("응답 대기 중인 참가자가 없어요.", systemImage: "checkmark")
          .foregroundStyle(.secondary)
      }

      Text("미리보기와 모의 성공만 제공하며 실제 알림은 전송되지 않아요.")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      Color(uiColor: .secondarySystemGroupedBackground),
      in: RoundedRectangle(cornerRadius: 16)
    )
  }
}

@MainActor
private struct EventDetailsEditorView: View {
  let event: Event
  let model: EventDetailModel
  let onCancel: () -> Void
  let onSaved: () -> Void

  @State private var title: String
  @State private var capacity: Int
  @State private var showsError = false

  init(
    event: Event,
    model: EventDetailModel,
    onCancel: @escaping () -> Void,
    onSaved: @escaping () -> Void
  ) {
    self.event = event
    self.model = model
    self.onCancel = onCancel
    self.onSaved = onSaved
    _title = State(initialValue: event.title)
    _capacity = State(initialValue: event.capacity)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("모임 이름", text: $title)
            .accessibilityIdentifier("event.edit.title")

          Stepper(value: $capacity, in: minimumCapacity...Int.max) {
            LabeledContent("정원", value: "\(capacity)명")
          }
          .accessibilityIdentifier("event.edit.capacity")
        } header: {
          Text("기본 정보")
        } footer: {
          Text(
            "현재 참석 인원과 제안 예약을 합친 \(minimumCapacity)명보다 정원을 작게 줄일 수 없어요."
          )
        }

        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Label("모임 이름을 입력해 주세요.", systemImage: "exclamationmark.circle")
            .foregroundStyle(.red)
            .accessibilityIdentifier("event.edit.validation")
        }

        if showsError {
          Label(
            "모임 정보를 변경하지 못했어요. 다시 시도해 주세요.",
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.red)
          .accessibilityIdentifier("event.edit.error")
        }
      }
      .navigationTitle("모임 정보 수정")
      .navigationBarTitleDisplayMode(.inline)
      .accessibilityIdentifier("event.edit.form")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("취소", action: onCancel)
            .disabled(isSaving)
            .accessibilityIdentifier("event.edit.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("저장") {
            save()
          }
          .disabled(!canSave)
          .accessibilityIdentifier("event.edit.save")
        }
      }
      .overlay {
        if isSaving {
          ProgressView("변경 중")
        }
      }
      .interactiveDismissDisabled(isSaving)
    }
  }

  private var isSaving: Bool {
    model.mutationState == .updatingDetails
  }

  private var minimumCapacity: Int {
    max(1, event.reservedSeatCount)
  }

  private var canSave: Bool {
    !isSaving
      && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (title != event.title || capacity != event.capacity)
  }

  private func save() {
    showsError = false
    Task { @MainActor [model] in
      if await model.updateDetails(title: title, capacity: capacity) {
        onSaved()
      } else {
        showsError = true
      }
    }
  }
}

@MainActor
private struct ReminderFlowView: View {
  let model: EventDetailModel

  var body: some View {
    NavigationStack {
      content
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("닫기") {
              model.resetReminderFlow()
            }
            .accessibilityIdentifier("event.reminder.close")
          }

          if case .preview? = model.reminderFlow?.stage {
            ToolbarItem(placement: .topBarLeading) {
              Button("대상 선택") {
                model.backToReminderSelection()
              }
              .accessibilityIdentifier("event.reminder.back")
            }
          }
        }
    }
  }

  private var navigationTitle: String {
    guard let flow = model.reminderFlow else { return "리마인더" }
    switch flow.stage {
    case .selecting:
      return "대상 선택"
    case .preview:
      return "리마인더 미리보기"
    case .success:
      return "모의 전송 완료"
    }
  }

  @ViewBuilder
  private var content: some View {
    if let flow = model.reminderFlow {
      switch flow.stage {
      case .selecting:
        selectionContent(flow)
      case .preview(let preview):
        previewContent(preview)
      case .success(let preview):
        successContent(preview)
      }
    }
  }

  private func selectionContent(_ flow: ReminderFlowState) -> some View {
    Form {
      Section("응답 대기 참가자") {
        ForEach(flow.targets) { target in
          Toggle(
            target.displayName,
            isOn: Binding(
              get: {
                model.reminderFlow?.selectedTargetIDs.contains(target.id)
                  == true
              },
              set: { isSelected in
                model.setReminderTarget(target.id, isSelected: isSelected)
              }
            )
          )
          .accessibilityIdentifier(
            "event.reminder.target.\(target.id.uuidString.lowercased())"
          )
        }
      }

      Section {
        Button("미리보기") {
          model.showReminderPreview()
        }
        .disabled(flow.selectedTargetIDs.isEmpty)
        .accessibilityIdentifier("event.reminder.preview")
      } footer: {
        Text("선택한 참가자에게 실제 알림은 전송되지 않아요.")
      }
    }
  }

  private func previewContent(_ preview: ReminderPreview) -> some View {
    Form {
      Section("대상") {
        Text(preview.targetNames.joined(separator: ", "))
      }

      Section("메시지") {
        Text(preview.message)
          .accessibilityIdentifier("event.reminder.message")
      }

      Section {
        Button("모의 전송") {
          model.showMockReminderSuccess()
        }
        .accessibilityIdentifier("event.reminder.mock-send")
      } footer: {
        Text("P0.1에서는 전송 성공 화면만 확인합니다.")
      }
    }
  }

  private func successContent(_ preview: ReminderPreview) -> some View {
    ContentUnavailableView {
      Label("모의 전송 완료", systemImage: "checkmark.circle.fill")
        .accessibilityIdentifier("event.reminder.success.content")
    } description: {
      Text("\(preview.targetNames.joined(separator: ", "))님에게 보낸 것으로 표시했어요. 실제 알림은 전송되지 않았어요.")
    } actions: {
      Button("완료") {
        model.resetReminderFlow()
      }
      .buttonStyle(.borderedProminent)
      .accessibilityIdentifier("event.reminder.success")
    }
  }
}

extension AttendanceResponse {
  fileprivate var identifier: String {
    switch self {
    case .attending:
      "attending"
    case .declined:
      "declined"
    case .maybe:
      "maybe"
    }
  }
}
