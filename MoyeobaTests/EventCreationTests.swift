import Foundation
import SchedulingEngine
import XCTest

@testable import Moyeoba

final class EventCreationTests: XCTestCase {
  @MainActor
  func testNoCandidateDemoScenarioCoversDefaultThreeDayHorizon()
    async throws
  {
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let environment = try AppEnvironment.demo(
      scenario: DemoScenarios.noSchedulingCandidates,
      clock: clock
    )
    var draft = EventCreationModel.defaultDraft(
      catalog: environment.catalog,
      clock: clock
    )
    draft.title = "후보 없는 fixture"
    let model = EventCreationModel(
      draft: draft,
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      clock: clock
    )

    await model.findCandidates()

    XCTAssertEqual(
      model.phase,
      .noCandidates([.requiredParticipantUnavailable])
    )
    XCTAssertFalse(model.timelineEvaluations.isEmpty)
  }

  @MainActor
  func testInvalidDraftFailsBeforeAvailabilitySnapshot() async {
    var draft = validDraft()
    draft.title = " \n "
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.input(.emptyTitle)))
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)
    XCTAssertEqual(eventRepository.createCallCount, 0)
  }

  @MainActor
  func testAvailabilityFailureCanRetryWithoutCreatingEvent() async throws {
    let draft = validDraft()
    let missingParticipantID = try XCTUnwrap(
      draft.participantIDs.first(where: {
        $0 != DemoCatalog.standard.currentUser.id
      })
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs),
      snapshotErrors: [
        ScheduleRepositoryError.participantNotFound(missingParticipantID)
      ]
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.availabilityUnavailable))
    XCTAssertNil(model.recommendationResult)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(eventRepository.createCallCount, 0)

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertNotNil(model.recommendationResult)
    XCTAssertFalse(model.allCandidates.isEmpty)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 2)
    XCTAssertEqual(eventRepository.createCallCount, 0)
  }

  @MainActor
  func testAvailabilityOverrideMutationCyclesWithoutDuplicateState() throws {
    let draft = validDraft()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: EventCreationEventRepositorySpy(),
      clock: testClock
    )
    let cellStart = try XCTUnwrap(model.availabilityOverrideCellStarts.first)

    XCTAssertEqual(model.availabilityOverrideStatus(at: cellStart), .automatic)

    model.setAvailabilityOverride(.available, at: cellStart)
    XCTAssertEqual(model.availabilityOverrideStatus(at: cellStart), .available)
    XCTAssertEqual(model.draft.schedulingScope.availabilityOverrides.count, 1)

    model.setAvailabilityOverride(.unavailable, at: cellStart)
    XCTAssertEqual(model.availabilityOverrideStatus(at: cellStart), .unavailable)
    XCTAssertEqual(model.draft.schedulingScope.availabilityOverrides.count, 1)

    model.setAvailabilityOverride(.automatic, at: cellStart)
    XCTAssertEqual(model.availabilityOverrideStatus(at: cellStart), .automatic)
    XCTAssertTrue(model.draft.schedulingScope.availabilityOverrides.isEmpty)
  }

  @MainActor
  func testSelectableTimelineEvaluationSelectsMatchingRankedCandidate()
    async throws
  {
    let draft = validDraft()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: EventCreationEventRepositorySpy(),
      clock: testClock
    )

    await model.findCandidates()
    let evaluation = try XCTUnwrap(
      model.timelineEvaluations.first(where: \.isSelectable)
    )

    model.selectEvaluation(evaluation)

    XCTAssertEqual(
      model.selectedCandidate?.candidate.interval,
      evaluation.interval
    )
    XCTAssertEqual(
      model.selectedCandidate?.candidate.sourceRangeID,
      evaluation.sourceRangeID
    )
  }

  @MainActor
  func testSeoulDateValidationAcceptsSameDateAndRejectsCrossMidnight()
    async throws
  {
    let adapter = EventSchedulingAdapter()
    let rangeID = uuid(801)
    let sameDateDraft = validDraft(
      rangeID: rangeID,
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 10)
    )
    let scheduleSnapshot = snapshot(for: sameDateDraft.participantIDs)

    let request = try adapter.feasibilityRequest(
      draft: sameDateDraft,
      catalog: .standard,
      creatorID: DemoCatalog.standard.currentUser.id,
      scheduleSnapshot: scheduleSnapshot,
      materialization: try materialization(for: sameDateDraft)
    )

    XCTAssertEqual(request.candidateRanges.count, 1)
    XCTAssertEqual(
      request.candidateRanges[0].interval.start,
      seoulDate(day: 2, hour: 9)
    )
    XCTAssertEqual(
      request.candidateRanges[0].interval.end,
      seoulDate(day: 2, hour: 10)
    )

    var crossingDraft = sameDateDraft
    crossingDraft.schedulingScope.rangeOverrides = [
      EventCandidateDayOverride(
        day: seoulDate(day: 2, hour: 0),
        ranges: [
          EventCandidateRangeDraft(
            id: rangeID,
            start: seoulDate(day: 2, hour: 23, minute: 30),
            end: seoulDate(day: 3, hour: 0, minute: 30)
          )
        ]
      )
    ]
    XCTAssertThrowsError(
      try materialization(for: crossingDraft)
    ) { error in
      XCTAssertEqual(
        error as? EventSchedulingScopeError,
        .rangeOverrideCrossesSeoulDate(rangeID)
      )
    }

    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: scheduleSnapshot
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: crossingDraft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(
      model.phase,
      .failed(
        .schedulingScope(.rangeOverrideCrossesSeoulDate(rangeID))
      )
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)
  }

  func testWeekdayAndWeekendAvoidancePresetsUseExactSeoulWindows()
    throws
  {
    let adapter = EventSchedulingAdapter()
    let weekdayDraft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 20)
    )
    let weekdayCases: [(EventAvoidancePreset, Date, Date)] = [
      (
        .lunch,
        seoulDate(day: 2, hour: 12),
        seoulDate(day: 2, hour: 13, minute: 30)
      ),
      (
        .dinner,
        seoulDate(day: 2, hour: 18),
        seoulDate(day: 2, hour: 19, minute: 30)
      ),
      (
        .weekdayMorningCommute,
        seoulDate(day: 2, hour: 8),
        seoulDate(day: 2, hour: 9, minute: 30)
      ),
      (
        .weekdayEveningCommute,
        seoulDate(day: 2, hour: 17, minute: 30),
        seoulDate(day: 2, hour: 19, minute: 30)
      ),
    ]

    for (preset, expectedStart, expectedEnd) in weekdayCases {
      var draft = weekdayDraft
      draft.avoidancePresets = [preset]
      let interval = try XCTUnwrap(
        adapter.avoidanceIntervals(
          for: draft,
          materialization: try materialization(for: draft)
        ).onlyElement
      )
      XCTAssertEqual(interval.start, expectedStart, "Unexpected \(preset) start")
      XCTAssertEqual(interval.end, expectedEnd, "Unexpected \(preset) end")
    }

    var weekendDraft = validDraft(
      start: seoulDate(day: 7, hour: 9),
      end: seoulDate(day: 7, hour: 20)
    )
    weekendDraft.avoidancePresets = Set(EventAvoidancePreset.allCases)
    let weekendIntervals = adapter.avoidanceIntervals(
      for: weekendDraft,
      materialization: try materialization(for: weekendDraft)
    )

    XCTAssertEqual(
      weekendIntervals.map(\.start),
      [
        seoulDate(day: 7, hour: 12),
        seoulDate(day: 7, hour: 18),
      ]
    )
    XCTAssertEqual(
      weekendIntervals.map(\.end),
      [
        seoulDate(day: 7, hour: 13, minute: 30),
        seoulDate(day: 7, hour: 19, minute: 30),
      ]
    )
  }

  func testLocalStartMinuteUsesSeoulTimeZone() {
    let utcCalendar = Calendar(identifier: .gregorian)
    let utcDate = utcCalendar.date(
      from: DateComponents(
        timeZone: TimeZone(secondsFromGMT: 0),
        year: 2026,
        month: 3,
        day: 2,
        hour: 15,
        minute: 40
      )
    )!

    XCTAssertEqual(EventSchedulingAdapter().localStartMinute(for: utcDate), 40)
  }

  func testAttendancePoliciesCompileToDeterministicEngineRequiredSets()
    throws
  {
    let adapter = EventSchedulingAdapter()
    let catalog = DemoCatalog.standard
    var draft = validDraft()

    draft.attendancePolicy = .everyone
    XCTAssertEqual(
      try adapter.requiredParticipantIDs(for: draft, catalog: catalog),
      Set(draft.participantIDs)
    )

    draft.attendancePolicy = .allOrganizers
    // 표준 fixture의 운영진은 uuid(1), uuid(2) 두 명으로 고정돼 있다.
    XCTAssertEqual(
      try adapter.requiredParticipantIDs(for: draft, catalog: catalog),
      [uuid(1), uuid(2)]
    )

    draft.attendancePolicy = .maximizeAttendance
    XCTAssertEqual(
      try adapter.requiredParticipantIDs(for: draft, catalog: catalog),
      []
    )
  }

  func testAllOrganizersPolicyRejectsDraftWithoutSelectedOrganizer()
    throws
  {
    let users = DemoCatalog.standard.users
    let currentUser = DemoCatalog.standard.currentUser
    let organizer = try XCTUnwrap(
      users.first(where: { $0.id != currentUser.id })
    )
    let group = try Group(
      id: uuid(899),
      name: "역할 검증 그룹",
      members: [
        GroupMember(userID: currentUser.id, role: .member),
        GroupMember(userID: organizer.id, role: .organizer),
      ]
    )
    let catalog = try DemoCatalog(
      currentUser: currentUser,
      users: users,
      groups: [group]
    )
    var draft = validDraft()
    draft.groupID = group.id
    draft.participantIDs = [currentUser.id]
    draft.attendancePolicy = .allOrganizers

    XCTAssertThrowsError(
      try EventSchedulingAdapter().validateDraft(
        draft,
        catalog: catalog,
        creatorID: currentUser.id
      )
    ) {
      XCTAssertEqual($0 as? EventCreationInputError, .noSelectedOrganizers)
    }
  }

  func testTodayIncludedPresetMaterializesExactSeoulDaysAndClipsToday()
    throws
  {
    let materializer = EventSchedulingScopeMaterializer()
    let now = seoulDate(day: 2, hour: 10, minute: 10)
    let scope = materializer.defaultScope(capturedNow: now)

    let result = try materializer.materialize(scope, evaluationNow: now)

    XCTAssertEqual(scope.searchStartDay, seoulDate(day: 2, hour: 0))
    XCTAssertEqual(
      scope.latestCandidateEnd,
      seoulDate(day: 4, hour: 18)
    )
    XCTAssertEqual(result.searchThroughDay, seoulDate(day: 4, hour: 0))
    XCTAssertEqual(result.notBefore, seoulDate(day: 2, hour: 10, minute: 30))
    XCTAssertEqual(
      result.candidateRanges.map(\.interval.start),
      [
        seoulDate(day: 2, hour: 10, minute: 30),
        seoulDate(day: 3, hour: 9),
        seoulDate(day: 4, hour: 9),
      ])
    XCTAssertEqual(
      result.candidateRanges.map(\.interval.end),
      [
        seoulDate(day: 2, hour: 18),
        seoulDate(day: 3, hour: 18),
        seoulDate(day: 4, hour: 18),
      ])
    XCTAssertEqual(
      result.candidateRanges.map(\.id),
      try materializer.materialize(scope, evaluationNow: now)
        .candidateRanges.map(\.id)
    )
  }

  func testNotBeforeHandlesExactAndJustAfterBoundariesNearDayEnd()
    throws
  {
    let materializer = EventSchedulingScopeMaterializer()
    XCTAssertEqual(
      materializer.ceilTo30Minutes(seoulDate(day: 2, hour: 8, minute: 59)),
      seoulDate(day: 2, hour: 9)
    )
    XCTAssertEqual(
      materializer.ceilTo30Minutes(seoulDate(day: 2, hour: 17, minute: 30)),
      seoulDate(day: 2, hour: 17, minute: 30)
    )
    XCTAssertEqual(
      materializer.ceilTo30Minutes(
        seoulDate(day: 2, hour: 17, minute: 30).addingTimeInterval(1)
      ),
      seoulDate(day: 2, hour: 18)
    )

    let exactNow = seoulDate(day: 2, hour: 17, minute: 30)
    let scope = materializer.defaultScope(capturedNow: exactNow)
    let exact = try materializer.materialize(scope, evaluationNow: exactNow)
    XCTAssertEqual(
      exact.candidateRanges.first?.interval,
      SchedulingInterval(
        start: seoulDate(day: 2, hour: 17, minute: 30),
        end: seoulDate(day: 2, hour: 18)
      )
    )

    let justAfter = try materializer.materialize(
      scope,
      evaluationNow: exactNow.addingTimeInterval(1)
    )
    XCTAssertFalse(
      justAfter.candidateRanges.contains(where: {
        MoyeobaTime.seoulCalendar().isDate(
          $0.interval.start,
          inSameDayAs: exactNow
        )
      })
    )
    XCTAssertEqual(justAfter.candidateRanges.count, 2)
  }

  func testPresetUsesCalendarDaysAcrossWeekendYearAndLeapBoundaries()
    throws
  {
    let materializer = EventSchedulingScopeMaterializer()
    let yearEnd = seoulDate(
      year: 2027,
      month: 12,
      day: 31,
      hour: 8
    )
    let yearResult = try materializer.materialize(
      materializer.defaultScope(capturedNow: yearEnd),
      evaluationNow: yearEnd
    )
    XCTAssertEqual(
      yearResult.candidateRanges.map(\.interval.start),
      [
        seoulDate(year: 2027, month: 12, day: 31, hour: 9),
        seoulDate(year: 2028, month: 1, day: 1, hour: 9),
        seoulDate(year: 2028, month: 1, day: 2, hour: 9),
      ])

    let leapReference = seoulDate(
      year: 2028,
      month: 2,
      day: 28,
      hour: 8
    )
    let leapResult = try materializer.materialize(
      materializer.defaultScope(capturedNow: leapReference),
      evaluationNow: leapReference
    )
    XCTAssertEqual(
      leapResult.candidateRanges.map(\.interval.start),
      [
        seoulDate(year: 2028, month: 2, day: 28, hour: 9),
        seoulDate(year: 2028, month: 2, day: 29, hour: 9),
        seoulDate(year: 2028, month: 3, day: 1, hour: 9),
      ])
  }

  func testExactMidnightCapIsExclusiveDayBoundaryAndFourteenDayLimit()
    throws
  {
    let materializer = EventSchedulingScopeMaterializer()
    let startDay = seoulDate(day: 2, hour: 0)
    var scope = EventSchedulingScope(
      searchStartDay: startDay,
      preset: .custom,
      latestCandidateEnd: seoulDate(day: 4, hour: 0),
      rangeOverrides: [],
      availabilityOverrides: []
    )

    let result = try materializer.materialize(
      scope,
      evaluationNow: seoulDate(day: 2, hour: 8)
    )
    XCTAssertEqual(result.searchThroughDay, seoulDate(day: 3, hour: 0))
    XCTAssertEqual(result.candidateRanges.count, 2)

    scope.latestCandidateEnd = materializer.maximumCustomLatestCandidateEnd(
      searchStartDay: startDay
    )
    XCTAssertEqual(
      try materializer.materialize(
        scope,
        evaluationNow: seoulDate(day: 2, hour: 8)
      ).candidateRanges.count,
      14
    )

    scope.latestCandidateEnd = scope.latestCandidateEnd.addingTimeInterval(1)
    XCTAssertThrowsError(
      try materializer.materialize(
        scope,
        evaluationNow: seoulDate(day: 2, hour: 8)
      )
    ) {
      XCTAssertEqual(
        $0 as? EventSchedulingScopeError,
        .searchHorizonExceedsMaximumDays
      )
    }
  }

  func testRangeOverridesMergeCanonicallyAndKeepDeterministicSourceID()
    throws
  {
    let materializer = EventSchedulingScopeMaterializer()
    let day = seoulDate(day: 2, hour: 0)
    let ranges = [
      EventCandidateRangeDraft(
        id: uuid(890),
        start: seoulDate(day: 2, hour: 11),
        end: seoulDate(day: 2, hour: 12)
      ),
      EventCandidateRangeDraft(
        id: uuid(891),
        start: seoulDate(day: 2, hour: 9),
        end: seoulDate(day: 2, hour: 10)
      ),
      EventCandidateRangeDraft(
        id: uuid(892),
        start: seoulDate(day: 2, hour: 10),
        end: seoulDate(day: 2, hour: 11, minute: 30)
      ),
    ]
    var scope = EventSchedulingScope(
      searchStartDay: day,
      preset: .custom,
      latestCandidateEnd: seoulDate(day: 2, hour: 18),
      rangeOverrides: [EventCandidateDayOverride(day: day, ranges: ranges)],
      availabilityOverrides: []
    )

    let first = try materializer.materialize(
      scope,
      evaluationNow: seoulDate(day: 2, hour: 8)
    )
    XCTAssertEqual(first.candidateRanges.count, 1)
    XCTAssertEqual(
      first.candidateRanges[0].interval,
      SchedulingInterval(
        start: seoulDate(day: 2, hour: 9),
        end: seoulDate(day: 2, hour: 12)
      )
    )

    scope.rangeOverrides[0].ranges.reverse()
    let reordered = try materializer.materialize(
      scope,
      evaluationNow: seoulDate(day: 2, hour: 8)
    )
    XCTAssertEqual(reordered.candidateRanges[0].id, first.candidateRanges[0].id)
  }

  func testRefreshingAtMidnightDoesNotExtendCustomCapAndPrunesPastState()
    throws
  {
    let materializer = EventSchedulingScopeMaterializer()
    let oldDay = seoulDate(day: 2, hour: 0)
    let newDay = seoulDate(day: 3, hour: 0)
    var scope = EventSchedulingScope(
      searchStartDay: oldDay,
      preset: .custom,
      latestCandidateEnd: seoulDate(day: 5, hour: 17, minute: 10),
      rangeOverrides: [
        EventCandidateDayOverride(day: oldDay, ranges: []),
        EventCandidateDayOverride(day: newDay, ranges: []),
      ],
      availabilityOverrides: [
        EventAvailabilityOverride(
          cellStart: seoulDate(day: 2, hour: 10),
          status: .unavailable
        ),
        EventAvailabilityOverride(
          cellStart: seoulDate(day: 3, hour: 10),
          status: .available
        ),
      ]
    )

    scope = materializer.refreshingForToday(
      scope,
      now: seoulDate(day: 3, hour: 0, minute: 1)
    )

    XCTAssertEqual(scope.searchStartDay, newDay)
    XCTAssertEqual(
      scope.latestCandidateEnd,
      seoulDate(day: 5, hour: 17, minute: 10)
    )
    XCTAssertEqual(scope.rangeOverrides.map(\.day), [newDay])
    XCTAssertEqual(
      scope.availabilityOverrides.map(\.cellStart),
      []
    )
  }

  func testRangeChangePrunesAvailabilityOverridesOutsideMaterializedScope() {
    let materializer = EventSchedulingScopeMaterializer()
    let day = seoulDate(day: 2, hour: 0)
    let scope = EventSchedulingScope(
      searchStartDay: day,
      preset: .custom,
      latestCandidateEnd: seoulDate(day: 2, hour: 18),
      rangeOverrides: [
        EventCandidateDayOverride(
          day: day,
          ranges: [
            EventCandidateRangeDraft(
              id: uuid(893),
              start: seoulDate(day: 2, hour: 9),
              end: seoulDate(day: 2, hour: 12)
            )
          ]
        )
      ],
      availabilityOverrides: [
        EventAvailabilityOverride(
          cellStart: seoulDate(day: 2, hour: 10),
          status: .available
        ),
        EventAvailabilityOverride(
          cellStart: seoulDate(day: 2, hour: 13),
          status: .unavailable
        ),
      ]
    )

    let pruned = materializer.pruningOutOfScopeValues(
      scope,
      evaluationNow: seoulDate(day: 2, hour: 8)
    )

    XCTAssertEqual(
      pruned.availabilityOverrides.map(\.cellStart),
      [seoulDate(day: 2, hour: 10)]
    )
  }

  @MainActor
  func testSchedulingEngineReportsDurationAndAlignmentBoundaries()
    async
  {
    var durationDraft = validDraft()
    durationDraft.durationMinutes = 45
    let durationScheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: durationDraft.participantIDs)
    )
    let durationEventRepository = EventCreationEventRepositorySpy()
    let durationModel = EventCreationModel(
      draft: durationDraft,
      catalog: .standard,
      scheduleRepository: durationScheduleRepository,
      eventRepository: durationEventRepository,
      clock: testClock
    )

    await durationModel.findCandidates()

    XCTAssertEqual(
      durationModel.phase,
      .failed(.scheduling(.invalidDuration(minutes: 45)))
    )
    XCTAssertEqual(durationScheduleRepository.snapshotCallCount, 1)

    let rangeID = uuid(802)
    let alignmentDraft = validDraft(
      rangeID: rangeID,
      start: seoulDate(day: 2, hour: 9, minute: 10),
      end: seoulDate(day: 2, hour: 10, minute: 10)
    )
    let alignmentScheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: alignmentDraft.participantIDs)
    )
    let alignmentEventRepository = EventCreationEventRepositorySpy()
    let alignmentModel = EventCreationModel(
      draft: alignmentDraft,
      catalog: .standard,
      scheduleRepository: alignmentScheduleRepository,
      eventRepository: alignmentEventRepository,
      clock: testClock
    )

    await alignmentModel.findCandidates()

    XCTAssertEqual(
      alignmentModel.phase,
      .failed(
        .schedulingScope(.unalignedRangeOverride(rangeID))
      )
    )
    XCTAssertEqual(alignmentScheduleRepository.snapshotCallCount, 0)
    XCTAssertEqual(durationEventRepository.createCallCount, 0)
    XCTAssertEqual(alignmentEventRepository.createCallCount, 0)
  }

  @MainActor
  func testTopAndAllRecommendationsArePreservedAndPreferencesDoNotFilter()
    async throws
  {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 11),
      end: seoulDate(day: 2, hour: 14),
      durationMinutes: 30
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()

    let initialResult = try XCTUnwrap(model.recommendationResult)
    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(model.topCandidates, initialResult.topCandidates)
    XCTAssertEqual(model.allCandidates, initialResult.rankedCandidates)
    XCTAssertEqual(model.topCandidates.count, 3)
    XCTAssertEqual(model.allCandidates.count, 6)
    let initialIntervals = Set(
      model.allCandidates.map(\.candidate.interval)
    )

    draft.avoidancePresets = [.lunch]
    draft.timeOrdering = .later
    model.draft = draft
    await model.findCandidates()

    let preferredResult = try XCTUnwrap(model.recommendationResult)
    XCTAssertEqual(model.topCandidates, preferredResult.topCandidates)
    XCTAssertEqual(model.allCandidates, preferredResult.rankedCandidates)
    XCTAssertEqual(
      Set(model.allCandidates.map(\.candidate.interval)),
      initialIntervals
    )
    XCTAssertTrue(
      model.allCandidates.contains(where: { $0.avoidanceOverlapMinutes > 0 })
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 2)
  }

  @MainActor
  func testMaximizeAttendanceKeepsCandidatesRankedByAvailableCount()
    async throws
  {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 12),
      durationMinutes: 30
    )
    draft.attendancePolicy = .maximizeAttendance
    let unavailableParticipantID = try XCTUnwrap(
      draft.participantIDs.first(where: {
        $0 != DemoCatalog.standard.currentUser.id
      })
    )
    let busyInterval = try BusyInterval(
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 11)
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(
        for: draft.participantIDs,
        busyIntervalsByParticipantID: [unavailableParticipantID: [busyInterval]]
      )
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertFalse(model.allCandidates.isEmpty)
    XCTAssertEqual(
      model.allCandidates.map(\.candidate.availableParticipantCount),
      model.allCandidates.map(\.candidate.availableParticipantCount)
        .sorted(by: >)
    )
    XCTAssertGreaterThan(
      model.allCandidates.first?.candidate.availableParticipantCount ?? 0,
      model.allCandidates.last?.candidate.availableParticipantCount ?? 0
    )
  }

  @MainActor
  func testAttendancePolicyChangeInvalidatesRecommendationsAndSelection()
    async throws
  {
    let draft = validDraft()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: EventCreationEventRepositorySpy(),
      clock: testClock
    )

    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    XCTAssertNotNil(model.recommendationResult)
    XCTAssertNotNil(model.selectedCandidate)

    var changedDraft = model.draft
    changedDraft.attendancePolicy = .maximizeAttendance
    model.draft = changedDraft

    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.recommendationResult)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
    XCTAssertNil(model.selectedCandidate)
  }

  @MainActor
  func testNoSelectableCandidateStillPreservesTimelineEvaluations()
    async throws
  {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 11),
      durationMinutes: 30
    )
    let guestID = try XCTUnwrap(
      draft.participantIDs.first(where: {
        $0 != DemoCatalog.standard.currentUser.id
      })
    )
    let busyInterval = try BusyInterval(
      start: seoulDate(day: 2, hour: 8),
      end: seoulDate(day: 2, hour: 12)
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(
        for: draft.participantIDs,
        busyIntervalsByParticipantID: [guestID: [busyInterval]]
      )
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: EventCreationEventRepositorySpy(),
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(
      model.phase,
      .noCandidates([.requiredParticipantUnavailable])
    )
    XCTAssertFalse(model.timelineEvaluations.isEmpty)
    XCTAssertTrue(model.timelineEvaluations.allSatisfy { !$0.isSelectable })
    XCTAssertTrue(model.allCandidates.isEmpty)
  }

  @MainActor
  func testClockBoundaryInvalidatesRecommendationAndSelection()
    async throws
  {
    let now = MutableTestNow(seoulDate(day: 2, hour: 8))
    let draft = validDraft()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: EventCreationEventRepositorySpy(),
      clock: now.clock
    )

    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    XCTAssertNotNil(model.selectedCandidate)

    now.set(seoulDate(day: 2, hour: 8).addingTimeInterval(1))
    model.refreshClockState()

    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.recommendationResult)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
    XCTAssertNil(model.selectedCandidate)
  }

  @MainActor
  func testActiveRecommendationClockTaskInvalidatesAtNextSlotBoundary()
    async
  {
    let clock = ManualTestClock(seoulDate(day: 2, hour: 8))
    let draft = validDraft()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: EventCreationEventRepositorySpy(),
      clock: clock.clock
    )
    await model.findCandidates()
    XCTAssertEqual(model.phase, .recommendations)

    model.recommendationScreenDidAppear()
    await clock.waitUntilSleeping()
    clock.set(seoulDate(day: 2, hour: 8, minute: 30))
    for _ in 0..<5 {
      await Task.yield()
    }

    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.recommendationResult)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
  }

  @MainActor
  func testConfirmGuardRejectsCandidateThatHasBecomePastWithoutSaving()
    async throws
  {
    let now = MutableTestNow(seoulDate(day: 2, hour: 8))
    let draft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 10),
      durationMinutes: 30
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: eventRepository,
      clock: now.clock
    )

    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    now.set(seoulDate(day: 2, hour: 9).addingTimeInterval(1))

    let created = await model.createSelectedEvent()

    XCTAssertNil(created)
    XCTAssertEqual(eventRepository.createCallCount, 0)
    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.selectedCandidate)
  }

  @MainActor
  func testResumedSearchClipsPastDaysWithoutExtendingDeadline()
    async
  {
    let now = MutableTestNow(seoulDate(day: 3, hour: 0, minute: 1))
    var draft = validDraft()
    draft.title = "자정 뒤에도 보존"
    draft.schedulingScope.preset = .todayIncludedThreeDays
    draft.schedulingScope.latestCandidateEnd = seoulDate(day: 4, hour: 18)
    let originalParticipants = draft.participantIDs
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: EventCreationEventRepositorySpy(),
      clock: now.clock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(
      model.evaluationMaterialization?.candidateRanges.map {
        MoyeobaTime.seoulCalendar().startOfDay(for: $0.interval.start)
      },
      [seoulDate(day: 3, hour: 0), seoulDate(day: 4, hour: 0)]
    )
    XCTAssertEqual(
      model.draft.schedulingScope.searchStartDay,
      seoulDate(day: 2, hour: 0)
    )
    XCTAssertEqual(
      model.draft.schedulingScope.latestCandidateEnd,
      seoulDate(day: 4, hour: 18)
    )

    model.continueWithToday()

    XCTAssertEqual(model.draft.title, "자정 뒤에도 보존")
    XCTAssertEqual(model.draft.participantIDs, originalParticipants)
    XCTAssertEqual(
      model.draft.schedulingScope.searchStartDay,
      seoulDate(day: 3, hour: 0)
    )
    XCTAssertEqual(
      model.draft.schedulingScope.latestCandidateEnd,
      seoulDate(day: 5, hour: 18)
    )
  }

  @MainActor
  func testExpiredDeadlineFailsBeforePersistingSessionOrLoadingAvailability()
    async throws
  {
    let scenario = DemoScenarios.standard
    let initial = try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events
    )
    let store = LocalAppStore(
      snapshot: initial,
      schedulingSessionUUIDGenerator: .deterministic([uuid(899)])
    )
    var draft = validDraft()
    draft.schedulingScope.latestCandidateEnd = seoulDate(day: 2, hour: 8)
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: scenario.catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: PersistentEventRepository(store: store, clock: testClock),
      schedulingSessionRepository: PersistentSchedulingSessionRepository(
        store: store,
        clock: testClock
      ),
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.schedulingScope(.deadlineExpired)))
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)
    XCTAssertEqual(store.committedSnapshot, initial)
    XCTAssertEqual(store.revision, 0)
    XCTAssertNil(model.schedulingSessionID)
  }

  @MainActor
  func testAbandonedRecommendationNeverCreatesEvent() async throws {
    let draft = validDraft()
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    model.draft.title = "다시 작성하는 모임"

    let created = await model.createSelectedEvent()

    XCTAssertNil(created)
    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.selectedCandidate)
    XCTAssertEqual(eventRepository.createCallCount, 0)
  }

  @MainActor
  func testFinalSelectionCreatesExactlyOnceAndSavesAllFields()
    async throws
  {
    let catalog = DemoCatalog.standard
    let draft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 11),
      durationMinutes: 60
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventID = uuid(803)
    let eventRepository = EventCreationEventRepositorySpy(
      eventID: eventID,
      suspendsCreate: true
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()
    let selectedCandidate = try XCTUnwrap(model.allCandidates.first)
    model.selectCandidate(selectedCandidate)

    let firstCreate = Task { @MainActor in
      await model.createSelectedEvent()
    }
    await eventRepository.waitUntilCreateIsPending()
    XCTAssertEqual(model.phase, .saving)

    var changedDraft = model.draft
    changedDraft.title = "저장 중 변경"
    model.draft = changedDraft

    XCTAssertEqual(model.draft, draft)

    let duplicateCreate = await model.createSelectedEvent()

    XCTAssertNil(duplicateCreate)
    XCTAssertEqual(eventRepository.createCallCount, 1)
    eventRepository.resumePendingCreate()
    let firstCreated = await firstCreate.value
    let created = try XCTUnwrap(firstCreated)

    XCTAssertEqual(eventRepository.createCallCount, 1)
    XCTAssertEqual(eventRepository.actingUserIDs, [catalog.currentUser.id])
    let input = try XCTUnwrap(eventRepository.inputs.onlyElement)
    XCTAssertEqual(input.groupID, draft.groupID)
    XCTAssertEqual(input.creatorID, catalog.currentUser.id)
    XCTAssertEqual(input.title, "새 모임")
    XCTAssertEqual(input.start, selectedCandidate.candidate.interval.start)
    XCTAssertEqual(input.end, selectedCandidate.candidate.interval.end)
    XCTAssertEqual(input.capacity, draft.capacity)
    XCTAssertNil(input.location)
    XCTAssertEqual(created.id, eventID)
    XCTAssertEqual(created.groupID, input.groupID)
    XCTAssertEqual(created.creatorID, input.creatorID)
    XCTAssertEqual(created.title, input.title)
    XCTAssertEqual(created.start, input.start)
    XCTAssertEqual(created.end, input.end)
    XCTAssertEqual(created.capacity, input.capacity)
    XCTAssertEqual(created.participants.map(\.userID), [input.creatorID])
    XCTAssertEqual(created.lifecycle, .active)
    XCTAssertEqual(model.phase, .created(created))
  }

  @MainActor
  func testRescheduleDraftFactoryDefaultsToEveryonePolicy() throws {
    let original = try rescheduleEvent()

    let draft = EventCreationModel.rescheduleDraft(
      for: original,
      catalog: .standard,
      clock: testClock
    )

    XCTAssertEqual(draft.attendancePolicy, .everyone)
    XCTAssertEqual(draft.participantIDs, original.participants.map(\.userID))
    XCTAssertEqual(draft.title, original.title)
    XCTAssertEqual(draft.capacity, original.capacity)
  }

  @MainActor
  func testRescheduleTargetsAttendeesWithoutReaddingCreatorOrWaitlist()
    async throws
  {
    let catalog = DemoCatalog.standard
    let creatorID = catalog.currentUser.id
    let attendeeID = try XCTUnwrap(
      catalog.groups[0].memberIDs.first(where: { $0 != creatorID })
    )
    let waitlistedID = try XCTUnwrap(
      catalog.groups[0].memberIDs.first(where: {
        $0 != creatorID && $0 != attendeeID
      })
    )
    let waitlistEntry = WaitlistEntry(
      participantID: waitlistedID,
      requestedAt: seoulDate(day: 1, hour: 8)
    )
    let original = try Event(
      id: uuid(806),
      groupID: catalog.groups[0].id,
      creatorID: creatorID,
      title: "소유자가 참여를 취소한 모임",
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 11),
      capacity: 2,
      participants: [
        EventParticipant(userID: attendeeID, status: .attending),
        EventParticipant(userID: waitlistedID, status: .waitlisted),
      ],
      waitlist: [waitlistEntry]
    )
    let draft = EventCreationModel.rescheduleDraft(
      for: original,
      catalog: catalog,
      clock: testClock
    )

    XCTAssertEqual(draft.participantIDs, [attendeeID])
    XCTAssertFalse(draft.participantIDs.contains(creatorID))
    XCTAssertFalse(draft.participantIDs.contains(waitlistedID))
    XCTAssertThrowsError(
      try EventSchedulingAdapter().validateDraft(
        draft,
        catalog: catalog,
        creatorID: creatorID
      )
    ) {
      XCTAssertEqual($0 as? EventCreationInputError, .creatorNotSelected)
    }
    XCTAssertEqual(
      try EventSchedulingAdapter().validateDraft(
        draft,
        catalog: catalog,
        creatorID: creatorID,
        requiresCreatorInTargetSet: false
      ),
      Set([attendeeID])
    )

    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: EventCreationEventRepositorySpy(),
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertFalse(model.allCandidates.isEmpty)
    XCTAssertTrue(
      model.timelineEvaluations.allSatisfy {
        $0.totalParticipantCount == 1
      }
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
  }

  @MainActor
  func testRescheduleWithoutAttendeesFailsBeforeAvailabilitySnapshot()
    async throws
  {
    let catalog = DemoCatalog.standard
    let original = try Event(
      id: uuid(807),
      groupID: catalog.groups[0].id,
      creatorID: catalog.currentUser.id,
      title: "참여자가 없는 모임",
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 11),
      capacity: 2,
      participants: []
    )
    let draft = EventCreationModel.rescheduleDraft(
      for: original,
      catalog: catalog,
      clock: testClock
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: [])
    )
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: EventCreationEventRepositorySpy(),
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.input(.noParticipants)))
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)
  }

  @MainActor
  func testRescheduleExcludesUnsatisfiableAllOrganizersPolicy() throws {
    let users = DemoCatalog.standard.users
    let currentUser = DemoCatalog.standard.currentUser
    let organizer = try XCTUnwrap(
      users.first(where: { $0.id != currentUser.id })
    )
    let group = try Group(
      id: uuid(898),
      name: "역할 검증 그룹",
      members: [
        GroupMember(userID: currentUser.id, role: .member),
        GroupMember(userID: organizer.id, role: .organizer),
      ]
    )
    let catalog = try DemoCatalog(
      currentUser: currentUser,
      users: users,
      groups: [group]
    )
    let original = try Event(
      id: uuid(805),
      groupID: group.id,
      creatorID: currentUser.id,
      title: "운영진 없는 모임",
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 11),
      capacity: 1,
      participants: [
        EventParticipant(userID: currentUser.id, status: .attending)
      ]
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: [currentUser.id])
    )
    let eventRepository = EventCreationEventRepositorySpy()

    let rescheduleModel = EventCreationModel(
      draft: rescheduleDraft(for: original),
      operation: .reschedule(original),
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )
    let creationModel = EventCreationModel(
      draft: validDraft(),
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    XCTAssertEqual(
      rescheduleModel.selectableAttendancePolicies,
      [.everyone, .maximizeAttendance]
    )
    XCTAssertEqual(
      creationModel.selectableAttendancePolicies,
      AttendancePolicy.allCases
    )
  }

  @MainActor
  func testRescheduleBaselineUsesSameSearchWithoutRepositoryMutation()
    async throws
  {
    let original = try rescheduleEvent()
    let draft = rescheduleDraft(for: original)
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    XCTAssertEqual(model.draft.attendancePolicy, .everyone)
    XCTAssertTrue(model.isRescheduling)
    var attemptedMutation = model.draft
    attemptedMutation.title = "바꾸면 안 되는 제목"
    attemptedMutation.groupID = uuid(999)
    attemptedMutation.participantIDs = [original.creatorID]
    attemptedMutation.attendancePolicy = .maximizeAttendance
    attemptedMutation.capacity = (original.capacity ?? 0) + 10
    model.draft = attemptedMutation

    XCTAssertEqual(model.draft.title, original.title)
    XCTAssertEqual(model.draft.groupID, original.groupID)
    XCTAssertEqual(
      model.draft.participantIDs,
      original.participants.map(\.userID)
    )
    XCTAssertEqual(model.draft.attendancePolicy, .maximizeAttendance)
    XCTAssertEqual(model.draft.capacity, original.capacity)
    await model.findCandidates()

    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(eventRepository.mutationCallCount, 0)
    XCTAssertFalse(
      model.allCandidates.contains(where: {
        $0.candidate.interval.start == original.start
          && $0.candidate.interval.end == original.end
      })
    )
    XCTAssertFalse(
      model.timelineEvaluations.contains(where: {
        $0.interval.start == original.start && $0.interval.end == original.end
      })
    )

    model.selectBaseline()
    let completed = await model.saveSelectedEvent()

    XCTAssertEqual(completed, original)
    XCTAssertEqual(model.phase, .created(original))
    XCTAssertEqual(eventRepository.mutationCallCount, 0)
  }

  @MainActor
  func testRescheduleBaselineRemainsAvailableWhenNoNewCandidateExists()
    async throws
  {
    let original = try rescheduleEvent()
    var draft = rescheduleDraft(for: original)
    let day = MoyeobaTime.seoulCalendar().startOfDay(for: original.start)
    draft.schedulingScope = EventSchedulingScope(
      searchStartDay: day,
      preset: .custom,
      latestCandidateEnd: original.end,
      rangeOverrides: [
        EventCandidateDayOverride(
          day: day,
          ranges: [
            EventCandidateRangeDraft(
              id: uuid(805),
              start: original.start,
              end: original.end
            )
          ]
        )
      ],
      availabilityOverrides: []
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .noCandidates([]))
    XCTAssertTrue(model.allCandidates.isEmpty)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
    model.selectBaseline()
    let completed = await model.saveSelectedEvent()

    XCTAssertEqual(completed, original)
    XCTAssertEqual(eventRepository.mutationCallCount, 0)
  }

  @MainActor
  func testRescheduleNewCandidateMutatesExactlyOnceAndKeepsRequiredSet()
    async throws
  {
    let original = try rescheduleEvent()
    let draft = rescheduleDraft(for: original)
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()
    let candidate = try XCTUnwrap(model.allCandidates.first)
    model.selectCandidate(candidate)
    let expected = try rescheduledEvent(
      from: original,
      start: candidate.candidate.interval.start,
      end: candidate.candidate.interval.end
    )
    eventRepository.enqueueRescheduleResult(.success(expected))

    let completed = await model.saveSelectedEvent()

    XCTAssertEqual(completed, expected)
    XCTAssertEqual(eventRepository.createCallCount, 0)
    XCTAssertEqual(eventRepository.rescheduleCalls.count, 1)
    XCTAssertEqual(
      eventRepository.rescheduleCalls.first,
      EventCreationRescheduleCall(
        eventID: original.id,
        input: EventRescheduleInput(
          start: candidate.candidate.interval.start,
          end: candidate.candidate.interval.end
        ),
        actingUserID: DemoCatalog.standard.currentUser.id
      )
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
  }

  @MainActor
  func testClockBoundaryCannotReopenFlowDuringSuspendedReschedule()
    async throws
  {
    let clock = ManualTestClock(seoulDate(day: 2, hour: 8))
    let original = try rescheduleEvent()
    let draft = rescheduleDraft(for: original)
    let eventRepository = EventCreationEventRepositorySpy(
      suspendsReschedule: true
    )
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: eventRepository,
      clock: clock.clock
    )

    await model.findCandidates()
    let candidate = try XCTUnwrap(model.allCandidates.first)
    model.selectCandidate(candidate)
    model.recommendationScreenDidAppear()
    await clock.waitUntilSleeping()

    let saveTask = Task { @MainActor in
      await model.saveSelectedEvent()
    }
    await eventRepository.waitUntilRescheduleIsPending()
    XCTAssertEqual(model.phase, .saving)

    clock.set(seoulDate(day: 2, hour: 8, minute: 30))
    model.refreshClockState()
    for _ in 0..<5 { await Task.yield() }

    XCTAssertEqual(model.phase, .saving)
    XCTAssertNotNil(model.recommendationResult)
    let duplicate = await model.saveSelectedEvent()
    XCTAssertNil(duplicate)
    XCTAssertEqual(eventRepository.rescheduleCalls.count, 1)

    let expected = try rescheduledEvent(
      from: original,
      start: candidate.candidate.interval.start,
      end: candidate.candidate.interval.end
    )
    eventRepository.resumePendingReschedule(with: expected)
    let completed = await saveTask.value

    XCTAssertEqual(completed, expected)
    XCTAssertEqual(model.phase, .created(expected))
    XCTAssertEqual(eventRepository.rescheduleCalls.count, 1)
  }

  @MainActor
  func testDelayedRescheduleFailureInvalidatesCandidatesAfterClockBoundary()
    async throws
  {
    let clock = ManualTestClock(seoulDate(day: 2, hour: 8))
    let original = try rescheduleEvent()
    let draft = rescheduleDraft(for: original)
    let eventRepository = EventCreationEventRepositorySpy(
      suspendsReschedule: true
    )
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(original),
      catalog: .standard,
      scheduleRepository: EventCreationScheduleRepositorySpy(
        snapshot: snapshot(for: draft.participantIDs)
      ),
      eventRepository: eventRepository,
      clock: clock.clock
    )

    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    let saveTask = Task { @MainActor in
      await model.saveSelectedEvent()
    }
    await eventRepository.waitUntilRescheduleIsPending()

    clock.set(seoulDate(day: 2, hour: 8, minute: 30))
    eventRepository.failPendingReschedule(
      with: EventCreationTestError.saveFailed
    )
    let completed = await saveTask.value

    XCTAssertNil(completed)
    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.recommendationResult)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
    XCTAssertNil(model.selectedCandidate)
    XCTAssertEqual(eventRepository.rescheduleCalls.count, 1)
  }

  @MainActor
  func testSaveFailureRetainsSelectionAndCanRetry() async throws {
    let draft = validDraft()
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy(
      createErrors: [EventCreationTestError.saveFailed]
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: testClock
    )

    await model.findCandidates()
    let selectedCandidate = try XCTUnwrap(model.allCandidates.first)
    model.selectCandidate(selectedCandidate)

    let failedCreation = await model.createSelectedEvent()

    XCTAssertNil(failedCreation)
    XCTAssertEqual(model.phase, .failed(.creationUnavailable))
    XCTAssertEqual(model.selectedCandidate, selectedCandidate)
    XCTAssertNotNil(model.recommendationResult)
    XCTAssertEqual(eventRepository.createCallCount, 1)

    let retriedCreation = await model.createSelectedEvent()
    let created = try XCTUnwrap(retriedCreation)

    XCTAssertEqual(eventRepository.createCallCount, 2)
    XCTAssertEqual(eventRepository.inputs.count, 2)
    XCTAssertEqual(eventRepository.inputs.first, eventRepository.inputs.last)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(model.phase, .created(created))
  }

  private func validDraft(
    rangeID: UUID? = nil,
    start: Date? = nil,
    end: Date? = nil,
    durationMinutes: Int = 60
  ) -> EventCreationDraft {
    let catalog = DemoCatalog.standard
    let participantIDs = catalog.groups[0].memberIDs
    let rangeStart = start ?? seoulDate(day: 2, hour: 9)
    let rangeEnd = end ?? seoulDate(day: 2, hour: 12)
    let searchStartDay = MoyeobaTime.seoulCalendar().startOfDay(
      for: rangeStart
    )
    return EventCreationDraft(
      title: "  새 모임  ",
      groupID: catalog.groups[0].id,
      participantIDs: participantIDs,
      attendancePolicy: .everyone,
      schedulingScope: EventSchedulingScope(
        searchStartDay: searchStartDay,
        preset: .custom,
        latestCandidateEnd: rangeEnd,
        rangeOverrides: [
          EventCandidateDayOverride(
            day: searchStartDay,
            ranges: [
              EventCandidateRangeDraft(
                id: rangeID ?? uuid(800),
                start: rangeStart,
                end: rangeEnd
              )
            ]
          )
        ],
        availabilityOverrides: []
      ),
      durationMinutes: durationMinutes,
      capacity: participantIDs.count,
      avoidancePresets: [],
      timeOrdering: .standard
    )
  }

  private func rescheduleEvent() throws -> Event {
    let catalog = DemoCatalog.standard
    let participants = catalog.groups[0].memberIDs.map { participantID in
      EventParticipant(
        userID: participantID,
        status: .attending
      )
    }
    return try Event(
      id: uuid(804),
      groupID: catalog.groups[0].id,
      creatorID: catalog.currentUser.id,
      title: "기존 모임",
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 11),
      capacity: participants.count,
      participants: participants
    )
  }

  private func rescheduleDraft(for event: Event) -> EventCreationDraft {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 12),
      durationMinutes: 60
    )
    draft.title = event.title
    draft.groupID = event.groupID
    draft.participantIDs = event.participants.compactMap { participant in
      participant.status == .attending ? participant.userID : nil
    }
    draft.capacity = event.capacity
    return draft
  }

  private func rescheduledEvent(
    from event: Event,
    start: Date,
    end: Date
  ) throws -> Event {
    try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: event.title,
      location: event.location,
      start: start,
      end: end,
      capacity: event.capacity,
      participants: event.participants.filter { $0.status == .attending }
    )
  }

  private var testClock: AppClock {
    .fixed(seoulDate(day: 2, hour: 8))
  }

  private func materialization(
    for draft: EventCreationDraft,
    evaluationNow: Date? = nil
  ) throws -> EventSchedulingMaterialization {
    try EventSchedulingScopeMaterializer().materialize(
      draft.schedulingScope,
      evaluationNow: evaluationNow ?? seoulDate(day: 2, hour: 8)
    )
  }

  private func snapshot(
    for participantIDs: [UUID],
    busyIntervalsByParticipantID: [UUID: [BusyInterval]] = [:]
  ) -> ScheduleSnapshot {
    ScheduleSnapshot(
      currentUserID: DemoCatalog.standard.currentUser.id,
      currentUserSchedules: [],
      participantBusyIntervals: participantIDs.map { participantID in
        ParticipantBusyIntervals(
          participantID: participantID,
          intervals: busyIntervalsByParticipantID[participantID] ?? []
        )
      }
    )
  }

  private func seoulDate(
    year: Int = 2026,
    month: Int = 3,
    day: Int,
    hour: Int,
    minute: Int = 0
  ) -> Date {
    let calendar = MoyeobaTime.seoulCalendar()
    return calendar.date(
      from: DateComponents(
        timeZone: calendar.timeZone,
        year: year,
        month: month,
        day: day,
        hour: hour,
        minute: minute
      )
    )!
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

extension Collection {
  fileprivate var onlyElement: Element? {
    count == 1 ? first : nil
  }
}

private enum EventCreationTestError: Error {
  case saveFailed
  case unsupported
}

private final class MutableTestNow: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Date

  init(_ value: Date) {
    self.value = value
  }

  var clock: AppClock {
    AppClock.custom(
      now: { [self] in current() },
      sleepUntil: { _ in
        try await Task.sleep(nanoseconds: .max)
      }
    )
  }

  func set(_ value: Date) {
    lock.withLock {
      self.value = value
    }
  }

  private func current() -> Date {
    lock.withLock { value }
  }
}

