// swift-tools-version: 6.3

import PackageDescription

let approachableConcurrencySettings: [SwiftSetting] = [
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
  name: "SchedulingEngine",
  platforms: [
    .iOS(.v18),
    .macOS(.v13),
  ],
  products: [
    .library(
      name: "SchedulingEngine",
      targets: ["SchedulingEngine"]
    ),
  ],
  targets: [
    .target(
      name: "SchedulingEngine",
      swiftSettings: approachableConcurrencySettings
    ),
    .testTarget(
      name: "SchedulingEngineTests",
      dependencies: ["SchedulingEngine"],
      swiftSettings: approachableConcurrencySettings
    ),
  ],
  swiftLanguageModes: [.v6]
)
