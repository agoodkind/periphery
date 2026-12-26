@testable import TestShared
import XCTest

extension RetentionTest {
    func testRetainsSuperclassInitializerCalledOnSubclass() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass221Parent")) {
                self.assertReferenced(.functionConstructor("init(param:)"))
            }
            assertReferenced(.class("FixtureClass221Child"))
        }
    }
}