private final class ManualTestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Date
  private var sleepers:
    [(
      deadline: Date,
      continuation: CheckedContinuation<Void, Never>
    )] = []
  private var sleepWaiters: [CheckedContinuation<Void, Never>] = []

  init(_ value: Date) {
    self.value = value
  }

  var clock: AppClock {
    AppClock.custom(
      now: { [self] in current() },
      sleepUntil: { [self] deadline in
        await sleep(until: deadline)
      }
    )
  }

  func set(_ value: Date) {
    let continuations: [CheckedContinuation<Void, Never>] = lock.withLock {
      self.value = value
      let ready = sleepers.filter { $0.deadline <= value }
      sleepers.removeAll { $0.deadline <= value }
      return ready.map(\.continuation)
    }
    for continuation in continuations {
      continuation.resume()
    }
  }

  func waitUntilSleeping() async {
    let alreadySleeping = lock.withLock { !sleepers.isEmpty }
    guard !alreadySleeping else { return }
    await withCheckedContinuation { continuation in
      lock.withLock {
        sleepWaiters.append(continuation)
      }
    }
  }

  private func sleep(until deadline: Date) async {
    await withCheckedContinuation { continuation in
      let waiters: [CheckedContinuation<Void, Never>] = lock.withLock {
        guard value < deadline else {
          continuation.resume()
          return []
        }
        sleepers.append((deadline, continuation))
        let waiters = sleepWaiters
        sleepWaiters.removeAll()
        return waiters
      }
      for waiter in waiters {
        waiter.resume()
      }
    }
  }

  private func current() -> Date {
    lock.withLock { value }
  }
}

