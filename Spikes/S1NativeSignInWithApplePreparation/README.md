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

## Apple/device continuation — in progress

1. Completed 2026-09-24: Apple Developer Portal shows an active Program membership, and `io.github.spark-moyeoba.moyeoba` is registered as an explicit primary App ID with Sign in with Apple enabled. The host project now uses that team's signing ID.
2. Verified 2026-09-24: the hosted Supabase Apple provider is enabled with exactly that Bundle ID as its Client ID. No Services ID, web redirect flow or `.p8` client-secret flow is used for this native-only P1 spike. The project was resumed from a Free-plan pause; configuration alone does not prove that a device can complete sign-in.
3. Completed 2026-09-24: the intended Apple Developer account appears in Xcode Accounts, the test iPhone is paired and registered for development, and a Debug device build is signed with the Sign in with Apple entitlement and installed. The initial generic build attempts failed before account/device setup. Xcode GUI Run later offered to revoke an existing development certificate whose private key was missing; this was cancelled. The signed installed app was launched without revoking the certificate. Because the host intentionally uses the primary Bundle ID to prove the `aud` claim, installing it can replace another installed Moyeoba binary on that device (none was installed before this test).
4. Completed locally: add these environment variables to an unshared, Git-ignored Xcode user scheme without committing their values. The installed app was launched with those values on 2026-09-24:
   - `MOYEBA_S1_SUPABASE_URL`
   - `MOYEBA_S1_SUPABASE_PUBLISHABLE_KEY`
   The values are supplied only to a process launched from the Scheme or `devicectl`; launching from the home screen without them shows `S1 configuration required`. For process-restart verification, relaunch with the same variables and `devicectl --terminate-existing`.
5. On a physical device, run sign-in and record only the boolean diagnostic that issuer, audience, expiry and nonce matched, plus whether optional name/email payloads were present. Never copy the ID token or personal claims into a log or document.
   Completed 2026-09-24: user-provided device screenshot showed `Authenticated session active` after native Apple sign-in and Supabase exchange. The preflight status was visually truncated, but the host code requires all four checks before exchange. Optional payload presence was `name=yes, email=yes`; no values were recorded.
6. Relaunch the app and confirm the first usable provider event is a non-expired session from Keychain. If an expired local session is emitted first, confirm the harness remains in refresh state and never reports authenticated before a non-expired refresh. Disable network and record the resulting provider behavior without claiming A3 offline bootstrap semantics.
   Completed for a non-expired session 2026-09-24: `devicectl --terminate-existing` changed the device process PID from 635 to 837; the user confirmed `Authenticated session active` without repeating Apple sign-in. Expired-session refresh remains unverified on device.
7. Tap logout on the first device, relaunch, and confirm no local session is restored; then sign in again. Where practical, also check that an in-flight refresh cannot restore the signed-out state and that another valid device session remains active.
   Completed for the Gate 0 minimum 2026-09-24: `Logout` immediately changed the UI to `Signed out`; a configured `devicectl --terminate-existing` relaunch changed PID to 838 and the user still saw `Signed out`. Apple re-sign-in then returned to `Authenticated session active` with optional payload presence `name=yes, email=no`. A second session and in-flight refresh race were not reproduced on device; they remain A1 validation work.

Pinned `supabase-swift` can finish an already in-flight refresh after `.local` logout and write that refreshed session to Keychain again. The harness therefore fences late provider events and requests local cleanup again; it does not introduce a custom token format or durable cleanup journal. The physical-device relaunch result above is required before S1 PASS and is not claimed by the local unit test.

S1 meets the Gate 0 pass criterion for native Apple → hosted provider session, protected restore across a fresh process, explicit logout with no restored local session, and re-sign-in on a physical device. This does not prove the optional expired-session or concurrent-refresh stress cases, a second-device session, or Gate 0 team agreement.

The Release test suite was rerun on 2026-09-24 with the existing local dependency checkouts and passed 14/14 tests:

```sh
env CLANG_MODULE_CACHE_PATH=/private/tmp/moyeoba-s1-clang-cache \
  XDG_CACHE_HOME=/private/tmp/moyeoba-s1-xdg-cache \
  swift test --disable-sandbox --skip-update -c release \
  --scratch-path /private/tmp/moyeoba-s1-source-packages
```
