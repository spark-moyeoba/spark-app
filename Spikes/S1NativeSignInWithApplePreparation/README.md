# P1 Gate 0 S1 — native Sign in with Apple preparation

This isolated spike prepares every locally verifiable part of S1 without changing the production app or pretending that Apple/provider-dependent checks passed.

## Prepared boundary

- `supabase-swift` `2.54.1` exact pin and Keychain-backed session storage
- cryptographically random raw nonce and SHA-256 nonce sent to Apple
- native `AuthenticationServices.SignInWithAppleButton` requesting name and email
- local, non-authoritative `iss`/`aud`/`exp`/nonce consistency preflight before token exchange
- Supabase `signInWithIdToken(provider: .apple, idToken:, nonce:)`
- `authStateChanges` mapping for initial-session restore, sign-in, refresh and sign-out
- expired local initial-session fencing until the SDK emits a non-expired refresh
- sign-in entry only after initial restore has reached signed-out, and disabled again until a requested logout's local signed-out settlement arrives
- immediate signed-out UI transition with current-session `.local` logout, plus provider-event fencing and repeated local cleanup if an in-flight SDK refresh completes after logout
- a standalone iOS host with the primary Bundle ID and Sign in with Apple entitlement
- deterministic unit tests that use no Apple ID token, provider session or project credential

The client preflight never validates the token signature and is not an authorization boundary. Apple token verification and provider session issuance remain Supabase Auth responsibilities. The ID token, access token, refresh token, Apple subject, email and project credential are never logged by the harness.

## Local verification before Apple access

Run from this directory:

```sh
swift test \
  -c release \
  --scratch-path /tmp/moyeoba-s1-swiftpm-build

xcodebuild \
  -project S1NativeSignInWithApplePreparation.xcodeproj \
  -scheme S1NativeSignInWithApplePreparationHost \
  -destination 'generic/platform=iOS' \
  -configuration Release \
  -derivedDataPath /tmp/moyeoba-s1-host \
  -clonedSourcePackagesDirPath /tmp/moyeoba-s1-source-packages \
  CODE_SIGNING_ALLOWED=NO \
  build
```

These commands prove the deterministic contracts and generic iOS compilation only. They do not prove a native Apple round-trip, Keychain restore across process launches or hosted logout.

## Human/Apple continuation — not yet executed

1. In Apple Developer Portal, confirm that `io.github.spark-moyeoba.moyeoba` belongs to the intended team and enable Sign in with Apple on its primary App ID.
2. In the hosted Supabase Apple provider configuration, register that exact Bundle ID as an authorized client ID. Do not create a Services ID, web redirect flow or `.p8` client-secret flow for this native-only P1 spike.
3. On a disposable/test device, open the standalone project, select the signing team, and verify that the entitlement resolves without adding a different Bundle ID. Because the host intentionally uses the primary Bundle ID to prove the `aud` claim, installing it can replace another installed Moyeoba binary on that device.
4. Add these scheme environment variables without committing their values:
   - `MOYEBA_S1_SUPABASE_URL`
   - `MOYEBA_S1_SUPABASE_PUBLISHABLE_KEY`
5. On a physical device, run sign-in and record only the boolean diagnostic that issuer, audience, expiry and nonce matched, plus whether optional name/email payloads were present. Never copy the ID token or personal claims into a log or document.
6. Relaunch the app and confirm the first usable provider event is a non-expired session from Keychain. If an expired local session is emitted first, confirm the harness remains in refresh state and never reports authenticated before a non-expired refresh. Disable network and record the resulting provider behavior without claiming A3 offline bootstrap semantics.
7. With the same account valid on a second device/session, tap logout on the first device. Where practical, perform this while an expired/near-expiry session refresh is controlled or in flight. Confirm the first UI remains signed-out after any late refresh event and relaunch has no local session, while the second device remains valid. Then sign in again on the first device.

Pinned `supabase-swift` can finish an already in-flight refresh after `.local` logout and write that refreshed session to Keychain again. The harness therefore fences late provider events and requests local cleanup again; it does not introduce a custom token format or durable cleanup journal. The physical-device relaunch result above is required before S1 PASS and is not claimed by the local unit test.

S1 becomes PASS only after those Apple/provider/device steps complete. Until then this directory is a **prepared, locally green prerequisite**, not S1 execution evidence.
