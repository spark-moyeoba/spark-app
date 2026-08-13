import Foundation
import Observation

enum AppBootstrapBusyPhase: Equatable, Sendable {
  case loading
  case bootstrapping
  case catchingUp
  case resetting
}

enum AppBootstrapRecoveryReason {
  case corrupt(AppSnapshotCorruption)
  case unsupportedVersion(Int, SchemaVersionMismatch)
  case readFailure(AppSnapshotReadFailure)
  case seedConstructionFailure(any Error)
  case seedWriteFailure(any Error)
  case environmentConstructionFailure(any Error)
  case catchUpFailure(any Error)
}

struct AppBootstrapRecovery {
  let reason: AppBootstrapRecoveryReason
  let resetFailure: (any Error)?

  init(
    reason: AppBootstrapRecoveryReason,
    resetFailure: (any Error)? = nil
  ) {
    self.reason = reason
    self.resetFailure = resetFailure
  }

  // readFailure는 손상이 아니라 일시적 접근 실패일 수 있으므로
  // 정상 snapshot을 지울 수 있는 destructive reset을 노출하지 않는다.
  var allowsDestructiveReset: Bool {
    switch reason {
    case .readFailure:
      false
    case .corrupt, .unsupportedVersion, .seedConstructionFailure,
      .seedWriteFailure, .environmentConstructionFailure, .catchUpFailure:
      true
    }
  }
}

enum AppBootstrapPhase {
  case idle
  case busy(AppBootstrapBusyPhase)
  case ready(generation: Int)
  case recovery(AppBootstrapRecovery)
}

@MainActor
@Observable
final class AppBootstrapModel {
  typealias SeedProvider = @MainActor () throws -> AppDomainSnapshot
  typealias EnvironmentBuilder =
    @MainActor (AppDomainSnapshot) throws -> AppEnvironment
  typealias WaitlistCatchUp = @MainActor (AppEnvironment) async throws -> Void

  private enum ResetOrigin {
    case ready(environment: AppEnvironment, generation: Int)
    case recovery(AppBootstrapRecovery)
  }

  private let persistence: any AppSnapshotPersistence
  private let seedProvider: SeedProvider
  private let environmentBuilder: EnvironmentBuilder
  private let waitlistCatchUp: WaitlistCatchUp

  private var isOperating = false
  private var generation = 0

  private(set) var phase: AppBootstrapPhase = .idle
  private(set) var environment: AppEnvironment?
  private(set) var isResetConfirmationPresented = false
  private(set) var readyResetFailure: (any Error)?

  init(
    persistence: any AppSnapshotPersistence,
    seedProvider: @escaping SeedProvider,
    environmentBuilder: @escaping EnvironmentBuilder,
    waitlistCatchUp: @escaping WaitlistCatchUp = { environment in
      _ = try await environment.eventRepository.snapshot()
    }
  ) {
    self.persistence = persistence
    self.seedProvider = seedProvider
    self.environmentBuilder = environmentBuilder
    self.waitlistCatchUp = waitlistCatchUp
  }

  func startIfNeeded() async {
    guard case .idle = phase else { return }
    await loadAndPrepareEnvironment()
  }

  func retryRecovery() async {
    guard !isResetConfirmationPresented,
      case .recovery = phase
    else { return }
    await loadAndPrepareEnvironment()
  }

  func requestReset() {
    guard !isOperating else { return }
    switch phase {
    case .ready:
      isResetConfirmationPresented = true
    case .recovery(let recovery):
      guard recovery.allowsDestructiveReset else { return }
      isResetConfirmationPresented = true
    case .idle, .busy:
      break
    }
  }

  func cancelReset() {
    guard !isOperating else { return }
    isResetConfirmationPresented = false
  }

  func confirmReset() async {
    guard isResetConfirmationPresented, !isOperating else { return }
    guard let origin = resetOrigin() else {
      isResetConfirmationPresented = false
      return
    }

    isResetConfirmationPresented = false
    isOperating = true
    phase = .busy(.resetting)
    defer { isOperating = false }

    let seed: AppDomainSnapshot
    do {
      seed = try seedProvider()
    } catch {
      transitionAfterFailedReset(error, origin: origin)
      return
    }

    do {
      try persistence.replace(with: seed)
    } catch {
      transitionAfterFailedReset(error, origin: origin)
      return
    }

    await prepareEnvironment(
      from: seed,
      constructionFailure: { error in
        .environmentConstructionFailure(error)
      }
    )
  }

  private func loadAndPrepareEnvironment() async {
    guard !isOperating else { return }
    isOperating = true
    environment = nil
    readyResetFailure = nil
    phase = .busy(.loading)
    defer { isOperating = false }

    persistence.removeOrphanedTemporaryFiles()
    switch persistence.load() {
    case .missing:
      phase = .busy(.bootstrapping)
      let seed: AppDomainSnapshot
      do {
        seed = try seedProvider()
      } catch {
        transitionToRecovery(.seedConstructionFailure(error))
        return
      }
      do {
        try persistence.replace(with: seed)
      } catch {
        transitionToRecovery(.seedWriteFailure(error))
        return
      }
      await prepareEnvironment(
        from: seed,
        constructionFailure: { error in
          .environmentConstructionFailure(error)
        }
      )
    case .loaded(let snapshot):
      await prepareEnvironment(
        from: snapshot,
        constructionFailure: { error in
          .environmentConstructionFailure(error)
        }
      )
    case .corrupt(let reason):
      transitionToRecovery(.corrupt(reason))
    case .unsupportedVersion(let version, let mismatch):
      transitionToRecovery(.unsupportedVersion(version, mismatch))
    case .readFailure(let failure):
      transitionToRecovery(.readFailure(failure))
    }
  }

  private func prepareEnvironment(
    from snapshot: AppDomainSnapshot,
    constructionFailure: (any Error) -> AppBootstrapRecoveryReason
  ) async {
    let candidateEnvironment: AppEnvironment
    do {
      candidateEnvironment = try environmentBuilder(snapshot)
    } catch {
      transitionToRecovery(constructionFailure(error))
      return
    }

    phase = .busy(.catchingUp)
    do {
      try await waitlistCatchUp(candidateEnvironment)
    } catch {
      transitionToRecovery(.catchUpFailure(error))
      return
    }

    environment = candidateEnvironment
    readyResetFailure = nil
    generation += 1
    phase = .ready(generation: generation)
  }

  private func resetOrigin() -> ResetOrigin? {
    switch phase {
    case .ready(let generation):
      guard let environment else { return nil }
      return .ready(environment: environment, generation: generation)
    case .recovery(let recovery):
      guard recovery.allowsDestructiveReset else { return nil }
      return .recovery(recovery)
    case .idle, .busy:
      return nil
    }
  }

  private func transitionAfterFailedReset(
    _ error: any Error,
    origin: ResetOrigin
  ) {
    switch origin {
    case .ready(let environment, let generation):
      self.environment = environment
      readyResetFailure = error
      phase = .ready(generation: generation)
    case .recovery(let recovery):
      environment = nil
      phase = .recovery(
        AppBootstrapRecovery(
          reason: recovery.reason,
          resetFailure: error
        )
      )
    }
  }

  private func transitionToRecovery(
    _ reason: AppBootstrapRecoveryReason
  ) {
    environment = nil
    isResetConfirmationPresented = false
    phase = .recovery(AppBootstrapRecovery(reason: reason))
  }
}
