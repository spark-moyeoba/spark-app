import SwiftUI

@MainActor
struct AppBootstrapRootView: View {
  @Bindable var model: AppBootstrapModel
  @State private var isConfirmingReset = false

  var body: some View {
    content
      .task {
        await model.startIfNeeded()
      }
      .confirmationDialog(
        "앱 데이터를 초기화할까요?",
        isPresented: resetConfirmation,
        titleVisibility: .visible
      ) {
        Button("앱 데이터 초기화", role: .destructive) {
          isConfirmingReset = true
          Task {
            await model.confirmReset()
            isConfirmingReset = false
          }
        }
        .accessibilityIdentifier("recovery.reset.confirm")

        Button("취소", role: .cancel) {
          model.cancelReset()
        }
      } message: {
        Text(
          "앱에 저장된 시간표, 활동, 대기 목록이 초기 데이터로 바뀌며 "
            + "되돌릴 수 없습니다. Apple Calendar 일정과 공유 결과는 "
            + "변경하지 않습니다."
        )
      }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .idle:
      progressView(label: "앱을 준비하는 중", identifier: "bootstrap.loading")
    case .busy(let busyPhase):
      progressView(
        label: busyPhase.label,
        identifier: busyPhase == .resetting
          ? "reset.progress"
          : "bootstrap.loading"
      )
    case .ready(let generation):
      if let environment = model.environment {
        ZStack(alignment: .top) {
          AppShell(
            environment: environment,
            onResetRequest: model.requestReset
          )

          if model.readyResetFailure != nil {
            resetFailureBanner
          }
        }
        .id(generation)
      } else {
        progressView(
          label: "앱을 준비하는 중",
          identifier: "bootstrap.loading"
        )
      }
    case .recovery(let recovery):
      AppRecoveryView(
        recovery: recovery,
        retry: {
          Task { await model.retryRecovery() }
        },
        requestReset: model.requestReset
      )
    }
  }

  private var resetConfirmation: Binding<Bool> {
    Binding(
      get: { model.isResetConfirmationPresented },
      set: { isPresented in
        if !isPresented, !isConfirmingReset {
          model.cancelReset()
        }
      }
    )
  }

  private var resetFailureBanner: some View {
    Text("앱 데이터를 초기화하지 못했습니다. 기존 데이터는 유지됩니다.")
      .font(.footnote.weight(.semibold))
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(.red, in: Capsule())
      .padding(.top, 12)
      .accessibilityIdentifier("reset.failure")
  }

  private func progressView(
    label: String,
    identifier: String
  ) -> some View {
    ProgressView(label)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityIdentifier(identifier)
  }
}

private struct AppRecoveryView: View {
  let recovery: AppBootstrapRecovery
  let retry: () -> Void
  let requestReset: () -> Void

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(spacing: 16) {
          Image(systemName: "externaldrive.badge.exclamationmark")
            .font(.system(size: 52))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

          Text(presentation.title)
            .font(.title2.bold())
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

          VStack(spacing: 8) {
            Text(presentation.message)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
            Text(presentation.kind)
              .font(.caption)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("recovery.kind")

            if recovery.resetFailure != nil {
              Text("초기화하지 못했습니다. 원본 데이터는 그대로 유지됩니다.")
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("reset.failure")
            }
          }
          .accessibilityElement(children: .contain)

          Button("다시 시도", action: retry)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("recovery.retry")

          if recovery.allowsDestructiveReset {
            Button("앱 데이터 초기화", role: .destructive, action: requestReset)
              .buttonStyle(.bordered)
              .accessibilityIdentifier("recovery.reset")
          }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recovery.screen")
      }
    }
  }

  private var presentation: (title: String, message: String, kind: String) {
    switch recovery.reason {
    case .corrupt:
      (
        "저장된 데이터를 열 수 없어요",
        "원본을 보존했습니다. 다시 시도하거나 확인 후 초기화할 수 있습니다.",
        "corrupt"
      )
    case .unsupportedVersion(let version, .olderThanSupported):
      (
        "이전 개발 데이터를 열 수 없어요",
        "저장된 형식 버전은 \(version)입니다. 원본을 보존했으며, "
          + "초기화하면 현재 형식으로 다시 시작할 수 있습니다.",
        "unsupported-version-\(version)"
      )
    case .unsupportedVersion(let version, .newerThanSupported):
      (
        "앱 업데이트가 필요해요",
        "저장된 형식 버전은 \(version)입니다. 이 앱보다 새 형식이므로 "
          + "앱을 업데이트해 주세요. 원본은 변경하지 않았습니다.",
        "unsupported-version-\(version)"
      )
    case .readFailure:
      (
        "저장 파일을 읽을 수 없어요",
        "파일 접근 상태를 확인한 뒤 다시 시도해 주세요.",
        "read-failure"
      )
    case .seedConstructionFailure:
      (
        "초기 데이터를 준비하지 못했어요",
        "다시 시도하거나 앱 데이터를 초기화해 주세요.",
        "seed-construction-failure"
      )
    case .seedWriteFailure:
      (
        "초기 데이터를 저장하지 못했어요",
        "메모리 전용 상태로 시작하지 않았습니다. 다시 시도해 주세요.",
        "seed-write-failure"
      )
    case .environmentConstructionFailure:
      (
        "저장된 데이터를 사용할 수 없어요",
        "원본을 보존했습니다. 다시 시도해 주세요.",
        "environment-construction-failure"
      )
    case .catchUpFailure:
      (
        "저장 상태를 최신화하지 못했어요",
        "원본을 보존했습니다. 다시 시도해 주세요.",
        "catch-up-failure"
      )
    }
  }
}

extension AppBootstrapBusyPhase {
  fileprivate var label: String {
    switch self {
    case .loading:
      "저장된 데이터를 불러오는 중"
    case .bootstrapping:
      "초기 데이터를 저장하는 중"
    case .catchingUp:
      "대기 목록을 최신화하는 중"
    case .resetting:
      "앱 데이터를 초기화하는 중"
    }
  }
}