@MainActor
private final class EventCreationScheduleRepositorySpy: ScheduleRepository {
  private let snapshotValue: ScheduleSnapshot
  private var snapshotErrors: [Error]
  private(set) var snapshotCallCount = 0

  init(
    snapshot: ScheduleSnapshot,
    snapshotErrors: [Error] = []
  ) {
    snapshotValue = snapshot
    self.snapshotErrors = snapshotErrors
  }

  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID>
  ) async throws -> ScheduleSnapshot {
    snapshotCallCount += 1
    if !snapshotErrors.isEmpty {
      throw snapshotErrors.removeFirst()
    }
    return snapshotValue
  }

  func createBatch(
    _ inputs: [ScheduleBlockInput], actingUserID: UUID
  ) async throws -> [ScheduleBlock] {
    throw EventCreationTestError.unsupported
  }

  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    throw EventCreationTestError.unsupported
  }

  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    throw EventCreationTestError.unsupported
  }

  func delete(id: UUID, actingUserID: UUID) async throws {
    throw EventCreationTestError.unsupported
  }
}

@MainActor
private final class EventCreationEventRepositorySpy: EventRepository {
  private let eventID: UUID
  private let suspendsCreate: Bool
  private let suspendsReschedule: Bool
  private var createErrors: [Error]
  private var pendingCreate: CheckedContinuation<Event, any Error>?
  private var createPendingWaiters: [CheckedContinuation<Void, Never>] = []
  private var pendingReschedule: CheckedContinuation<Event, any Error>?
  private var reschedulePendingWaiters: [CheckedContinuation<Void, Never>] = []
  private var rescheduleResults: [Result<Event, Error>] = []
  private(set) var inputs: [EventCreationInput] = []
  private(set) var actingUserIDs: [UUID] = []
  private(set) var rescheduleCalls: [EventCreationRescheduleCall] = []

