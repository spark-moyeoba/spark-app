import Foundation

enum DemoCatalogError: Error, Equatable, Sendable {
  case currentUserNotFound
  case currentUserNotVerified
  case duplicateUserID(UUID)
  case duplicateGroupID(UUID)
  case unknownGroupMember(UUID)
}

struct DemoCatalog: Hashable, Sendable {
  let currentUser: UserProfile
  let users: [UserProfile]
  let groups: [Group]

  init(
    currentUser: UserProfile,
    users: [UserProfile],
    groups: [Group]
  ) throws {
    var userIDs: Set<UUID> = []
    for user in users {
      guard userIDs.insert(user.id).inserted else {
        throw DemoCatalogError.duplicateUserID(user.id)
      }
    }
    guard userIDs.contains(currentUser.id) else {
      throw DemoCatalogError.currentUserNotFound
    }
    guard currentUser.isVerified else {
      throw DemoCatalogError.currentUserNotVerified
    }

    var groupIDs: Set<UUID> = []
    for group in groups {
      guard groupIDs.insert(group.id).inserted else {
        throw DemoCatalogError.duplicateGroupID(group.id)
      }
      for memberID in group.memberIDs where !userIDs.contains(memberID) {
        throw DemoCatalogError.unknownGroupMember(memberID)
      }
    }

    self.currentUser = currentUser
    self.users = users
    self.groups = groups
  }

  func user(withID id: UUID) -> UserProfile? {
    users.first(where: { $0.id == id })
  }

  static let standard: DemoCatalog = DemoDataFactory.makeCatalog()
}

struct DemoScenario: Hashable, Sendable {
  let catalog: DemoCatalog
  let schedules: [ScheduleBlock]
  let participantBusyIntervals: [ParticipantBusyIntervals]
  let events: [Event]
  let schedulingSessions: [SchedulingSession]

  init(
    catalog: DemoCatalog,
    schedules: [ScheduleBlock],
    participantBusyIntervals: [ParticipantBusyIntervals],
    events: [Event],
    schedulingSessions: [SchedulingSession] = []
  ) {
    self.catalog = catalog
    self.schedules = schedules
    self.participantBusyIntervals = participantBusyIntervals
    self.events = events
    self.schedulingSessions = schedulingSessions
  }
}

enum DemoScenarios {
  static let multipleGroups = DemoDataFactory.makeMultipleGroupsScenario()
  static let standard = DemoDataFactory.makeStandardScenario()
  static let empty = DemoDataFactory.makeEmptyScenario()
  static let noGroups = DemoDataFactory.makeNoGroupsScenario()
  static let capacityFull = DemoDataFactory.makeCapacityFullScenario()
  static let currentUserWaitlisted =
    DemoDataFactory.makeCurrentUserWaitlistedScenario()
  static let waitlistManagement =
    DemoDataFactory.makeWaitlistManagementScenario()
  static let currentUserOffered =
    DemoDataFactory.makeCurrentUserOfferedScenario(offerExpiresAtNow: false)
  static let currentUserOfferExpired =
    DemoDataFactory.makeCurrentUserOfferedScenario(offerExpiresAtNow: true)
  static let noSchedulingCandidates =
    DemoDataFactory.makeNoSchedulingCandidatesScenario()
  static let accessibilityCoordinatingSession =
    DemoDataFactory.makeAccessibilityCoordinatingSessionScenario()

  static let noSchedulingCandidateRanges = (0..<3).map {
    DemoDataFactory.interval(
      dayOffset: $0,
      startHour: 9,
      endHour: 18
    )
  }

  static func standard(relativeTo referenceDate: Date) throws -> DemoScenario {
    try DemoDataFactory.makeStandardScenario(relativeTo: referenceDate)
  }
}

// 기기 시계가 입력되는 relativeTo 경로는 production seed에서 실행되므로
// crash 대신 throw로 bootstrap의 seedConstructionFailure recovery에 전파한다.
// 고정 데이터만 다루는 나머지 factory의 실패는 프로그래머 오류로 남긴다.
enum DemoDataError: Error, Equatable {
  case invalidReferenceDate
}

private enum DemoDataFactory {
  static func makeMultipleGroupsScenario() -> DemoScenario {
    checked {
      let base = makeStandardScenario()
      let secondGroup = try Group(
        id: uuid("00000000-0000-4000-8000-000000000011"), name: "독서 모임",
        members: [GroupMember(userID: base.catalog.currentUser.id, role: .organizer)]
      )
      return DemoScenario(
        catalog: try DemoCatalog(
          currentUser: base.catalog.currentUser, users: base.catalog.users,
          groups: base.catalog.groups + [secondGroup]
        ),
        schedules: base.schedules, participantBusyIntervals: base.participantBusyIntervals,
        events: base.events
      )
    }
  }

