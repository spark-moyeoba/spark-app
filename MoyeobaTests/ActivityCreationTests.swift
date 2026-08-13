import XCTest

@testable import Moyeoba

final class ActivityCreationTests: XCTestCase {
  @MainActor
  func testDirectCreationCallsOnlyEventCreateOnceWithCreatorParticipation()
    async throws
  {
    let catalog = DemoCatalog.standard
    let repository = ActivityCreationEventRepositorySpy(eventID: uuid(601))
    let start = MoyeobaTime.testReferenceDate.addingTimeInterval(3_600)
    let model = ActivityCreationModel(
      draft: ActivityCreationDraft(
        title: "  저녁 산책  ",
        groupID: catalog.groups[0].id,
        start: start,
        end: start.addingTimeInterval(3_600),
        location: "  서울숲  "
      ),
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let creationResult = await model.create()
    let created = try XCTUnwrap(creationResult)

    XCTAssertEqual(repository.createCallCount, 1)
    let call = try XCTUnwrap(repository.createCalls.first)
    XCTAssertEqual(call.actingUserID, catalog.currentUser.id)
    XCTAssertEqual(call.input.title, "저녁 산책")
    XCTAssertEqual(call.input.location, "  서울숲  ")
    XCTAssertNil(call.input.capacity)
    XCTAssertEqual(
      created.participants,
      [EventParticipant(userID: catalog.currentUser.id, status: .attending)]
    )
    XCTAssertEqual(created.location, "서울숲")
    XCTAssertEqual(model.phase, .created(created))

    let duplicateResult = await model.create()
    XCTAssertNil(duplicateResult)
    XCTAssertEqual(repository.createCallCount, 1)
  }

  @MainActor
  func testInvalidDirectCreationNeverMutatesRepository() async {
    let catalog = DemoCatalog.standard
    let repository = ActivityCreationEventRepositorySpy(eventID: uuid(602))
    let model = ActivityCreationModel(
      draft: ActivityCreationDraft(
        title: "   ",
        groupID: catalog.groups[0].id,
        start: MoyeobaTime.testReferenceDate,
        end: MoyeobaTime.testReferenceDate.addingTimeInterval(3_600),
        location: ""
      ),
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let blankResult = await model.create()
    XCTAssertNil(blankResult)
    XCTAssertEqual(model.phase, .failed(.input(.emptyTitle)))
    XCTAssertEqual(repository.createCallCount, 0)

    var revised = model.draft
    revised.title = "산책"
    model.draft = revised
    let pastResult = await model.create()
    XCTAssertNil(pastResult)
    XCTAssertEqual(model.phase, .failed(.input(.startNotFuture)))
    XCTAssertEqual(repository.createCallCount, 0)
  }

  @MainActor
  func testSavingLocksDraftAndDuplicateSubmission() async throws {
    let catalog = DemoCatalog.standard
    let repository = ActivityCreationEventRepositorySpy(
      eventID: uuid(603),
      suspendsCreate: true
    )
    let start = MoyeobaTime.testReferenceDate.addingTimeInterval(3_600)
    let original = ActivityCreationDraft(
      title: "러닝",
      groupID: catalog.groups[0].id,
      start: start,
      end: start.addingTimeInterval(3_600),
      location: "한강"
    )
    let model = ActivityCreationModel(
      draft: original,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let first = Task { @MainActor in await model.create() }
    await repository.waitUntilCreateIsPending()
    XCTAssertEqual(model.phase, .saving)

    var attempted = model.draft
    attempted.title = "중복 저장"
    model.draft = attempted
    XCTAssertEqual(model.draft, original)
    let duplicateResult = await model.create()
    XCTAssertNil(duplicateResult)
    XCTAssertEqual(repository.createCallCount, 1)

    repository.resumeCreate()
    let firstResult = await first.value
    let created = try XCTUnwrap(firstResult)
    XCTAssertEqual(model.phase, .created(created))
    XCTAssertEqual(repository.createCallCount, 1)
  }

  @MainActor
  func testDefaultDraftStartsAtNextHalfHourAndOneHourDuration() {
    let now = Date(timeIntervalSinceReferenceDate: 12_345)
    let draft = ActivityCreationModel.defaultDraft(
      catalog: .standard,
      clock: .fixed(now)
    )

    XCTAssertGreaterThan(draft.start, now)
    XCTAssertEqual(
      draft.start.timeIntervalSinceReferenceDate.truncatingRemainder(
        dividingBy: 30 * 60
      ),
      0
    )
    XCTAssertEqual(draft.end.timeIntervalSince(draft.start), 60 * 60)
    XCTAssertEqual(draft.groupID, DemoCatalog.standard.groups[0].id)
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

private struct ActivityCreationCall: Equatable {
  let input: EventCreationInput
  let actingUserID: UUID
}

private enum ActivityCreationTestError: Error {
  case unsupported
}

@MainActor
private final class ActivityCreationEventRepositorySpy: EventRepository {
  private let eventID: UUID
  private let suspendsCreate: Bool
  private var pendingCreate: CheckedContinuation<Event, any Error>?
  private var pendingWaiters: [CheckedContinuation<Void, Never>] = []
  private(set) var createCalls: [ActivityCreationCall] = []

  init(eventID: UUID, suspendsCreate: Bool = false) {
    self.eventID = eventID
    self.suspendsCreate = suspendsCreate
  }

  var createCallCount: Int { createCalls.count }

  func waitUntilCreateIsPending() async {
    guard pendingCreate == nil else { return }
    await withCheckedContinuation { continuation in
      pendingWaiters.append(continuation)
    }
  }

  func resumeCreate() {
    guard let continuation = pendingCreate,
      let call = createCalls.last
    else { return }
    pendingCreate = nil
    continuation.resume(with: Result { try makeEvent(from: call.input) })
  }

  func snapshot() async throws -> EventSnapshot {
    throw ActivityCreationTestError.unsupported
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    createCalls.append(
      ActivityCreationCall(input: input, actingUserID: actingUserID)
    )
    guard suspendsCreate else { return try makeEvent(from: input) }
    return try await withCheckedThrowingContinuation { continuation in
      pendingCreate = continuation
      let waiters = pendingWaiters
      pendingWaiters.removeAll()
      waiters.forEach { $0.resume() }
    }
  }

  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    throw ActivityCreationTestError.unsupported
  }

  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    throw ActivityCreationTestError.unsupported
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    throw ActivityCreationTestError.unsupported
  }

  private func makeEvent(from input: EventCreationInput) throws -> Event {
    try Event(
      id: eventID,
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      location: input.location,
      start: input.start,
      end: input.end,
      capacity: input.capacity,
      participants: [
        EventParticipant(userID: input.creatorID, status: .attending)
      ]
    )
  }
}
