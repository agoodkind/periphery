import SystemPackage
@testable import TestShared
import XCTest

#if os(macOS)
    final class LinkageRetentionTest: FixtureSourceGraphTestCase {
        func testRetainsCdeclFunction() {
            analyze {
                assertReferenced(.functionFree("exportedWithCdecl()"))
                assertNotReferenced(.functionFree("plainAfterCdecl()"))
            }
        }

        func testRetainsParametersOfCdeclFunction() {
            analyze(retainPublic: true) {
                assertReferenced(.functionFree("exportedWithCdeclParameters(_:_:)")) {
                    self.assertUsedParameter("first")
                    // C callers pass every argument, so the signature cannot drop an unused parameter.
                    self.assertReferenced(.varParameter("unusedSecond"))
                }
                // Control: a function without a linkage attribute still reports its unused parameters.
                assertReferenced(.functionFree("plainWithUnusedParameter(_:)")) {
                    self.assertNotReferenced(.varParameter("value"))
                }
            }
        }

        #if compiler(>=6.3)
            func testRetainsCFunction() {
                analyze {
                    assertReferenced(.functionFree("exportedWithC()"))
                    assertReferenced(.functionFree("exportedWithNamedC()"))
                    assertNotReferenced(.functionFree("plainAfterC()"))
                }
            }
        #endif

        func testRetainsSilgenNameDefinition() {
            analyze {
                assertReferenced(.functionFree("definedWithSilgenName()"))
                assertNotReferenced(.functionFree("plainAfterSilgenName()"))
            }
        }

        #if compiler(>=6.3)
            func testRetainsUsedGlobal() {
                analyze {
                    assertReferenced(.globalVar("keptGlobal"))
                    assertReferenced(.functionFree("keptFunction()"))
                    assertNotReferenced(.globalVar("plainGlobalAfterUsed"))
                }
            }
        #endif

        #if compiler(>=6.3)
            func testRetainsSectionGlobal() {
                analyze {
                    assertReferenced(.globalVar("sectionOnly"))
                    assertReferenced(.globalVar("sectionAndUsed"))
                    assertNotReferenced(.globalVar("plainGlobalAfterSection"))
                }
            }
        #endif

        func testReportsBodylessSilgenNameDeclaration() {
            analyze {
                assertNotReferenced(.functionFree("importedUnusedWithSilgenName(_:_:)"))
            }
        }

        func testRetainsParametersOfBodylessDeclarations() {
            analyze {
                assertReferenced(.functionFree("importedWithSilgenName(_:_:)")) {
                    self.assertUsedParameter("first")
                    self.assertUsedParameter("second")
                }
                assertReferenced(.functionFree("importedWithExtern(_:)")) {
                    self.assertUsedParameter("value")
                }
                // Control: a function with a body still reports its unused parameters.
                assertReferenced(.functionFree("definedWithUnusedParameter(_:)")) {
                    self.assertNotReferenced(.varParameter("value"))
                }
            }
        }
    }

    #if compiler(>=6.3)
        private extension DeclarationDescription {
            static func globalVar(_ name: String) -> Self {
                self.init(kind: .varGlobal, name: name, line: nil)
            }
        }
    #endif
#endif
