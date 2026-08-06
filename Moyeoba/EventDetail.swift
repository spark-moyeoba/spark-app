import Observation
import SwiftUI

@MainActor
@Observable
final class EventDetailModel {
  @ObservationIgnored
  private let eventID: UUID
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<Event?> = .idle

  private(set) var phase: SnapshotPhase<Event?> = .idle

  init(
    eventID: UUID,
    eventRepository: any EventRepository
  ) {
    self.eventID = eventID
    self.eventRepository = eventRepository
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
}

@MainActor
struct EventDetailRoot: View {
  private let catalog: DemoCatalog
  private let currentUserID: UUID
  private let isSelected: Bool
  @State private var model: EventDetailModel

  init(
    environment: AppEnvironment,
    eventID: UUID,
    isSelected: Bool
  ) {
    catalog = environment.catalog
    currentUserID = environment.catalog.currentUser.id
    self.isSelected = isSelected
    _model = State(
      initialValue: EventDetailModel(
        eventID: eventID,
        eventRepository: environment.eventRepository
      )
    )
  }

  var body: some View {
    content
      .navigationTitle("모임 상세")
      .navigationBarTitleDisplayMode(.inline)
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
          currentUserID: currentUserID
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
}

private struct EventDetailContent: View {
  let event: Event
  let catalog: DemoCatalog
  let currentUserID: UUID

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 10) {
          Text(event.title)
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
          Label(
            MoyeobaDateText.interval(start: event.start, end: event.end),
            systemImage: "clock"
          )
          Label(
            EventPresentation.groupName(for: event, catalog: catalog),
            systemImage: "person.3"
          )
        }
        .padding(.vertical, 6)
      }

      Section("참여 정보") {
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

        LabeledContent("참석 인원") {
          Text("\(event.attendingCount) / \(event.capacity)명")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("참석 인원")
        .accessibilityValue(
          Text("\(event.attendingCount) / \(event.capacity)명")
        )
        .accessibilityIdentifier("event.detail.capacity")

        if !event.waitlist.isEmpty {
          LabeledContent("대기 인원") {
            Text("\(event.waitlist.count)명")
          }
          .accessibilityElement(children: .combine)
          .accessibilityLabel("대기 인원")
          .accessibilityValue(Text("\(event.waitlist.count)명"))
        }
      }

      Section("만든 사람") {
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
    }
    .accessibilityIdentifier(
      "event.detail.\(event.id.uuidString.lowercased())"
    )
  }
}