  init(
    eventID: UUID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000899"
    )!,
    suspendsCreate: Bool = false,
    suspendsReschedule: Bool = false,
    createErrors: [Error] = []
  ) {
    self.eventID = eventID
    self.suspendsCreate = suspendsCreate
    self.suspendsReschedule = suspendsReschedule
    self.createErrors = createErrors
  }

  var createCallCount: Int {
    inputs.count
  }

  var mutationCallCount: Int {
    createCallCount + rescheduleCalls.count
  }

  func enqueueRescheduleResult(_ result: Result<Event, Error>) {
    rescheduleResults.append(result)
  }

  func snapshot() async throws -> EventSnapshot {
    throw EventCreationTestError.unsupported
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    inputs.append(input)
    actingUserIDs.append(actingUserID)
    if !createErrors.isEmpty {
      throw createErrors.removeFirst()
    }
    guard suspendsCreate else {
      return try makeEvent(from: input)
    }

    return try await withCheckedThrowingContinuation { continuation in
      pendingCreate = continuation
      let waiters = createPendingWaiters
      createPendingWaiters.removeAll()
      for waiter in waiters {
        waiter.resume()
      }
    }
  }

  func waitUntilCreateIsPending() async {
    guard pendingCreate == nil else { return }
    await withCheckedContinuation { continuation in
      createPendingWaiters.append(continuation)
    }
  }

  func resumePendingCreate() {
    guard let continuation = pendingCreate,
      let input = inputs.last
    else {
      return
    }
    pendingCreate = nil
    continuation.resume(with: Result { try makeEvent(from: input) })
  }

  func waitUntilRescheduleIsPending() async {
    guard pendingReschedule == nil else { return }
    await withCheckedContinuation { continuation in
      reschedulePendingWaiters.append(continuation)
    }
  }

  func resumePendingReschedule(with event: Event) {
    guard let continuation = pendingReschedule else { return }
    pendingReschedule = nil
    continuation.resume(returning: event)
  }

  func failPendingReschedule(with error: Error) {
    guard let continuation = pendingReschedule else { return }
    pendingReschedule = nil
    continuation.resume(throwing: error)
  }

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    throw EventCreationTestError.unsupported
  }

  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventCreationTestError.unsupported
  }

  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventCreationTestError.unsupported
  }

  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    rescheduleCalls.append(
      EventCreationRescheduleCall(
        eventID: eventID,
        input: input,
        actingUserID: actingUserID
      )
    )
    if suspendsReschedule {
      return try await withCheckedThrowingContinuation { continuation in
        pendingReschedule = continuation
        let waiters = reschedulePendingWaiters
        reschedulePendingWaiters.removeAll()
        for waiter in waiters {
          waiter.resume()
        }
      }
    }
    guard !rescheduleResults.isEmpty else {
      throw EventCreationTestError.unsupported
    }
    return try rescheduleResults.removeFirst().get()
  }

  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventCreationTestError.unsupported
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventCreationTestError.unsupported
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventCreationTestError.unsupported
  }

  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventCreationTestError.unsupported
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    throw EventCreationTestError.unsupported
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

private struct EventCreationRescheduleCall: Equatable {
  let eventID: UUID
  let input: EventRescheduleInput
  let actingUserID: UUID
}
