import Foundation
import Observation
import SwiftUI
import UIKit

enum EventDetailMutationState: Equatable {
  case idle
  case joining
  case leaving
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

  var currentUserIsGroupMember: Bool {
    guard let event = currentEvent,
      let group = catalog.groups.first(where: { $0.id == event.groupID })
    else {
      return false
    }
    return group.memberIDs.contains(currentUserID)
  }

  var isMutating: Bool {
    mutationState != .idle
  }

  var hasEnded: Bool {
    guard let event = currentEvent else { return false }
    return event.end <= clock.now()
  }

  var canJoinWaitlist: Bool {
    guard let event = currentEvent,
      event.lifecycle == .active,
      event.end > clock.now(),
      event.capacity != nil,
      currentUserIsGroupMember,
      event.participant(withID: currentUserID) == nil
    else {
      return false
    }
    return event.isAtCapacity
  }

  var canManageEvent: Bool {
    guard let event = currentEvent else { return false }
    return event.creatorID == currentUserID
      && event.lifecycle == .active
      && event.start >= clock.now()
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
      if actionNotice == .capacityFull, !canJoinWaitlist {
        actionNotice = nil
      }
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

  func join() async {
    guard mutationState == .idle,
      currentEvent?.lifecycle == .active,
      !hasEnded,
      currentUserIsGroupMember
    else {
      return
    }
    guard currentAttendanceStatus != .waitlisted else {
      actionNotice = .cancelWaitlistFirst
      return
    }
    guard currentAttendanceStatus != .attending else {
      actionNotice = nil
      return
    }

    mutationState = .joining
    actionNotice = nil
    defer {
      mutationState = .idle
      onEventChanged()
    }

    do {
      try Task.checkCancellation()
      let result = try await eventRepository.join(
        eventID: eventID,
        actingUserID: currentUserID
      )
      switch result {
      case .joined(let event):
        apply(event)
      case .capacityFull(let event):
        apply(event)
        actionNotice = .capacityFull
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

  func leave() async {
    guard mutationState == .idle,
      currentEvent?.lifecycle == .active,
      !hasEnded,
      currentAttendanceStatus == .attending,
      currentUserIsGroupMember
    else {
      return
    }

    mutationState = .leaving
    actionNotice = nil
    defer {
      mutationState = .idle
      onEventChanged()
    }

    do {
      try Task.checkCancellation()
      let event = try await eventRepository.leave(
        eventID: eventID,
        actingUserID: currentUserID
      )
      apply(event)
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled else { return }
      if error as? EventRepositoryError == .waitlistCancellationRequired {
        actionNotice = .cancelWaitlistFirst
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
      !hasEnded,
      currentAttendanceStatus == .waitlisted
    else {
      return
    }

    mutationState = .leavingWaitlist
    actionNotice = nil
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
      event.end > clock.now(),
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
      !hasEnded,
      currentWaitlistEntry?.status.isOffered == true
    else {
      return
    }

    mutationState = .respondingToWaitlistOffer(response)
    actionNotice = nil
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

  @discardableResult
  func updateDetails(
    title: String,
    location: String?,
    capacity: Int?
  ) async -> Bool {
    guard mutationState == .idle, canManageEvent else { return false }

    mutationState = .updatingDetails
    actionNotice = nil
    defer { mutationState = .idle }

    do {
      let event = try await eventRepository.updateDetails(
        for: eventID,
        with: EventDetailsUpdateInput(
          title: title,
          location: location,
          capacity: capacity
        ),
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
    apply(event)
    onEventChanged()
  }

  private func apply(_ event: Event) {
    let loadedPhase = SnapshotPhase<Event?>.loaded(event)
    settledPhase = loadedPhase
    phase = loadedPhase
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
  @State private var reschedulePreparationFailure = false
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
      .navigationTitle("활동 상세")
      .navigationBarTitleDisplayMode(.inline)
      .task(id: isSelected) {
        guard isSelected else { return }
        await model.reload()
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
            Menu {
              ShareLink(
                item: EventSharePayload.text(for: event, catalog: catalog)
              ) {
                Label("활동 공유", systemImage: "square.and.arrow.up")
              }
              .accessibilityHint("제목, 일시와 그룹명만 공유합니다.")
              .accessibilityIdentifier("event.detail.share")

              Button {
                calendarExportDraft = CalendarExportDraft(event: event)
              } label: {
                Label("Apple Calendar에 추가", systemImage: "calendar.badge.plus")
              }
              .accessibilityIdentifier("event.detail.calendar-export")

              if model.canManageEvent {
                Divider()

                Button {
                  presentEditor(for: event)
                } label: {
                  Label("정보 수정", systemImage: "pencil")
                }
                .accessibilityIdentifier("event.detail.edit")

                Button {
                  presentRescheduling(for: event)
                } label: {
                  Label("시간 변경", systemImage: "calendar.badge.clock")
                }
                .accessibilityIdentifier("event.detail.reschedule")

                Divider()

                Button(role: .destructive) {
                  showsCancelConfirmation = true
                } label: {
                  Label("활동 취소", systemImage: "trash")
                }
                .accessibilityIdentifier("event.detail.cancel")
              }
            } label: {
              Image(systemName: "ellipsis.circle")
            }
            .disabled(model.isMutating)
            .accessibilityLabel("활동 더 보기")
            .accessibilityIdentifier("event.detail.more")
          }
        }
      }
      .confirmationDialog(
        "활동을 취소할까요?",
        isPresented: $showsCancelConfirmation,
        titleVisibility: .visible
      ) {
        Button("활동 취소", role: .destructive) {
          Task { @MainActor [model] in
            _ = await model.cancelEvent()
          }
        }
        .accessibilityIdentifier("event.detail.cancel.confirm")
        Button("돌아가기", role: .cancel) {}
      } message: {
        Text("더 이상 참여하거나 일정을 변경할 수 없고 대기 명단은 비워집니다.")
      }
      .alert(
        "일정 조율을 열지 못했어요",
        isPresented: $reschedulePreparationFailure
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text("잠시 후 다시 시도해 주세요.")
      }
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
        description: "활동 상세를 다시 불러와 주세요.",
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
          model: model
        )
      } else {
        ContentUnavailableView(
          "활동을 찾을 수 없어요",
          systemImage: "questionmark.folder",
          description: Text("목록으로 돌아가 최신 활동을 확인해 주세요.")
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
    Task {
      do {
        let existingSession = try await environment
          .schedulingSessionRepository?
          .snapshot()
          .coordinatingSessions
          .first(where: { $0.rescheduleOf == event.id })
        guard model.canManageEvent,
          model.currentEvent?.id == event.id
        else { return }
        let draft =
          existingSession.map(EventCreationModel.resumedDraft(for:))
          ?? EventCreationModel.rescheduleDraft(
            for: event,
            catalog: catalog,
            clock: environment.clock
          )
        let schedulingModel = EventCreationModel(
          draft: draft,
          operation: .reschedule(event),
          catalog: catalog,
          scheduleRepository: environment.scheduleRepository,
          eventRepository: environment.eventRepository,
          schedulingSessionRepository:
            environment.schedulingSessionRepository,
          schedulingSessionID: existingSession?.id,
          appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
          clock: environment.clock
        )
        managementPresentation = EventManagementPresentation(
          content: .reschedule(schedulingModel)
        )
      } catch {
        reschedulePreparationFailure = true
      }
    }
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
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let event: Event
  let catalog: DemoCatalog
  let currentUserID: UUID
  let model: EventDetailModel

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
          if let location = event.location {
            Label(location, systemImage: "mappin.and.ellipse")
              .accessibilityIdentifier("event.detail.location")
          }

          HStack(spacing: 8) {
            Label(
              "주최 \(EventPresentation.creatorName(for: event, catalog: catalog))",
              systemImage: "crown"
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel("주최자")
            .accessibilityValue(
              Text(EventPresentation.creatorName(for: event, catalog: catalog))
            )
            .accessibilityIdentifier("event.detail.creator")

            if event.creatorID == currentUserID {
              Text("내가 만든 활동")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.accentColor.opacity(0.1), in: Capsule())
                .accessibilityIdentifier("event.detail.owned")
            }
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)

          if event.lifecycle == .cancelled {
            Divider()
            Label("취소된 활동", systemImage: "calendar.badge.exclamationmark")
              .font(.headline)
              .foregroundStyle(.red)
              .accessibilityIdentifier("event.detail.cancelled")
            Text("이 활동은 취소되어 참여와 일정 변경을 할 수 없어요.")
              .foregroundStyle(.secondary)
          } else if model.hasEnded {
            Divider()
            Label("종료된 활동", systemImage: "clock.badge.checkmark")
              .font(.headline)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("event.detail.ended")
            Text("이 활동은 종료되어 참여와 일정 변경을 할 수 없어요.")
              .foregroundStyle(.secondary)
          }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          Color(uiColor: .secondarySystemGroupedBackground),
          in: RoundedRectangle(cornerRadius: 20)
        )

        VStack(alignment: .leading, spacing: 14) {
          Text("참여 현황")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)

          LabeledContent("내 참여 상태") {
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
          .accessibilityLabel("내 참여 상태")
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

          VStack(alignment: .leading, spacing: 8) {
            Text("참여자 \(event.attendingCount)명")
              .font(.subheadline.weight(.semibold))
              .accessibilityIdentifier("event.detail.participants.count")

            if event.attendingCount == 0 {
              Text("아직 참여자가 없어요.")
                .foregroundStyle(.secondary)
            } else {
              ForEach(attendingParticipantIDs, id: \.self) { participantID in
                participantRow(participantID)
              }
            }
          }

          if event.capacity != nil {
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
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          Color(uiColor: .secondarySystemGroupedBackground),
          in: RoundedRectangle(cornerRadius: 16)
        )

        if event.creatorID == currentUserID,
          event.lifecycle == .active,
          !model.hasEnded,
          !event.waitlist.isEmpty
        {
          waitlistManagementSection
        }

      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .accessibilityIdentifier(
      "event.detail.\(event.id.uuidString.lowercased())"
    )
    .safeAreaInset(edge: .bottom) {
      if event.lifecycle == .active, !model.hasEnded {
        SwiftUI.Group {
          if dynamicTypeSize.isAccessibilitySize {
            ScrollView { attendanceActions }
              .frame(height: 260)
              .accessibilityElement(children: .contain)
              .accessibilityIdentifier("event.detail.actions")
          } else {
            attendanceActions
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
      }
    }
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

  private func participantRoleText(for participantID: UUID) -> String {
    let role = catalog.groups.first(where: { $0.id == event.groupID })?
      .role(of: participantID)
    switch role {
    case .organizer:
      return "운영진"
    case .member:
      return "구성원"
    case nil:
      return "역할 미확인"
    }
  }

  private func participantRow(_ participantID: UUID) -> some View {
    let name = participantName(for: participantID)
    let role = participantRoleText(for: participantID)
    let isCurrentUser = participantID == currentUserID
    let accessibilityParts = [name, isCurrentUser ? "나" : nil, role, "참여"]
      .compactMap { $0 }

    return HStack(spacing: 12) {
      Image(systemName: "person.crop.circle.fill")
        .font(.title2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(name)
            .font(.subheadline.weight(.semibold))
          if isCurrentUser {
            Text("나")
              .font(.caption.weight(.semibold))
              .foregroundStyle(Color.accentColor)
          }
        }
        Text(role)
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Spacer(minLength: 8)

      Label("참여", systemImage: "checkmark.circle.fill")
        .labelStyle(.iconOnly)
        .foregroundStyle(.green)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityParts.joined(separator: ", "))
    .accessibilityIdentifier(
      "event.detail.participant.\(participantID.uuidString.lowercased())"
    )
  }

  private var attendingParticipantIDs: [UUID] {
    event.participants
      .filter { $0.status == .attending }
      .map(\.userID)
      .sorted {
        if ($0 == currentUserID) != ($1 == currentUserID) {
          return $0 == currentUserID
        }
        let nameComparison = participantName(for: $0).localizedStandardCompare(
          participantName(for: $1)
        )
        if nameComparison != .orderedSame {
          return nameComparison == .orderedAscending
        }
        return $0.uuidString < $1.uuidString
      }
  }

  @ViewBuilder
  private var attendanceActions: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("내 참여")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)

      if !model.currentUserIsGroupMember {
        Text("이 활동의 그룹 멤버만 참여할 수 있어요.")
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("event.detail.participation.outsider")
      } else if let entry = event.waitlistEntry(for: currentUserID) {
        waitlistActions(for: entry)
      } else if event.participant(withID: currentUserID)?.status == .attending {
        Button(role: .destructive) {
          Task { @MainActor [model] in await model.leave() }
        } label: {
          Text("참여 취소").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(model.isMutating)
        .accessibilityIdentifier("event.detail.participation.leave")
      } else {
        Text(
          model.canJoinWaitlist
            ? "정원이 가득 찼어요. 대기를 신청할 수 있어요."
            : "아직 이 활동에 참여하지 않았어요."
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)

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
        } else {
          Button {
            Task { @MainActor [model] in await model.join() }
          } label: {
            Label("참여하기", systemImage: "checkmark.circle")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .disabled(model.isMutating)
          .accessibilityIdentifier("event.detail.participation.join")
        }
      }

      if model.isMutating {
        ProgressView("변경하는 중")
          .accessibilityIdentifier("event.detail.action.progress")
      }

      if let notice = model.actionNotice {
        actionNotice(notice)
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
        "자리가 생겼어요. 참여하기를 눌러 주세요.",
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

}

@MainActor
private struct EventDetailsEditorView: View {
  let event: Event
  let model: EventDetailModel
  let onCancel: () -> Void
  let onSaved: () -> Void

  @State private var title: String
  @State private var location: String
  @State private var capacityEnabled: Bool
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
    _location = State(initialValue: event.location ?? "")
    _capacityEnabled = State(initialValue: event.capacity != nil)
    _capacity = State(
      initialValue: max(1, event.capacity ?? event.reservedSeatCount)
    )
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("활동 이름", text: $title)
            .accessibilityIdentifier("event.edit.title")

          TextField("장소 (선택)", text: $location)
            .accessibilityIdentifier("event.edit.location")

          Toggle("정원 제한", isOn: $capacityEnabled)
            .accessibilityIdentifier("event.edit.capacity.enabled")

          if capacityEnabled {
            Stepper(value: $capacity, in: minimumCapacity...Int.max) {
              LabeledContent("정원", value: "\(capacity)명")
            }
            .accessibilityIdentifier("event.edit.capacity")
          }
        } header: {
          Text("기본 정보")
        } footer: {
          if capacityEnabled {
            Text(
              "현재 참여 인원과 제안 예약을 합친 \(minimumCapacity)명보다 정원을 작게 줄일 수 없어요."
            )
          } else {
            Text("정원 제한을 끄면 기존 대기자는 모두 참여자로 전환돼요.")
          }
        }

        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Label("활동 이름을 입력해 주세요.", systemImage: "exclamationmark.circle")
            .foregroundStyle(.red)
            .accessibilityIdentifier("event.edit.validation")
        }

        if showsError {
          Label(
            "활동 정보를 변경하지 못했어요. 다시 시도해 주세요.",
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.red)
          .accessibilityIdentifier("event.edit.error")
        }
      }
      .navigationTitle("활동 정보 수정")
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
      && (title != event.title
        || normalizedLocation != event.location
        || selectedCapacity != event.capacity)
  }

  private var normalizedLocation: String? {
    let normalized = location.trimmingCharacters(in: .whitespacesAndNewlines)
    return normalized.isEmpty ? nil : normalized
  }

  private var selectedCapacity: Int? {
    capacityEnabled ? capacity : nil
  }

  private func save() {
    showsError = false
    Task { @MainActor [model] in
      if await model.updateDetails(
        title: title,
        location: normalizedLocation,
        capacity: selectedCapacity
      ) {
        onSaved()
      } else {
        showsError = true
      }
    }
  }
}
