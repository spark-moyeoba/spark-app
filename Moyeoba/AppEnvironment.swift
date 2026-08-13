import Foundation

@MainActor
final class AppEnvironment {
  let catalog: DemoCatalog
  let scheduleRepository: any ScheduleRepository
  let eventRepository: any EventRepository
  let appleCalendarBusyProvider: any AppleCalendarBusyProviding
  let clock: AppClock

  init(
    catalog: DemoCatalog,
    scheduleRepository: any ScheduleRepository,
    eventRepository: any EventRepository,
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      DisconnectedAppleCalendarBusyProvider(),
    clock: AppClock = .system()
  ) {
    self.catalog = catalog
    self.scheduleRepository = scheduleRepository
    self.eventRepository = eventRepository
    self.appleCalendarBusyProvider = appleCalendarBusyProvider
    self.clock = clock
  }

  static func demo(
    scenario: DemoScenario = DemoScenarios.standard,
    scheduleUUIDGenerator: UUIDGenerator = .system(),
    eventUUIDGenerator: UUIDGenerator = .system(),
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      SystemAppleCalendarBusyProvider(),
    clock: AppClock = .system()
  ) throws -> AppEnvironment {
    let currentUserID = scenario.catalog.currentUser.id
    let scheduleRepository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      uuidGenerator: scheduleUUIDGenerator
    )
    let eventRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      groups: scenario.catalog.groups,
      events: scenario.events,
      uuidGenerator: eventUUIDGenerator,
      clock: clock
    )
    return AppEnvironment(
      catalog: scenario.catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      appleCalendarBusyProvider: appleCalendarBusyProvider,
      clock: clock
    )
  }

  static func persistent(
    snapshot: AppDomainSnapshot,
    persistence: any AppSnapshotPersistence,
    scheduleUUIDGenerator: UUIDGenerator = .system(),
    eventUUIDGenerator: UUIDGenerator = .system(),
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      SystemAppleCalendarBusyProvider(),
    clock: AppClock = .system()
  ) -> AppEnvironment {
    let store = LocalAppStore(
      snapshot: snapshot,
      persistence: persistence,
      scheduleUUIDGenerator: scheduleUUIDGenerator,
      eventUUIDGenerator: eventUUIDGenerator
    )
    return AppEnvironment(
      catalog: snapshot.catalog,
      scheduleRepository: PersistentScheduleRepository(store: store),
      eventRepository: PersistentEventRepository(store: store, clock: clock),
      appleCalendarBusyProvider: appleCalendarBusyProvider,
      clock: clock
    )
  }
}
