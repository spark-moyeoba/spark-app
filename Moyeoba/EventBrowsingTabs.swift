import Observation
import SwiftUI

@MainActor
@Observable
final class HomeTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private var reloadGeneration = 0

  private(set) var phase: SnapshotPhase<[Event]> = .idle

  init(eventRepository: any EventRepository) {
    self.eventRepository = eventRepository
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let previousPhase = phase
    phase = .loading

    do {
      let snapshot = try await eventRepository.snapshot()
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .loaded(snapshot.events)
    } catch is CancellationError {
      guard generation == reloadGeneration else { return }
      phase = previousPhase
    } catch {
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .failed
    }
  }
}

@MainActor
@Observable
final class EventsTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private var reloadGeneration = 0

  private(set) var phase: SnapshotPhase<[Event]> = .idle

  init(eventRepository: any EventRepository) {
    self.eventRepository = eventRepository
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let previousPhase = phase
    phase = .loading

    do {
      let snapshot = try await eventRepository.snapshot()
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .loaded(snapshot.events)
    } catch is CancellationError {
      guard generation == reloadGeneration else { return }
      phase = previousPhase
    } catch {
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .failed
    }
  }
}

@MainActor
struct HomeTabRoot: View {
  private let currentUser: UserProfile
  private let isSelected: Bool
  @State private var model: HomeTabModel

  init(environment: AppEnvironment, isSelected: Bool) {
    currentUser = environment.catalog.currentUser
    self.isSelected = isSelected
    _model = State(
      initialValue: HomeTabModel(
        eventRepository: environment.eventRepository
      )
    )
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("홈")
    }
    .task(id: isSelected) {
      guard isSelected else { return }
      await model.reload()
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .idle, .loading:
      SnapshotLoadingView()
    case .failed:
      SnapshotFailureView()
    case .loaded(let events):
      if let event = events.first {
        List {
          Section {
            VStack(alignment: .leading, spacing: 6) {
              Text("\(currentUser.displayName)님, 안녕하세요")
                .font(.title2.bold())
              Text("함께할 모임을 한눈에 확인해 보세요.")
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
          }

          Section("모임") {
            EventSummaryRow(
              event: event,
              accessibilityIdentifier: "home.event.\(event.id.uuidString.lowercased())"
            )
          }
        }
        .accessibilityIdentifier("home.content")
      } else {
        ContentUnavailableView(
          "예정된 모임이 없어요",
          systemImage: "calendar.badge.clock",
          description: Text("새 모임이 생기면 홈에서 바로 확인할 수 있어요.")
        )
        .accessibilityIdentifier("home.empty")
      }
    }
  }
}

@MainActor
struct EventsTabRoot: View {
  private let isSelected: Bool
  @State private var model: EventsTabModel

  init(environment: AppEnvironment, isSelected: Bool) {
    self.isSelected = isSelected
    _model = State(
      initialValue: EventsTabModel(
        eventRepository: environment.eventRepository
      )
    )
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("모임")
    }
    .task(id: isSelected) {
      guard isSelected else { return }
      await model.reload()
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .idle, .loading:
      SnapshotLoadingView()
    case .failed:
      SnapshotFailureView()
    case .loaded(let events):
      if events.isEmpty {
        ContentUnavailableView(
          "모임이 없어요",
          systemImage: "person.3",
          description: Text("참여할 모임이 생기면 여기에 표시돼요.")
        )
        .accessibilityIdentifier("events.empty")
      } else {
        List(events) { event in
          EventSummaryRow(
            event: event,
            accessibilityIdentifier: "events.event.\(event.id.uuidString.lowercased())"
          )
        }
        .accessibilityIdentifier("events.content")
      }
    }
  }
}

private struct EventSummaryRow: View {
  let event: Event
  let accessibilityIdentifier: String

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(event.title)
        .font(.headline)
      Label(
        MoyeobaDateText.interval(start: event.start, end: event.end),
        systemImage: "clock"
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      Label(
        "참석 \(event.attendingCount)명 · 정원 \(event.capacity)명",
        systemImage: "person.2"
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
    }
    .padding(.vertical, 4)
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}
