import Observation
import SwiftUI

@MainActor
@Observable
final class ScheduleTabModel {
  @ObservationIgnored
  private let scheduleRepository: any ScheduleRepository
  @ObservationIgnored
  private var reloadGeneration = 0

  private(set) var phase: SnapshotPhase<[ScheduleBlock]> = .idle

  init(scheduleRepository: any ScheduleRepository) {
    self.scheduleRepository = scheduleRepository
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let previousPhase = phase
    phase = .loading

    do {
      let snapshot = try await scheduleRepository.snapshot(
        includingBusyIntervalsFor: []
      )
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      phase = .loaded(snapshot.currentUserSchedules)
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
struct ScheduleTabRoot: View {
  private let isSelected: Bool
  @State private var model: ScheduleTabModel

  init(environment: AppEnvironment, isSelected: Bool) {
    self.isSelected = isSelected
    _model = State(
      initialValue: ScheduleTabModel(
        scheduleRepository: environment.scheduleRepository
      )
    )
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("일정")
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
    case .loaded(let schedules):
      if schedules.isEmpty {
        ContentUnavailableView(
          "등록된 일정이 없어요",
          systemImage: "calendar",
          description: Text("내 일정이 생기면 이곳에서 확인할 수 있어요.")
        )
        .accessibilityIdentifier("schedule.empty")
      } else {
        List(schedules) { schedule in
          VStack(alignment: .leading, spacing: 7) {
            Text(schedule.title)
              .font(.headline)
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
          .padding(.vertical, 4)
          .accessibilityIdentifier(
            "schedule.block.\(schedule.id.uuidString.lowercased())"
          )
        }
        .accessibilityIdentifier("schedule.content")
      }
    }
  }
}
