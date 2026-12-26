@testable import TestShared
import XCTest

extension RetentionTest {
    func testRetainsSoleClassInitializer() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClassSoleInitializer")) {
                self.assertReferenced(.functionConstructor("init(value:)"))
            }
            assertReferenced(.class("FixtureClassSecondInitializer")) {
                self.assertNotReferenced(.functionConstructor("init(value:)"))
                self.assertNotReferenced(.functionConstructor("init(other:)"))
            }
            assertReferenced(.struct("FixtureStructSoleInitializer")) {
                self.assertNotReferenced(.functionConstructor("init(value:)"))
            }
            assertReferenced(.class("FixtureClassSoleInitializerObserved")) {
                self.assertReferenced(.functionConstructor("init(value:)"))
            }
        }
    }

    func testDoesNotRetainSoleClassInitializerThatCanBeRemoved() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClassSoleInitializerDefaults")) {
                self.assertNotReferenced(.functionConstructor("init(value:)"))
            }
            assertReferenced(.class("FixtureClassSoleConvenienceInitializer")) {
                self.assertNotReferenced(.functionConstructor("init(other:)"))
            }
        }
    }

    #if os(macOS)
        func testRetainsSoleInitializerOfMacroModelClass() {
            analyze(retainPublic: true) {
                assertReferenced(.enum("FixtureMacroModelSchema")) {
                    self.assertReferenced(.class("FixtureMacroModelSoleInitializer")) {
                        self.assertReferenced(.functionConstructor("init(text:)"))
                    }
                    self.assertReferenced(.class("FixtureMacroModelSecondInitializer")) {
                        self.assertNotReferenced(.functionConstructor("init(text:)"))
                        self.assertNotReferenced(.functionConstructor("init(other:)"))
                    }
                }
            }
        }
    #endif
}
