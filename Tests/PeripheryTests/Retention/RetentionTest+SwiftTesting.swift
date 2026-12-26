import SourceGraph
@testable import TestShared
import XCTest

extension RetentionTest {
    #if canImport(Testing)
        func testRetainsSwiftTestingDeclarations() {
            analyze {
                assertReferenced(.functionFree("swiftTestingFreeFunction()"))

                assertReferenced(.class("SwiftTestingClass")) {
                    self.assertReferenced(.functionMethodInstance("instanceMethod()"))
                    self.assertReferenced(.functionMethodClass("classMethod()"))
                    self.assertReferenced(.functionMethodStatic("staticMethod()"))
                }

                assertReferenced(.struct("SwiftTestingStructWithSuite")) {
                    self.assertReferenced(.functionMethodInstance("instanceMethod()"))
                    self.assertReferenced(.functionMethodStatic("staticMethod()"))
                }

                assertReferenced(.class("SwiftTestingClassWithSuite")) {
                    self.assertReferenced(.functionMethodInstance("instanceMethod()"))
                    self.assertReferenced(.functionMethodClass("classMethod()"))
                    self.assertReferenced(.functionMethodStatic("staticMethod()"))
                }
            }
        }
    #endif
}
