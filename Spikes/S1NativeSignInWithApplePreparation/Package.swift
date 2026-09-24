// swift-tools-version: 6.1

import PackageDescription

let package = Package(
  name: "S1NativeSignInWithApplePreparation",
  platforms: [
    .iOS(.v18),
    .macOS(.v15)
  ],
  products: [
    .library(
      name: "S1NativeSignInWithApplePreparation",
      targets: ["S1NativeSignInWithApplePreparation"]
    )
  ],
  dependencies: [
    .package(
      url: "https://github.com/supabase/supabase-swift.git",
      exact: "2.54.1"
    )
  ],
  targets: [
    .target(
      name: "S1NativeSignInWithApplePreparation",
      dependencies: [
        .product(name: "Auth", package: "supabase-swift"),
        .product(name: "Supabase", package: "supabase-swift")
      ],
      swiftSettings: [
        .enableUpcomingFeature("InferIsolatedConformances"),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .unsafeFlags(["-strict-concurrency=complete"])
      ]
    ),
    .testTarget(
      name: "S1NativeSignInWithApplePreparationTests",
      dependencies: ["S1NativeSignInWithApplePreparation"],
      swiftSettings: [
        .enableUpcomingFeature("InferIsolatedConformances"),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .unsafeFlags(["-strict-concurrency=complete"])
      ]
    )
  ],
  swiftLanguageModes: [.v6]
)
