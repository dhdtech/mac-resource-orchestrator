#if canImport(XCTest)
import XCTest
@testable import OrchestratorCore

final class PlaceholderTests: XCTestCase {
    func testPlaceholder() { XCTAssertEqual(OrchestratorVersion.current, "0.1.0") }
}
#else
import Testing
@testable import OrchestratorCore

@Test func placeholder() {
    #expect(OrchestratorVersion.current == "0.1.0")
}
#endif
