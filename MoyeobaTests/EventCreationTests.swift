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
        ScheduleRepositoryError.participantNotFound(missingParticipantID),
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
    XCTAssertEqual(result.candidateRanges.map(\.interval.start), [
      seoulDate(day: 2, hour: 10, minute: 30),
      seoulDate(day: 3, hour: 9),
      seoulDate(day: 4, hour: 9),
    ])
    XCTAssertEqual(result.candidateRanges.map(\.interval.end), [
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
    XCTAssertEqual(yearResult.candidateRanges.map(\.interval.start), [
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
    XCTAssertEqual(leapResult.candidateRanges.map(\.interval.start), [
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
  func testMinimumParticipantsDoesNotRemoveFeasibleCandidates()
    async throws
  {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 12),
      durationMinutes: 30
    )
    draft.minimumParticipants = draft.participantIDs.count
    let unavailableParticipantID = try XCTUnwrap(
      draft.participantIDs.first(where: {
        $0 != DemoCatalog.standard.currentUser.id
      })
    )
    let busyInterval = try BusyInterval(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 13)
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
    XCTAssertTrue(
      model.allCandidates.allSatisfy {
        $0.candidate.availableParticipantCount < draft.minimumParticipants
      }
    )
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
    draft.requiredParticipantIDs.insert(guestID)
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
  func testExpiredSearchStartRequiresExplicitContinueAndPreservesOtherInput()
    async
  {
    let now = MutableTestNow(seoulDate(day: 3, hour: 0, minute: 1))
    var draft = validDraft()
    draft.title = "자정 뒤에도 보존"
    draft.schedulingScope.preset = .todayIncludedThreeDays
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

    XCTAssertEqual(
      model.phase,
      .failed(.schedulingScope(.searchStartDayExpired))
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)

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
    XCTAssertEqual(input.participantIDs, draft.participantIDs)
    XCTAssertEqual(created.id, eventID)
    XCTAssertEqual(created.groupID, input.groupID)
    XCTAssertEqual(created.creatorID, input.creatorID)
    XCTAssertEqual(created.title, input.title)
    XCTAssertEqual(created.start, input.start)
    XCTAssertEqual(created.end, input.end)
    XCTAssertEqual(created.capacity, input.capacity)
    XCTAssertEqual(created.participants.map(\.userID), input.participantIDs)
    XCTAssertEqual(model.phase, .created(created))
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
      requiredParticipantIDs: [catalog.currentUser.id],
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
      minimumParticipants: 2,
      avoidancePresets: [],
      timeOrdering: .standard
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
  private var sleepers: [(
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
    continuations.forEach { $0.resume() }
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
      waiters.forEach { $0.resume() }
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
  private var createErrors: [Error]
  private var pendingCreate: CheckedContinuation<Event, any Error>?
  private var createPendingWaiters: [CheckedContinuation<Void, Never>] = []
  private(set) var inputs: [EventCreationInput] = []
  private(set) var actingUserIDs: [UUID] = []

  init(
    eventID: UUID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000899"
    )!,
    suspendsCreate: Bool = false,
    createErrors: [Error] = []
  ) {
    self.eventID = eventID
    self.suspendsCreate = suspendsCreate
    self.createErrors = createErrors
  }

  var createCallCount: Int {
    inputs.count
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

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    throw EventCreationTestError.unsupported
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventCreationTestError.unsupported
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventCreationTestError.unsupported
  }

  private func makeEvent(from input: EventCreationInput) throws -> Event {
    try Event(
      id: eventID,
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      start: input.start,
      end: input.end,
      capacity: input.capacity,
      participants: input.participantIDs.map { participantID in
        EventParticipant(
          userID: participantID,
          status: participantID == input.creatorID ? .attending : .pending
        )
      }
    )
  }
}
