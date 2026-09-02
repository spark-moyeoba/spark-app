import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class EventsTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<[Event]> = .idle

  private(set) var phase: SnapshotPhase<[Event]> = .idle
  private(set) var snapshotDate: Date

  init(
    eventRepository: any EventRepository,
    clock: AppClock = .system()
  ) {
    self.eventRepository = eventRepository
    self.clock = clock
    snapshotDate = clock.now()
  }

  var upcomingEvents: [Event] {
    guard case .loaded(let events) = phase else { return [] }
    return events.filter { $0.start >= snapshotDate }
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let requestedAt = clock.now()
    let previousPhase: SnapshotPhase<[Event]>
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
        EventBrowsingOrdering.sorted(snapshot.events)
      )
      snapshotDate = requestedAt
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
}

@MainActor
struct EventsTabRoot: View {
  private let environment: AppEnvironment
  private let isSelected: Bool
  @State private var model: EventsTabModel
  @State private var creationPresentation: EventCreationPresentation?
  @State private var activityCreationPresentation: ActivityCreationPresentation?

  init(environment: AppEnvironment, isSelected: Bool) {
    self.environment = environment
    self.isSelected = isSelected
    _model = State(
      initialValue: EventsTabModel(
        eventRepository: environment.eventRepository,
        clock: environment.clock
      )
    )
    _creationPresentation = State(initialValue: nil)
    _activityCreationPresentation = State(initialValue: nil)
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("모임")
        .navigationDestination(for: EventBrowsingRoute.self) { route in
          destination(for: route)
        }
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Menu {
              Button {
                presentActivityCreation()
              } label: {
                Label("활동 만들기", systemImage: "calendar.badge.plus")
              }
              .accessibilityIdentifier("events.add.activity")

              Button {
                presentScheduling()
              } label: {
                Label("일정 만들기", systemImage: "calendar.badge.clock")
              }
              .accessibilityIdentifier("events.add.scheduling")
            } label: {
              Label("만들기", systemImage: "plus")
            }
            .disabled(
              creationPresentation != nil
                || activityCreationPresentation != nil
                || environment.catalog.groups.isEmpty
            )
            .accessibilityIdentifier("events.add")
          }
        }
    }
    .sheet(item: $creationPresentation) { presentation in
      EventCreationFlowView(
        model: presentation.model,
        catalog: environment.catalog,
        onCancel: { creationPresentation = nil },
        onCreated: { _ in
          creationPresentation = nil
          Task { @MainActor [model] in await model.reload() }
        }
      )
    }
    .sheet(item: $activityCreationPresentation) { presentation in
      ActivityCreationView(
        model: presentation.model,
        catalog: environment.catalog,
        onCancel: { activityCreationPresentation = nil },
        onCreated: { _ in
          activityCreationPresentation = nil
          Task { @MainActor [model] in await model.reload() }
        }
      )
    }
    .task(id: isSelected) {
      guard isSelected else { return }
      await model.reload()
    }
  }

  @ViewBuilder
  private func destination(for route: EventBrowsingRoute) -> some View {
    switch route {
    case .detail(let eventID):
      EventDetailRoot(
        environment: environment,
        eventID: eventID,
        isSelected: isSelected,
        onEventChanged: {
          Task { @MainActor [model] in await model.reload() }
        }
      )
    case .group(let groupID):
      GroupDetailRoot(
        environment: environment,
        groupID: groupID,
        isSelected: isSelected
      )
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .idle, .loading:
      SnapshotLoadingView()
    case .failed:
      EventSnapshotFailureView(
        description: "예정된 모임을 다시 불러와 주세요.",
        accessibilityIdentifier: "events.error"
      ) {
        Task { @MainActor [model] in await model.reload() }
      }
    case .loaded:
      VStack(spacing: 0) {
        GroupEntryStrip(groups: environment.catalog.groups)
        Divider()
        if model.upcomingEvents.isEmpty {
          ContentUnavailableView {
            Label("예정된 모임이 없어요", systemImage: "person.3")
              .accessibilityIdentifier("events.empty")
          } description: {
            Text("시간이 정해졌다면 활동을 만들고, 아니라면 일정을 조율해 보세요.")
          } actions: {
            Button("활동 만들기") {
              presentActivityCreation()
            }
            .buttonStyle(.borderedProminent)
            .disabled(environment.catalog.groups.isEmpty)
            .accessibilityIdentifier("events.empty.activity")

            Button("일정 만들기") {
              presentScheduling()
            }
            .buttonStyle(.bordered)
            .disabled(environment.catalog.groups.isEmpty)
            .accessibilityIdentifier("events.empty.scheduling")
          }
        } else {
          ScrollView {
            LazyVStack(spacing: 12) {
              ForEach(model.upcomingEvents) { event in
                NavigationLink(value: EventBrowsingRoute.detail(event.id)) {
                  EventSummaryRow(
                    event: event,
                    catalog: environment.catalog,
                    currentUserID: environment.catalog.currentUser.id
                  )
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(event.title)
                .accessibilityValue(
                  EventPresentation.accessibilitySummary(
                    for: event,
                    catalog: environment.catalog,
                    currentUserID: environment.catalog.currentUser.id
                  )
                )
                .accessibilityHint("모임 상세를 엽니다.")
                .accessibilityIdentifier(
                  "events.event.\(event.id.uuidString.lowercased())"
                )
              }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
          }
          .background(Color(uiColor: .systemGroupedBackground))
          .accessibilityIdentifier("events.content")
        }
      }
    }
  }

  private func presentScheduling() {
    guard creationPresentation == nil,
      activityCreationPresentation == nil,
      !environment.catalog.groups.isEmpty
    else {
      return
    }
    let creationModel = EventCreationModel(
      draft: EventCreationModel.defaultDraft(
        catalog: environment.catalog,
        clock: environment.clock
      ),
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      schedulingSessionRepository:
        environment.schedulingSessionRepository,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )
    creationPresentation = EventCreationPresentation(model: creationModel)
  }

  private func presentActivityCreation() {
    guard creationPresentation == nil,
      activityCreationPresentation == nil,
      !environment.catalog.groups.isEmpty
    else {
      return
    }
    let creationModel = ActivityCreationModel(
      draft: ActivityCreationModel.defaultDraft(
        catalog: environment.catalog,
        clock: environment.clock
      ),
      catalog: environment.catalog,
      eventRepository: environment.eventRepository,
      clock: environment.clock
    )
    activityCreationPresentation = ActivityCreationPresentation(
      model: creationModel
    )
  }
}

@MainActor
private struct EventCreationPresentation: Identifiable {
  let id = UUID()
  let model: EventCreationModel
}

@MainActor
private struct ActivityCreationPresentation: Identifiable {
  let id = UUID()
  let model: ActivityCreationModel
}