  static let currentUserID = uuid("00000000-0000-4000-8000-000000000001")
  static let userTwoID = uuid("00000000-0000-4000-8000-000000000002")
  static let userThreeID = uuid("00000000-0000-4000-8000-000000000003")
  static let userFourID = uuid("00000000-0000-4000-8000-000000000004")
  static let groupID = uuid("00000000-0000-4000-8000-000000000010")
  static let scheduleID = uuid("00000000-0000-4000-8000-000000000020")
  static let eventID = uuid("00000000-0000-4000-8000-000000000030")

  static func makeCatalog() -> DemoCatalog {
    checked {
      let users = [
        try UserProfile(
          id: currentUserID,
          displayName: "김민서",
          emailAddress: "minseo@moyeoba.invalid",
          isVerified: true
        ),
        try UserProfile(
          id: userTwoID,
          displayName: "이도윤",
          emailAddress: "doyoon@moyeoba.invalid",
          isVerified: true
        ),
        try UserProfile(
          id: userThreeID,
          displayName: "박서연",
          emailAddress: "seoyeon@moyeoba.invalid",
          isVerified: true
        ),
        try UserProfile(
          id: userFourID,
          displayName: "최지우",
          emailAddress: "jiwoo@moyeoba.invalid",
          isVerified: true
        ),
      ]
      let group = try Group(
        id: groupID,
        name: "캠퍼스 프로젝트",
        members: [
          GroupMember(userID: currentUserID, role: .organizer),
          GroupMember(userID: userTwoID, role: .organizer),
          GroupMember(userID: userThreeID, role: .member),
          GroupMember(userID: userFourID, role: .member),
        ]
      )
      return try DemoCatalog(
        currentUser: users[0],
        users: users,
        groups: [group]
      )
    }
  }

  static func makeStandardScenario() -> DemoScenario {
    checked {
      let catalog = makeCatalog()
      let event = try Event(
        id: eventID,
        groupID: groupID,
        creatorID: currentUserID,
        title: "프로젝트 킥오프",
        location: "학생회관 2층",
        start: date(dayOffset: 1, hour: 18),
        end: date(dayOffset: 1, hour: 19),
        participants: [
          EventParticipant(userID: currentUserID, status: .attending),
          EventParticipant(userID: userTwoID, status: .attending),
        ]
      )
      return DemoScenario(
        catalog: catalog,
        schedules: [try currentUserSchedule()],
        participantBusyIntervals: standardBusyIntervals(),
        events: [event],
        schedulingSessions: []
      )
    }
  }

  static func makeStandardScenario(relativeTo referenceDate: Date)
    throws -> DemoScenario
  {
    let scenario = makeStandardScenario()
    let calendar = MoyeobaTime.seoulCalendar()
    let baselineDay = calendar.startOfDay(
      for: MoyeobaTime.testReferenceDate
    )
    let referenceDay = calendar.startOfDay(for: referenceDate)
    guard
      let dayOffset = calendar.dateComponents(
        [.day],
        from: baselineDay,
        to: referenceDay
      ).day
    else {
      throw DemoDataError.invalidReferenceDate
    }
    guard dayOffset != 0 else { return scenario }

    func shifted(_ date: Date) throws -> Date {
      guard
        let shiftedDate = calendar.date(
          byAdding: .day,
          value: dayOffset,
          to: date
        )
      else {
        throw DemoDataError.invalidReferenceDate
      }
      return shiftedDate
    }

    let schedules = try scenario.schedules.map { schedule in
      try ScheduleBlock(
        id: schedule.id,
        ownerID: schedule.ownerID,
        title: schedule.title,
        start: shifted(schedule.start),
        end: shifted(schedule.end)
      )
    }
    let participantBusyIntervals = try scenario.participantBusyIntervals
      .map { participantIntervals in
        ParticipantBusyIntervals(
          participantID: participantIntervals.participantID,
          intervals: try participantIntervals.intervals.map { interval in
            try BusyInterval(
              start: shifted(interval.start),
              end: shifted(interval.end)
            )
          }
        )
      }
    let events = try scenario.events.map { event in
      try Event(
        id: event.id,
        groupID: event.groupID,
        creatorID: event.creatorID,
        lifecycle: event.lifecycle,
        title: event.title,
        location: event.location,
        start: shifted(event.start),
        end: shifted(event.end),
        capacity: event.capacity,
        participants: event.participants,
        waitlist: event.waitlist
      )
    }
    return DemoScenario(
      catalog: scenario.catalog,
      schedules: schedules,
      participantBusyIntervals: participantBusyIntervals,
      events: events,
      schedulingSessions: []
    )
  }

