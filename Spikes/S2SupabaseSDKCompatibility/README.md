# P1 Gate 0 S2 — Supabase SDK compatibility proof

This package is an isolated compile proof, not a production authentication implementation.

- `supabase-swift` is pinned to the exact stable version in `Package.swift`.
- The proof target uses Swift 6 mode, the app's iOS 18 minimum target, complete strict concurrency and the approachable-concurrency features used by the app. Its default actor isolation remains `nonisolated`.
- It imports both `Supabase` and `Auth` and explicitly injects the SDK's Keychain-backed `KeychainLocalStorage`.
- The factory accepts only a project URL and publishable client key. A server secret is neither accepted nor stored.

Run the proof with the installed Xcode toolchain:

```sh
xcodebuild \
  -scheme S2SupabaseSDKCompatibility \
  -destination 'generic/platform=iOS' \
  -configuration Release \
  -derivedDataPath /tmp/moyeoba-s2-derived-data-target-settings \
  -clonedSourcePackagesDirPath /tmp/moyeoba-s2-source-packages \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run the command from this directory. The app-equivalent Swift settings belong to the proof target in `Package.swift`; command-line overrides must not be applied globally because that would incorrectly replace the dependency package's own build settings. Record the actual Xcode/Swift version, resolved package revision and result in `docs/P1_GATE_0_DRAFT.md`; do not place real project credentials in this package or its logs.

Verified on 2026-08-27 with Xcode 26.6 (`17F113`), Apple Swift 6.3.3 and the iPhoneOS 26.5 SDK. The generic iOS arm64 Release build completed successfully with resolved `supabase-swift` revision `b118484ae0eb4a6b6ce1b216711d660baf6ec1aa`.
