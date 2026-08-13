import Foundation
import XCTest

@testable import Moyeoba

final class DomainAndRuntimeTests: XCTestCase {
  func testRejectsBlankDomainNamesAndInvalidIntervals() {
    XCTAssertThrowsError(
      try UserProfile(
        id: UUID(),
        displayName: "  ",
        emailAddress: "user@moyeoba.invalid",
        isVerified: true
      )
    ) {
      XCTAssertEqual($0 as? DomainValidationError, .emptyDisplayName)
    }

    XCTAssertThrowsError(
      try Group(id: UUID(), name: "Group", members: [])
    ) {
      XCTAssertEqual($0 as? DomainValidationError, .groupHasNoMembers)
    }

    XCTAssertThrowsError(
      try ScheduleBlock(
        id: UUID(),
        ownerID: UUID(),
        title: "Schedule",
        start: Date(timeIntervalSinceReferenceDate: 100),
        end: Date(timeIntervalSinceReferenceDate: 100)
      )
    ) {
      XCTAssertEqual($0 as? DomainValidationError, .invalidScheduleInterval)
    }
  }

  func testGroupRequiresOrganizerAndRejectsDuplicateMembers() throws {
    let organizerID = UUID()
    let memberID = UUID()

    XCTAssertThrowsError(
      try Group(
        id: UUID(),
        name: "Group",
        members: [GroupMember(userID: memberID, role: .member)]
      )
    ) {
      XCTAssertEqual($0 as? DomainValidationError, .groupHasNoOrganizer)
    }

    XCTAssertThrowsError(
      try Group(
        id: UUID(),
        name: "Group",
        members: [
          GroupMember(userID: organizerID, role: .organizer),
          GroupMember(userID: organizerID, role: .member),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .duplicateGroupMember(organizerID)
      )
    }

    let group = try Group(
      id: UUID(),
      name: "Group",
      members: [
        GroupMember(userID: organizerID, role: .organizer),
        GroupMember(userID: memberID, role: .member),
      ]
    )

    XCTAssertEqual(group.memberIDs, [organizerID, memberID])
    XCTAssertEqual(group.role(of: organizerID), .organizer)
    XCTAssertEqual(group.role(of: memberID), .member)
    XCTAssertNil(group.role(of: UUID()))
  }

  func testRejectsInvalidEventParticipantAndWaitlistState() throws {
    let creatorID = UUID()
    let otherID = UUID()
    let start = MoyeobaTime.testReferenceDate
    let end = start.addingTimeInterval(60 * 60)

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 2,
        participants: [
          EventParticipant(userID: otherID, status: .pending),
        ],
        requiredParticipantIDs: [creatorID]
      )
    ) {
      XCTAssertEqual($0 as? DomainValidationError, .creatorNotParticipant)
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 2,
        participants: [
          EventParticipant(userID: creatorID, status: .attending),
          EventParticipant(userID: otherID, status: .waitlisted),
        ],
        requiredParticipantIDs: [creatorID]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .waitlistStatusMismatch(otherID)
      )
    }

    let missingParticipantID = UUID()
    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 2,
        participants: [
          EventParticipant(userID: creatorID, status: .attending),
          EventParticipant(userID: otherID, status: .pending),
        ],
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(
            participantID: missingParticipantID,
            requestedAt: start
          ),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .waitlistParticipantNotFound(missingParticipantID)
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 2,
        participants: [
          EventParticipant(userID: creatorID, status: .attending),
          EventParticipant(userID: otherID, status: .waitlisted),
        ],
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(participantID: otherID, requestedAt: start),
          WaitlistEntry(participantID: otherID, requestedAt: start),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .duplicateWaitlistEntry(otherID)
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 2,
        participants: [
          EventParticipant(userID: creatorID, status: .attending),
          EventParticipant(userID: otherID, status: .pending),
        ],
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(participantID: otherID, requestedAt: start),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .waitlistStatusMismatch(otherID)
      )
    }
  }

  func testRejectsInvalidWaitlistLifecycleAndOfferReservations() throws {
    let creatorID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000001"
    )!
    let firstID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000002"
    )!
    let secondID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000003"
    )!
    let start = MoyeobaTime.testReferenceDate
    let end = start.addingTimeInterval(3_600)
    let requestedAt = start.addingTimeInterval(-3_600)
    let participants = [
      EventParticipant(userID: creatorID, status: .attending),
      EventParticipant(userID: firstID, status: .waitlisted),
      EventParticipant(userID: secondID, status: .waitlisted),
    ]

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 3,
        participants: participants,
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(
            participantID: firstID,
            requestedAt: Date(timeIntervalSinceReferenceDate: .nan)
          ),
          WaitlistEntry(participantID: secondID, requestedAt: requestedAt),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .invalidWaitlistRequestedAt(firstID)
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 3,
        participants: participants,
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(
            participantID: firstID,
            requestedAt: requestedAt,
            status: .offered(expiresAt: requestedAt)
          ),
          WaitlistEntry(participantID: secondID, requestedAt: requestedAt),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .invalidWaitlistOfferExpiration(firstID)
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 3,
        participants: participants,
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(participantID: secondID, requestedAt: requestedAt),
          WaitlistEntry(participantID: firstID, requestedAt: requestedAt),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .waitlistEntriesOutOfOrder
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 1,
        participants: participants,
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(
            participantID: firstID,
            requestedAt: requestedAt,
            status: .offered(expiresAt: start.addingTimeInterval(86_400))
          ),
          WaitlistEntry(participantID: secondID, requestedAt: requestedAt),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .eventCapacityReservationsExceeded
      )
    }
  }

  func testEventRequiresExactNonemptyRequiredParticipantSet() throws {
    let creatorID = UUID()
    let otherID = UUID()
    let unknownID = UUID()
    let start = MoyeobaTime.testReferenceDate
    let end = start.addingTimeInterval(60 * 60)
    let participants = [
      EventParticipant(userID: creatorID, status: .attending),
      EventParticipant(userID: otherID, status: .pending),
    ]

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 1,
        participants: participants,
        requiredParticipantIDs: []
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .eventHasNoRequiredParticipants
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 1,
        participants: participants,
        requiredParticipantIDs: [creatorID, unknownID]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .requiredParticipantNotFound(unknownID)
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        title: "Event",
        start: start,
        end: end,
        capacity: 1,
        participants: participants,
        requiredParticipantIDs: [otherID]
      )
    ) {
      XCTAssertEqual($0 as? DomainValidationError, .creatorNotRequired)
    }

    let event = try Event(
      id: UUID(),
      groupID: UUID(),
      creatorID: creatorID,
      title: "Event",
      start: start,
      end: end,
      capacity: 1,
      participants: participants,
      requiredParticipantIDs: [creatorID, otherID]
    )

    XCTAssertEqual(event.requiredParticipantIDs, [creatorID, otherID])
    XCTAssertEqual(event.capacity, 1)
  }

  func testCancelledEventRejectsWaitlistState() {
    let creatorID = UUID()
    let otherID = UUID()
    let start = MoyeobaTime.testReferenceDate
    let end = start.addingTimeInterval(60 * 60)

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        lifecycle: .cancelled,
        title: "Event",
        start: start,
        end: end,
        capacity: 1,
        participants: [
          EventParticipant(userID: creatorID, status: .attending),
          EventParticipant(userID: otherID, status: .waitlisted),
        ],
        requiredParticipantIDs: [creatorID],
        waitlist: [
          WaitlistEntry(participantID: otherID, requestedAt: start),
        ]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .cancelledEventHasWaitlist
      )
    }

    XCTAssertThrowsError(
      try Event(
        id: UUID(),
        groupID: UUID(),
        creatorID: creatorID,
        lifecycle: .cancelled,
        title: "Event",
        start: start,
        end: end,
        capacity: 1,
        participants: [
          EventParticipant(userID: creatorID, status: .attending),
          EventParticipant(userID: otherID, status: .waitlisted),
        ],
        requiredParticipantIDs: [creatorID]
      )
    ) {
      XCTAssertEqual(
        $0 as? DomainValidationError,
        .cancelledEventHasWaitlistedParticipant(otherID)
      )
    }
  }

  func testSeoulCalendarIsMondayFirstAndReferenceDateIsStable() {
    let calendar = MoyeobaTime.seoulCalendar()
    let components = calendar.dateComponents(
      [.year, .month, .day, .hour, .minute, .weekday],
      from: MoyeobaTime.testReferenceDate
    )

    XCTAssertEqual(calendar.timeZone.identifier, "Asia/Seoul")
    XCTAssertEqual(calendar.firstWeekday, 2)
    XCTAssertEqual(components.year, 2026)
    XCTAssertEqual(components.month, 3)
    XCTAssertEqual(components.day, 2)
    XCTAssertEqual(components.hour, 9)
    XCTAssertEqual(components.minute, 0)
    XCTAssertEqual(components.weekday, 2)
  }

  func testFixedClockReturnsInjectedDate() {
    let referenceDate = MoyeobaTime.testReferenceDate
    XCTAssertEqual(AppClock.fixed(referenceDate).now(), referenceDate)
  }

  func testDeterministicUUIDGeneratorPreservesOrderAndCopyIsolation() throws {
    let first = UUID(uuidString: "00000000-0000-4000-8000-000000000101")!
    let second = UUID(uuidString: "00000000-0000-4000-8000-000000000102")!
    var generator = UUIDGenerator.deterministic([first, second])
    var copy = generator

    XCTAssertEqual(try generator.next(), first)
    XCTAssertEqual(try generator.next(), second)
    XCTAssertThrowsError(try generator.next()) {
      XCTAssertEqual($0 as? UUIDGenerationError, .sequenceExhausted)
    }
    XCTAssertEqual(try copy.next(), first)
  }

  func testDemoCatalogUsesVerifiedClearlyFictionalIdentities() {
    let catalog = DemoCatalog.standard

    XCTAssertTrue(catalog.currentUser.isVerified)
    XCTAssertTrue(catalog.users.contains(catalog.currentUser))
    XCTAssertTrue(
      catalog.users.allSatisfy { $0.emailAddress.hasSuffix(".invalid") }
    )
    XCTAssertEqual(Set(catalog.users.map(\.id)).count, catalog.users.count)
    XCTAssertEqual(
      Set(catalog.groups.flatMap(\.memberIDs)),
      Set(catalog.users.map(\.id))
    )
  }

  func testDemoScenariosAreDeterministicAndInternallyValid() {
    XCTAssertTrue(DemoScenarios.empty.schedules.isEmpty)
    XCTAssertTrue(DemoScenarios.empty.events.isEmpty)
    XCTAssertEqual(
      DemoScenarios.capacityFull.events.first?.attendingCount,
      DemoScenarios.capacityFull.events.first?.capacity
    )
    XCTAssertEqual(
      DemoScenarios.currentUserWaitlisted.events.first?
        .participant(withID: DemoCatalog.standard.currentUser.id)?.status,
      .waitlisted
    )
    XCTAssertEqual(
      DemoScenarios.currentUserWaitlisted.events.first?.waitlist,
      [
        WaitlistEntry(
          participantID: DemoCatalog.standard.currentUser.id,
          requestedAt: MoyeobaTime.testReferenceDate.addingTimeInterval(-3_600)
        ),
      ]
    )
    XCTAssertEqual(
      DemoScenarios.noSchedulingCandidates.schedules.map(\.start),
      DemoScenarios.noSchedulingCandidateRanges.map(\.start)
    )
  }
}
