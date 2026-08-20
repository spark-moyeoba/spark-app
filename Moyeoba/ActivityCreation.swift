import Foundation
import Observation
import SwiftUI

struct ActivityCreationDraft: Hashable, Sendable {
  var title: String
  var groupID: UUID
  var start: Date
  var end: Date
  var location: String
}

enum ActivityCreationInputError: Error, Equatable, Sendable {
  case emptyTitle
  case unknownGroup(UUID)
  case creatorNotInGroup
  case invalidInterval
  case startNotFuture
}

enum ActivityCreationFailure: Error, Equatable, Sendable {
  case input(ActivityCreationInputError)
  case repositoryUnavailable
}

enum ActivityCreationPhase: Equatable, Sendable {
  case editing
  case saving
  case created(Event)
  case failed(ActivityCreationFailure)
}

@MainActor
@Observable
final class ActivityCreationModel {
  @ObservationIgnored
  private let catalog: DemoCatalog
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let clock: AppClock

  private var storedDraft: ActivityCreationDraft

  var draft: ActivityCreationDraft {
    get { storedDraft }
    set {
      guard phase != .saving, !isCreated else { return }
      guard newValue != storedDraft else { return }
      storedDraft = newValue
      phase = .editing
    }
  }

  private(set) var phase: ActivityCreationPhase = .editing

  init(
    draft: ActivityCreationDraft,
    catalog: DemoCatalog,
    eventRepository: any EventRepository,
    clock: AppClock = .system()
  ) {
    storedDraft = draft
    self.catalog = catalog
    self.eventRepository = eventRepository
    self.clock = clock
  }

  var isSaving: Bool {
    phase == .saving
  }

  var isCreated: Bool {
    if case .created = phase { return true }
    return false
  }

  func setStart(_ start: Date) {
    guard !isSaving, !isCreated else { return }
    let duration = max(30 * 60, draft.end.timeIntervalSince(draft.start))
    var updated = draft
    updated.start = start
    if updated.end <= start {
      updated.end = start.addingTimeInterval(duration)
    }
    draft = updated
  }

  @discardableResult
  func create() async -> Event? {
    guard !isSaving, !isCreated else { return nil }

    do {
      let input = try creationInput()
      phase = .saving
      let event = try await eventRepository.create(
        input,
        actingUserID: catalog.currentUser.id
      )
      phase = .created(event)
      return event
    } catch let error as ActivityCreationInputError {
      phase = .failed(.input(error))
      return nil
    } catch let error as EventRepositoryError {
      phase = .failed(Self.failure(for: error))
      return nil
    } catch is CancellationError {
      phase = .editing
      return nil
    } catch {
      phase = .failed(.repositoryUnavailable)
      return nil
    }
  }

  static func defaultDraft(
    catalog: DemoCatalog,
    clock: AppClock = .system()
  ) -> ActivityCreationDraft {
    guard let group = catalog.groups.first else {
      preconditionFailure("An activity requires an initial group")
    }
    let start = nextHalfHour(after: clock.now())
    return ActivityCreationDraft(
      title: "",
      groupID: group.id,
      start: start,
      end: start.addingTimeInterval(60 * 60),
      location: ""
    )
  }

  private func creationInput() throws -> EventCreationInput {
    let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else {
      throw ActivityCreationInputError.emptyTitle
    }
    guard let group = catalog.groups.first(where: { $0.id == draft.groupID })
    else {
      throw ActivityCreationInputError.unknownGroup(draft.groupID)
    }
    guard group.memberIDs.contains(catalog.currentUser.id) else {
      throw ActivityCreationInputError.creatorNotInGroup
    }
    guard draft.start.timeIntervalSinceReferenceDate.isFinite,
      draft.end.timeIntervalSinceReferenceDate.isFinite,
      draft.start < draft.end
    else {
      throw ActivityCreationInputError.invalidInterval
    }
    guard draft.start > clock.now() else {
      throw ActivityCreationInputError.startNotFuture
    }

    return EventCreationInput(
      groupID: draft.groupID,
      creatorID: catalog.currentUser.id,
      title: title,
      location: draft.location,
      start: draft.start,
      end: draft.end,
      capacity: nil
    )
  }

