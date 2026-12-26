import Kit
import XCTest

final class FormatterTests: XCTestCase {
    func testDebugFormat() {
        XCTAssertEqual(Formatter().debugFormat(makeSampleValue()), "<42>")
    }

    func testHelpers() {
        XCTAssertEqual(toolHelper() + ignoredButTested(), 10)
    }
}
