// swift-tools-version: 6.3

import PackageDescription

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
    .target(name: "SchedulingEngine"),
    .testTarget(
      name: "SchedulingEngineTests",
      dependencies: ["SchedulingEngine"]
    ),
  ],
  swiftLanguageModes: [.v6]
)
