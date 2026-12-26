import SourceGraph
import SystemPackage
@testable import TestShared
import XCTest

extension RetentionTest {
    func testOutskirtsIgnoreComments() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureOutskirtsIgnoredClass"))
            assertReferenced(.class("FixtureOutskirtsParametersClass")) {
                self.assertReferenced(.functionMethodInstance("someFunc(a:b:)")) {
                    self.assertReferenced(.varParameter("b"))
                }
            }
        }
    }

    func testOutskirtsIgnoreAllComment() {
        analyze(retainPublic: false) {
            assertReferenced(.class("FixtureOutskirtsIgnoredAllClass")) {
                self.assertReferenced(.functionMethodInstance("unusedMethod()"))
            }
        }
    }

    func testIgnoreComments() {
        // ensure this external module is explicitly indexed so we can tell if it is unused
        let additionalFilesToIndex = [
            FixturesProjectPath.appending("Sources/UnusedModuleFixtures/UnusedModuleDeclaration.swift"),
        ]

        analyze(retainPublic: true, additionalFilesToIndex: additionalFilesToIndex) {
            assertReferenced(.module("UnusedModuleFixtures"))
            assertReferenced(.class("Fixture113")) {
                self.assertReferenced(.functionMethodInstance("someFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("Fixture114")) {
                self.assertReferenced(.functionMethodInstance("referencedFunc()"))
                self.assertReferenced(.functionMethodInstance("someFunc(a:b:c:)")) {
                    self.assertReferenced(.varParameter("b"))
                    self.assertReferenced(.varParameter("c"))
                }
                self.assertReferenced(.functionMethodInstance("protocolFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.protocol("Fixture114Protocol")) {
                self.assertReferenced(.functionMethodInstance("protocolFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("FixtureClass116")) {
                self.assertReferenced(.functionMethodInstance("someFunc()"))
                self.assertReferenced(.varInstance("simpleProperty"))
                self.assertReferenced(.varInstance("tuplePropertyA"))
                self.assertReferenced(.varInstance("tuplePropertyB"))
                self.assertReferenced(.varInstance("multiBindingPropertyA"))
                self.assertReferenced(.varInstance("multiBindingPropertyB"))
                self.assertReferenced(.varInstance("assignOnlyProperty"))
                self.assertReferenced(.varInstance("commentWithTrailingDescription"))
                self.assertNotAssignOnlyProperty(.varInstance("assignOnlyProperty"))
            }
            assertReferenced(.class("FixtureClass212")) {
                self.assertReferenced(.functionMethodInstance("protocolFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("FixtureClass213")) {
                self.assertReferenced(.functionMethodInstance("someFunc(a:b:c:)")) {
                    self.assertReferenced(.varParameter("b"))
                    self.assertReferenced(.varParameter("c"))
                }
            }
            assertReferenced(.class("Fixture205"))
            assertReferenced(.protocol("Fixture205Protocol"))
            assertNotRedundantProtocol("Fixture205Protocol")

            // Inline ignore comments on properties (issue #941)
            assertReferenced(.class("Fixture310Class")) {
                self.assertReferenced(.varInstance("simplePropertyInlineIgnored"))
                self.assertReferenced(.varInstance("computedPropertyInlineIgnored"))
                self.assertReferenced(.varInstance("computedPropertyWithOpenBraceIgnore"))
            }
            assertReferenced(.protocol("Fixture311Protocol")) {
                self.assertReferenced(.varInstance("protocolPropertyInlineIgnored"))
            }
        }

        // inline comment command tests
        analyze(retainPublic: false) {
            assertReferenced(.class("Fixture300Class"))
            assertReferenced(.class("Fixture301Class"))

            assertReferenced(.protocol("Fixture302Protocol"))
            assertNotRedundantProtocol("Fixture302Protocol")
            assertReferenced(.protocol("Fixture303Protocol"))
            assertNotRedundantProtocol("Fixture303Protocol")

            assertReferenced(.struct("Fixture304Struct"))
            assertReferenced(.struct("Fixture305Struct"))

            assertReferenced(.extensionProtocol("Fixture306Protocol"))
            assertNotRedundantProtocol("Fixture306Protocol")

            assertReferenced(.enum("Fixture307Enum"))

            assertReferenced(.class("Fixture308Class")) {
                self.assertReferenced(.functionMethodInstance("someFunc()"))
                self.assertReferenced(.functionConstructor("init(string:)"))
            }
        }
    }

    /// Issue #9: an ignore comment trailing the opening brace of an extension or type must cover all its members,
    /// including subscripts and other declarations without a simple name, and must not leak to other extensions.
    func testIgnoreCommentOnFirstLineOfExtension() {
        analyze(retainPublic: false) {
            assertReferenced(.extensionStruct("String")) {
                self.assertReferenced(.functionSubscript("subscript(_:)"))
                self.assertReferenced(.functionConstructor("init(fixtureIssue9Value:)"))
                self.assertReferenced(.varInstance("fixtureIssue9Computed"))
                self.assertReferenced(.functionOperatorInfix("-(_:_:)"))
                self.assertReferenced(.functionMethodInstance("fixtureIssue9Func()"))
            }
            assertReferenced(.extensionStruct("Int")) {
                self.assertReferenced(.functionSubscript("subscript(fixtureIssue9Offset:)"))
                self.assertReferenced(.functionMethodInstance("fixtureIssue9IntFunc()"))
            }
            assertReferenced(.struct("FixtureIssue9Struct")) {
                self.assertReferenced(.functionSubscript("subscript(_:)"))
                self.assertReferenced(.functionMethodInstance("fixtureIssue9StructFunc()"))
            }
            assertReferenced(.class("FixtureIssue9Class")) {
                self.assertReferenced(.functionDestructor("deinit"))
                self.assertReferenced(.functionSubscript("subscript(_:)"))
            }
            assertReferenced(.extensionStruct("Array")) {
                self.assertReferenced(.functionSubscript("subscript(fixtureIssue9Safe:)"))
            }
            assertReferenced(.extensionStruct("Set")) {
                self.assertReferenced(.functionSubscript("subscript(fixtureIssue9Member:)"))
            }
            assertReferenced(.extensionStruct("Substring")) {
                self.assertReferenced(.functionSubscript("subscript(_:)"))
            }
            assertReferenced(.extensionStruct("Double")) {
                self.assertNotReferenced(.functionSubscript("subscript(fixtureIssue9Control:)"))
                self.assertNotReferenced(.functionMethodInstance("fixtureIssue9ControlFunc()"))
            }
        }
    }

    func testIgnoreAllComment() {
        analyze(retainPublic: false) {
            assertReferenced(.class("Fixture115")) {
                self.assertReferenced(.functionMethodInstance("someFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("Fixture116"))

            assertNotSuperfluousIgnoreCommand(.class("Fixture115"))
            assertNotSuperfluousIgnoreCommand(.class("Fixture116"))
        }
    }

    func testCommentCommandOverride() {
        analyze(retainPublic: true) {
            // Test relative path override (gets converted to absolute)
            assertOverrides(.class("FixtureClass136"), [
                .location(FilePath.current.pushing("some/other/file.swift"), 12, 34),
                .kind("banana"),
            ])
            // Test absolute path override (stays absolute)
            assertOverrides(.class("FixtureClass137"), [
                .location("/absolute/path/file.swift", 56, 78),
            ])
        }
    }

    func testSuperfluousIgnoreCommand() {
        analyze(retainPublic: true) {
            // These have ignore commands but are actually used, so the ignore is superfluous
            assertSuperfluousIgnoreCommand(.functionFree("superfluouslyIgnoredFunc()"))
            assertSuperfluousIgnoreCommand(.class("SuperfluouslyIgnoredClass"))

            // These have ignore commands and are NOT used, so the ignore is needed
            assertNotSuperfluousIgnoreCommand(.functionFree("correctlyIgnoredFunc()"))
            assertNotSuperfluousIgnoreCommand(.class("CorrectlyIgnoredClass"))

            // The callers should be referenced normally
            assertReferenced(.functionFree("callerOfSuperfluouslyIgnoredFunc()"))
            assertReferenced(.functionFree("useSuperfluouslyIgnoredClass()"))

            // Test ignored declarations within non-ignored parent
            assertReferenced(.class("NonIgnoredParentClass")) {
                // This method is ignored but used by callerMethod - superfluous
                self.assertSuperfluousIgnoreCommand(.functionMethodInstance("superfluouslyIgnoredMethod()"))
                // This method is ignored and not used - correctly ignored
                self.assertNotSuperfluousIgnoreCommand(.functionMethodInstance("correctlyIgnoredMethod()"))
                // The caller method should be referenced normally
                self.assertReferenced(.functionMethodInstance("callerMethod()"))
            }

            // Test deeply nested declarations within ignored hierarchy.
            // Internal references between members of an ignored class should NOT
            // make those members appear superfluously ignored.
            assertNotSuperfluousIgnoreCommand(.class("DeeplyNestedIgnoredClass"))
            assertNotSuperfluousIgnoreCommand(.functionMethodInstance("methodA()"))
            assertNotSuperfluousIgnoreCommand(.functionMethodInstance("methodB()"))
            assertNotSuperfluousIgnoreCommand(.functionMethodInstance("methodC()"))

            // Assign-only properties with ignore comments are NOT superfluous
            assertReferenced(.struct("AssignOnlyIgnoreStruct")) {
                self.assertNotSuperfluousIgnoreCommand(.varInstance("assignOnlyIgnored"))
                self.assertReferenced(.varInstance("usedProperty"))
            }

            // Test superfluous ignore for parameters
            assertReferenced(.class("ParameterIgnoreClass")) {
                self.assertReferenced(.functionMethodInstance("superfluousParamIgnore(usedParam:)")) {
                    // Parameter is ignored but actually used - superfluous
                    self.assertSuperfluousIgnoreCommand(.varParameter("usedParam"))
                }
                self.assertReferenced(.functionMethodInstance("correctParamIgnore(unusedParam:)")) {
                    // Parameter is ignored and not used - correctly ignored
                    self.assertNotSuperfluousIgnoreCommand(.varParameter("unusedParam"))
                }
            }
        }

        analyze(retainPublic: true, superfluousIgnoreComments: false) {
            // Superfluous ignore warnings should be suppressed when disabled.
            assertNotSuperfluousIgnoreCommand(.functionFree("superfluouslyIgnoredFunc()"))
            assertNotSuperfluousIgnoreCommand(.class("SuperfluouslyIgnoredClass"))
        }
    }

    func testSuperfluousIgnoreCommandOnProtocolMember() {
        analyze(retainPublic: true) {
            // Protocol member with ignore that only has related references (from conformances
            // and default implementations) - the ignore is NOT superfluous.
            assertReferenced(.protocol("CorrectlyIgnoredProtocol")) {
                self.assertNotSuperfluousIgnoreCommand(.varInstance("ignoredProperty"))
            }

            // Protocol member with ignore that has normal references (actually used) -
            // the ignore IS superfluous.
            assertReferenced(.protocol("SuperfluouslyIgnoredProtocol")) {
                self.assertSuperfluousIgnoreCommand(.varInstance("superfluousProperty"))
            }
        }
    }

    func testIgnoreCommentSuppressingRedundantProtocolIsNotSuperfluous() {
        analyze(retainPublic: true) {
            assertNotSuperfluousIgnoreCommand(.protocol("FixtureIgnoredRedundantProtocol"))
            assertNotSuperfluousIgnoreCommand(.protocol("FixtureIgnoredRedundantProtocolWithMember"))
            assertNotRedundantProtocol("FixtureIgnoredRedundantProtocol")
            assertNotRedundantProtocol("FixtureIgnoredRedundantProtocolWithMember")
            // Control: the same protocol without an ignore comment is reported as redundant.
            assertRedundantProtocol("FixtureNotIgnoredRedundantProtocol", implementedBy: .class("FixtureIgnoredRedundantProtocolConformer"))
            // Control: an ignored protocol used as an existential type suppresses nothing.
            assertSuperfluousIgnoreCommand(.protocol("FixtureIgnoredExistentialProtocol"))
        }
    }

    func testIgnoreCommentTrailingEnumCase() {
        analyze(retainPublic: true) {
            assertReferenced(.enum("FixtureTrailingIgnoreEnum")) {
                self.assertReferenced(.enumelement("used"))
                self.assertReferenced(.enumelement("trailingIgnored"))
                self.assertNotReferenced(.enumelement("trailingControl"))
                self.assertReferenced(.enumelement("multiIgnoredA"))
                self.assertReferenced(.enumelement("multiIgnoredB"))
                self.assertNotReferenced(.enumelement("multiControl"))
            }
        }
    }
}
