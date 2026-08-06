import Foundation

@MainActor
final class AppEnvironment {
  let catalog: DemoCatalog
  let scheduleRepository: any ScheduleRepository
  let eventRepository: any EventRepository

  init(
    catalog: DemoCatalog,
    scheduleRepository: any ScheduleRepository,
    eventRepository: any EventRepository
  ) {
    self.catalog = catalog
    self.scheduleRepository = scheduleRepository
    self.eventRepository = eventRepository
  }

  static func demo(
    scenario: DemoScenario = DemoScenarios.standard,
    scheduleUUIDGenerator: UUIDGenerator = .system(),
    eventUUIDGenerator: UUIDGenerator = .system()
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
      events: scenario.events,
      uuidGenerator: eventUUIDGenerator
    )
    return AppEnvironment(
      catalog: scenario.catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )
  }
}