  static func makeAccessibilityCoordinatingSessionScenario()
    -> DemoScenario
  {
    checked {
      let scenario = makeStandardScenario()
      let session = try SchedulingSession(
        id: uuid("00000000-0000-4000-8000-000000000040"),
        groupID: groupID,
        creatorID: currentUserID,
        title: "접근성 일정 조율",
        durationMinutes: 60,
        attendancePolicy: .allOrganizers,
        targetParticipantIDs: scenario.catalog.groups[0].memberIDs,
        schedulingScope: EventSchedulingScopeMaterializer().defaultScope(
          capturedNow: MoyeobaTime.testReferenceDate
        ),
        avoidancePresets: [.dinner],
        timeOrdering: .standard,
        capacity: nil
      )
      return DemoScenario(
        catalog: scenario.catalog,
        schedules: scenario.schedules,
        participantBusyIntervals: scenario.participantBusyIntervals,
        events: scenario.events,
        schedulingSessions: [session]
      )
    }
  }

  static func makeEmptyScenario() -> DemoScenario {
    DemoScenario(
      catalog: makeCatalog(),
      schedules: [],
      participantBusyIntervals: otherUserIDs.map {
        ParticipantBusyIntervals(participantID: $0, intervals: [])
      },
      events: []
    )
  }

  static func makeNoGroupsScenario() -> DemoScenario {
    checked {
      let standardCatalog = makeCatalog()
      let catalog = try DemoCatalog(
        currentUser: standardCatalog.currentUser,
        users: standardCatalog.users,
        groups: []
      )
      return DemoScenario(
        catalog: catalog,
        schedules: [],
        participantBusyIntervals: [],
        events: []
      )
    }
  }

  static func makeCapacityFullScenario() -> DemoScenario {
    checked {
      let event = try Event(
        id: eventID,
        groupID: groupID,
        creatorID: userTwoID,
        title: "정원 마감 모임",
        start: date(dayOffset: 1, hour: 18),
        end: date(dayOffset: 1, hour: 19),
        capacity: 1,
        participants: [
          EventParticipant(userID: userTwoID, status: .attending)
        ]
      )
      return DemoScenario(
        catalog: makeCatalog(),
        schedules: [try currentUserSchedule()],
        participantBusyIntervals: standardBusyIntervals(),
        events: [event]
      )
    }
  }

  static func makeCurrentUserWaitlistedScenario() -> DemoScenario {
    checked {
      let event = try Event(
        id: eventID,
        groupID: groupID,
        creatorID: userTwoID,
        title: "대기 중인 모임",
        start: date(dayOffset: 1, hour: 18),
        end: date(dayOffset: 1, hour: 19),
        capacity: 1,
        participants: [
          EventParticipant(userID: currentUserID, status: .waitlisted),
          EventParticipant(userID: userTwoID, status: .attending),
        ],
        waitlist: [
          WaitlistEntry(
            participantID: currentUserID,
            requestedAt: date(dayOffset: 0, hour: 8)
          )
        ]
      )
      return DemoScenario(
        catalog: makeCatalog(),
        schedules: [try currentUserSchedule()],
        participantBusyIntervals: standardBusyIntervals(),
        events: [event]
      )
    }
  }

  static func makeWaitlistManagementScenario() -> DemoScenario {
    checked {
      let event = try Event(
        id: eventID,
        groupID: groupID,
        creatorID: currentUserID,
        title: "대기 운영 모임",
        start: date(dayOffset: 1, hour: 18),
        end: date(dayOffset: 1, hour: 19),
        capacity: 1,
        participants: [
          EventParticipant(userID: currentUserID, status: .attending),
          EventParticipant(userID: userTwoID, status: .waitlisted),
          EventParticipant(userID: userThreeID, status: .waitlisted),
        ],
        waitlist: [
          WaitlistEntry(
            participantID: userTwoID,
            requestedAt: date(dayOffset: 0, hour: 7)
          ),
          WaitlistEntry(
            participantID: userThreeID,
            requestedAt: date(dayOffset: 0, hour: 8)
          ),
        ]
      )
      return DemoScenario(
        catalog: makeCatalog(),
        schedules: [try currentUserSchedule()],
        participantBusyIntervals: standardBusyIntervals(),
        events: [event]
      )
    }
  }

