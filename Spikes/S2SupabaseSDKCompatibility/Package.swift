// swift-tools-version: 6.1

import PackageDescription

let package = Package(
  name: "S2SupabaseSDKCompatibility",
  platforms: [
    .iOS(.v18)
  ],
  products: [
    .library(
      name: "S2SupabaseSDKCompatibility",
      targets: ["S2SupabaseSDKCompatibility"]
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
      name: "S2SupabaseSDKCompatibility",
      dependencies: [
        .product(name: "Auth", package: "supabase-swift"),
        .product(name: "Supabase", package: "supabase-swift")
      ],
      swiftSettings: [
        .enableUpcomingFeature("InferIsolatedConformances"),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        .unsafeFlags(["-strict-concurrency=complete"])
      ]
    )
  ],
  swiftLanguageModes: [.v6]
)
