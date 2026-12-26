import Extensions
import XCTest

final class StringEditDistanceTest: XCTestCase {
    func testEditDistance() {
        XCTAssertEqual("".editDistance(to: ""), 0)
        XCTAssertEqual("".editDistance(to: "abc"), 3)
        XCTAssertEqual("abc".editDistance(to: ""), 3)
        XCTAssertEqual("strict".editDistance(to: "strict"), 0)
        XCTAssertEqual("retain_pubic".editDistance(to: "retain_public"), 1)
        XCTAssertEqual("kitten".editDistance(to: "sitting"), 3)
        XCTAssertEqual("Strict".editDistance(to: "strict"), 1)
        XCTAssertEqual("ab".editDistance(to: "ba"), 2)
    }
}