  static func makeCurrentUserOfferedScenario(
    offerExpiresAtNow: Bool
  ) -> DemoScenario {
    checked {
      let offerExpiresAt =
        offerExpiresAtNow
        ? MoyeobaTime.testReferenceDate
        : date(dayOffset: 1, hour: 9)
      let event = try Event(
        id: eventID,
        groupID: groupID,
        creatorID: userTwoID,
        title: offerExpiresAtNow ? "만료 경계 모임" : "참석 제안 모임",
        start: date(dayOffset: 1, hour: 18),
        end: date(dayOffset: 1, hour: 19),
        capacity: 2,
        participants: [
          EventParticipant(userID: currentUserID, status: .waitlisted),
          EventParticipant(userID: userTwoID, status: .attending),
          EventParticipant(userID: userThreeID, status: .waitlisted),
        ],
        waitlist: [
          WaitlistEntry(
            participantID: currentUserID,
            requestedAt: date(dayOffset: 0, hour: 7),
            status: .offered(expiresAt: offerExpiresAt)
          ),
          WaitlistEntry(
            participantID: userThreeID,
            requestedAt: date(dayOffset: 0, hour: 8),
            status: .approved
          ),
        ]
      )
      return DemoScenario(
        catalog: makeCatalog(),
        schedules: [try currentUserSchedule()],
        participantBusyIntervals: standardBusyIntervals(),
        events: [event]
      )
    }
  }

  static func makeNoSchedulingCandidatesScenario() -> DemoScenario {
    checked {
      let ranges = DemoScenarios.noSchedulingCandidateRanges
      let scheduleIDs = [
        scheduleID,
        uuid("00000000-0000-4000-8000-000000000021"),
        uuid("00000000-0000-4000-8000-000000000022"),
      ]
      return DemoScenario(
        catalog: makeCatalog(),
        schedules: try zip(scheduleIDs, ranges).map { id, range in
          try ScheduleBlock(
            id: id,
            ownerID: currentUserID,
            title: "종일 일정",
            start: range.start,
            end: range.end
          )
        },
        participantBusyIntervals: otherUserIDs.map {
          ParticipantBusyIntervals(participantID: $0, intervals: ranges)
        },
        events: []
      )
    }
  }

  static func currentUserSchedule() throws -> ScheduleBlock {
    try ScheduleBlock(
      id: scheduleID,
      ownerID: currentUserID,
      title: "자료구조",
      start: date(dayOffset: 0, hour: 10),
      end: date(dayOffset: 0, hour: 11, minute: 30)
    )
  }

  static func standardBusyIntervals() -> [ParticipantBusyIntervals] {
    [
      ParticipantBusyIntervals(
        participantID: userTwoID,
        intervals: [interval(dayOffset: 0, startHour: 9, endHour: 10)]
      ),
      ParticipantBusyIntervals(
        participantID: userThreeID,
        intervals: [
          interval(
            dayOffset: 0,
            startHour: 13,
            endHour: 14,
            endMinute: 30
          )
        ]
      ),
      ParticipantBusyIntervals(participantID: userFourID, intervals: []),
    ]
  }

  static var otherUserIDs: [UUID] {
    [userTwoID, userThreeID, userFourID]
  }

  static func interval(
    dayOffset: Int,
    startHour: Int,
    startMinute: Int = 0,
    endHour: Int,
    endMinute: Int = 0
  ) -> BusyInterval {
    checked {
      try BusyInterval(
        start: date(
          dayOffset: dayOffset,
          hour: startHour,
          minute: startMinute
        ),
        end: date(
          dayOffset: dayOffset,
          hour: endHour,
          minute: endMinute
        )
      )
    }
  }

  static func date(
    dayOffset: Int,
    hour: Int,
    minute: Int = 0
  ) -> Date {
    let calendar = MoyeobaTime.seoulCalendar()
    guard
      let day = calendar.date(
        byAdding: .day,
        value: dayOffset,
        to: MoyeobaTime.testReferenceDate
      ),
      let date = calendar.date(
        bySettingHour: hour,
        minute: minute,
        second: 0,
        of: day
      )
    else {
      preconditionFailure("Demo date must be constructible")
    }
    return date
  }

  static func uuid(_ value: String) -> UUID {
    guard let id = UUID(uuidString: value) else {
      preconditionFailure("Demo UUID must be valid")
    }
    return id
  }

  static func checked<Value>(
    _ operation: () throws -> Value
  ) -> Value {
    do {
      return try operation()
    } catch {
      preconditionFailure("Invalid demo data: \(error)")
    }
  }
}
