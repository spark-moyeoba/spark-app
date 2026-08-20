import Foundation

@MainActor
final class AppEnvironment {
  let catalog: DemoCatalog
  let scheduleRepository: any ScheduleRepository
  let eventRepository: any EventRepository
  let schedulingSessionRepository: (any SchedulingSessionRepository)?
  let appleCalendarBusyProvider: any AppleCalendarBusyProviding
  let clock: AppClock

  init(
    catalog: DemoCatalog,
    scheduleRepository: any ScheduleRepository,
    eventRepository: any EventRepository,
    schedulingSessionRepository: (any SchedulingSessionRepository)? = nil,
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      DisconnectedAppleCalendarBusyProvider(),
    clock: AppClock = .system()
  ) {
    self.catalog = catalog
    self.scheduleRepository = scheduleRepository
    self.eventRepository = eventRepository
    self.schedulingSessionRepository = schedulingSessionRepository
    self.appleCalendarBusyProvider = appleCalendarBusyProvider
    self.clock = clock
  }

  static func demo(
    scenario: DemoScenario = DemoScenarios.standard,
    scheduleUUIDGenerator: UUIDGenerator = .system(),
    eventUUIDGenerator: UUIDGenerator = .system(),
    schedulingSessionUUIDGenerator: UUIDGenerator = .system(),
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      SystemAppleCalendarBusyProvider(),
    clock: AppClock = .system()
  ) throws -> AppEnvironment {
    let snapshot = try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events,
      schedulingSessions: scenario.schedulingSessions
    )
    let store = LocalAppStore(
      snapshot: snapshot,
      scheduleUUIDGenerator: scheduleUUIDGenerator,
      eventUUIDGenerator: eventUUIDGenerator,
      schedulingSessionUUIDGenerator: schedulingSessionUUIDGenerator
    )
    return AppEnvironment(
      catalog: scenario.catalog,
      scheduleRepository: PersistentScheduleRepository(store: store),
      eventRepository: PersistentEventRepository(store: store, clock: clock),
      schedulingSessionRepository: PersistentSchedulingSessionRepository(
        store: store,
        clock: clock
      ),
      appleCalendarBusyProvider: appleCalendarBusyProvider,
      clock: clock
    )
  }

  static func persistent(
    snapshot: AppDomainSnapshot,
    persistence: any AppSnapshotPersistence,
    scheduleUUIDGenerator: UUIDGenerator = .system(),
    eventUUIDGenerator: UUIDGenerator = .system(),
    schedulingSessionUUIDGenerator: UUIDGenerator = .system(),
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      SystemAppleCalendarBusyProvider(),
    clock: AppClock = .system()
  ) -> AppEnvironment {
    let store = LocalAppStore(
      snapshot: snapshot,
      persistence: persistence,
      scheduleUUIDGenerator: scheduleUUIDGenerator,
      eventUUIDGenerator: eventUUIDGenerator,
      schedulingSessionUUIDGenerator: schedulingSessionUUIDGenerator
    )
    return AppEnvironment(
      catalog: snapshot.catalog,
      scheduleRepository: PersistentScheduleRepository(store: store),
      eventRepository: PersistentEventRepository(store: store, clock: clock),
      schedulingSessionRepository: PersistentSchedulingSessionRepository(
        store: store,
        clock: clock
      ),
      appleCalendarBusyProvider: appleCalendarBusyProvider,
      clock: clock
    )
  }
}
