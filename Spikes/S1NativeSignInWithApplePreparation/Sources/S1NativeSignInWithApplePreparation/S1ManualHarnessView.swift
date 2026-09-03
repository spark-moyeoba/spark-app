import AuthenticationServices
import Foundation
import SwiftUI

@MainActor
public struct S1ManualHarnessView: View {
  private let gateway: any S1AuthSessionGateway
  private let expectedAudience: String

  @State private var stateMachine = S1SessionStateMachine()
  @State private var pendingNonce: AppleSignInNonce?
  @State private var tokenPreflightStatus = "아직 확인하지 않음"
  @State private var profilePayloadStatus = "아직 확인하지 않음"

  public init(configuration: S1RuntimeConfiguration) {
    gateway = SupabaseAppleSessionGateway(
      projectURL: configuration.projectURL,
      publishableKey: configuration.publishableKey
    )
    expectedAudience = configuration.expectedAudience
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("P1 Gate 0 · S1")
        .font(.title.bold())

      Text(statusText)
        .font(.headline)

      Text("Token preflight: \(tokenPreflightStatus)")
        .font(.footnote)

      Text("Optional profile payload: \(profilePayloadStatus)")
        .font(.footnote)

      SignInWithAppleButton(.signIn) { request in
        stateMachine.beginAuthentication()
        do {
          let nonce = try AppleSignInNonce.generate()
          pendingNonce = nonce
          request.requestedScopes = [.fullName, .email]
          request.nonce = nonce.hashedValue
        } catch {
          pendingNonce = nil
          stateMachine.fail("nonce 생성 실패")
        }
      } onCompletion: { result in
        handleAuthorization(result)
      }
      .signInWithAppleButtonStyle(.black)
      .frame(height: 48)
      .disabled(!stateMachine.canBeginAuthentication)

      Button("Logout") {
        stateMachine.requestLogout()
        Task {
          do {
            try await gateway.signOutCurrentSession()
          } catch {
            stateMachine.recordRemoteLogoutWarning("remote revoke 미완료")
          }
        }
      }
      .disabled(!canLogout)

      Text("ID/access/refresh token과 Apple 개인 claim은 표시하거나 기록하지 않습니다.")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding(24)
    .task {
      for await event in gateway.authEvents() {
        receiveProviderEvent(event)
      }
    }
  }

  private var canLogout: Bool {
    switch stateMachine.state {
    case .authenticated, .refreshingStoredSession:
      return true
    default:
      return false
    }
  }

  private var statusText: String {
    switch stateMachine.state {
    case .restoring:
      return "저장된 provider session 확인 중"
    case .signedOut(let warning):
      return warning.map { "Signed out · \($0)" } ?? "Signed out"
    case .authenticating:
      return "Apple token을 provider session으로 교환 중"
    case .refreshingStoredSession:
      return "만료된 저장 session 갱신 중"
    case .authenticated:
      return "Authenticated session active"
    }
  }

  private func handleAuthorization(
    _ result: Result<ASAuthorization, any Error>
  ) {
    guard let nonce = pendingNonce else {
      stateMachine.fail("pending nonce 없음")
      return
    }
    pendingNonce = nil

    switch result {
    case .failure:
      stateMachine.fail("Apple authorization 취소 또는 실패")
    case .success(let authorization):
      guard
        let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
        let identityToken = credential.identityToken,
        let idToken = String(data: identityToken, encoding: .utf8)
      else {
        stateMachine.fail("Apple ID token 없음")
        return
      }

      profilePayloadStatus =
        "name=\(credential.fullName == nil ? "no" : "yes"), "
        + "email=\(credential.email == nil ? "no" : "yes")"

      do {
        let preflight = try AppleIdentityTokenPreflight.inspect(
          idToken: idToken,
          expectedAudience: expectedAudience,
          expectedHashedNonce: nonce.hashedValue,
          now: Date()
        )
        guard preflight.allChecksMatch else {
          stateMachine.fail("token preflight 불일치")
          return
        }
        tokenPreflightStatus = "issuer/audience/expiry/nonce 일치"
      } catch {
        tokenPreflightStatus = "불일치"
        stateMachine.fail("token preflight 실패")
        return
      }

      Task {
        do {
          let session = try await gateway.signInWithApple(
            idToken: idToken,
            rawNonce: nonce.rawValue
          )
          receiveProviderEvent(.signedIn(session))
        } catch {
          stateMachine.fail("Supabase session 생성 실패")
        }
      }
    }
  }

  private func receiveProviderEvent(_ event: S1ProviderAuthEvent) {
    let disposition = stateMachine.receive(event)
    guard disposition == .removeLateCurrentSession else { return }

    Task {
      do {
        try await gateway.signOutCurrentSession()
      } catch {
        stateMachine.recordRemoteLogoutWarning("late refresh cleanup 미완료")
      }
    }
  }
}
