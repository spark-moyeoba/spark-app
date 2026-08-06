import Foundation
import XCTest

final class MoyeobaTests: XCTestCase {
  func testRunsInsideExpectedAppHost() {
    XCTAssertEqual(
      Bundle.main.bundleIdentifier,
      "io.github.spark-moyeoba.moyeoba"
    )
  }
}
