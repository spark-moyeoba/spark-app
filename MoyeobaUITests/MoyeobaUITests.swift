import XCTest

final class MoyeobaUITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  @MainActor
  func testLaunch() {
    let app = XCUIApplication()
    app.launch()

    XCTAssertTrue(
      app.wait(for: .runningForeground, timeout: 5)
    )
  }
}