  private static func failure(
    for error: EventRepositoryError
  ) -> ActivityCreationFailure {
    switch error {
    case .emptyTitle:
      .input(.emptyTitle)
    case .invalidInterval:
      .input(.invalidInterval)
    case .startInPast:
      .input(.startNotFuture)
    case .groupNotFound(let groupID):
      .input(.unknownGroup(groupID))
    case .currentUserNotGroupMember:
      .input(.creatorNotInGroup)
    default:
      .repositoryUnavailable
    }
  }

  private static func nextHalfHour(after date: Date) -> Date {
    let interval: TimeInterval = 30 * 60
    let reference = date.timeIntervalSinceReferenceDate
    var rounded = ceil(reference / interval) * interval
    if rounded <= reference {
      rounded += interval
    }
    return Date(timeIntervalSinceReferenceDate: rounded)
  }
}

@MainActor
struct ActivityCreationView: View {
  @Bindable var model: ActivityCreationModel
  let catalog: DemoCatalog
  let onCancel: () -> Void
  let onCreated: (Event) -> Void

  @FocusState private var focusedField: Field?

  private enum Field {
    case title
    case location
  }

  private var selectedGroupName: String {
    catalog.groups.first(where: { $0.id == model.draft.groupID })?.name
      ?? "선택되지 않음"
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("활동 정보") {
          TextField("활동 이름", text: $model.draft.title)
            .focused($focusedField, equals: .title)
            .accessibilityIdentifier("activity.creation.title")

          VStack(alignment: .leading, spacing: 8) {
            Text("그룹")
              .font(.subheadline.weight(.semibold))
              .accessibilityHidden(true)
            Picker("그룹", selection: $model.draft.groupID) {
              ForEach(catalog.groups) { group in
                Text(group.name).tag(group.id)
              }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("그룹")
            .accessibilityValue(selectedGroupName)
            .accessibilityIdentifier("activity.creation.group")
          }

          TextField("장소 (선택)", text: $model.draft.location)
            .focused($focusedField, equals: .location)
            .accessibilityIdentifier("activity.creation.location")
        }

        Section("날짜와 시간") {
          DatePicker(
            "시작",
            selection: Binding(
              get: { model.draft.start },
              set: { model.setStart($0) }
            ),
            displayedComponents: [.date, .hourAndMinute]
          )
          .accessibilityIdentifier("activity.creation.start")

          DatePicker(
            "종료",
            selection: $model.draft.end,
            displayedComponents: [.date, .hourAndMinute]
          )
          .accessibilityIdentifier("activity.creation.end")
        }

        if let failure = displayedFailure {
          Section {
            Label(message(for: failure), systemImage: "exclamationmark.circle")
              .foregroundStyle(.red)
              .accessibilityIdentifier("activity.creation.error")
          }
        }
      }
      .navigationTitle("활동 만들기")
      .navigationBarTitleDisplayMode(.inline)
      .accessibilityIdentifier("activity.creation.form")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("취소", action: onCancel)
            .disabled(model.isSaving)
            .accessibilityIdentifier("activity.creation.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("만들기") {
            focusedField = nil
            Task { @MainActor [model] in
              if let event = await model.create() {
                onCreated(event)
              }
            }
          }
          .disabled(model.isSaving || model.isCreated)
          .accessibilityIdentifier("activity.creation.save")
        }
      }
      .overlay {
        if model.isSaving {
          ProgressView("활동 저장 중")
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("activity.creation.progress")
        }
      }
      .interactiveDismissDisabled(model.isSaving)
    }
    .environment(\.calendar, MoyeobaTime.seoulCalendar())
    .environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
  }

  private var displayedFailure: ActivityCreationFailure? {
    guard case .failed(let failure) = model.phase else { return nil }
    return failure
  }

  private func message(for failure: ActivityCreationFailure) -> String {
    switch failure {
    case .input(.emptyTitle):
      "활동 이름을 입력해 주세요."
    case .input(.unknownGroup), .input(.creatorNotInGroup):
      "참여 중인 그룹을 다시 선택해 주세요."
    case .input(.invalidInterval):
      "종료 시간은 시작 시간보다 늦어야 해요."
    case .input(.startNotFuture):
      "현재보다 이후 시간을 선택해 주세요."
    case .repositoryUnavailable:
      "활동을 저장하지 못했어요. 다시 시도해 주세요."
    }
  }
}
