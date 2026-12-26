import SourceGraph
@testable import TestShared
import XCTest

extension RetentionTest {
    func testStructImplicitInitializer() {
        analyze(retainPublic: true, retainAssignOnlyProperties: false) {
            assertReferenced(.struct("FixtureStruct13_Codable")) {
                self.assertAssignOnlyProperty(.varInstance("assignOnly"))
            }
            assertReferenced(.struct("FixtureStruct13_NotCodable")) {
                self.assertAssignOnlyProperty(.varInstance("assignOnly"))
                self.assertNotAssignOnlyProperty(.varInstance("used"))
            }
        }

        analyze(retainPublic: true, retainAssignOnlyProperties: true) {
            assertReferenced(.struct("FixtureStruct13_Codable")) {
                self.assertReferenced(.varInstance("assignOnly"))
                self.assertNotAssignOnlyProperty(.varInstance("assignOnly"))
            }
            assertReferenced(.struct("FixtureStruct13_NotCodable")) {
                self.assertReferenced(.varInstance("assignOnly"))
                self.assertNotAssignOnlyProperty(.varInstance("assignOnly"))
                self.assertReferenced(.varInstance("used"))
                self.assertNotAssignOnlyProperty(.varInstance("used"))
            }
        }
    }

    func testSimplePropertyAssignedButNeverRead() {
        analyze(retainPublic: true, retainAssignOnlyProperties: false) {
            assertReferenced(.class("FixtureClass70")) {
                self.assertAssignOnlyProperty(.varInstance("simpleUnreadVar"))
                self.assertAssignOnlyProperty(.varInstance("simpleUnreadShadowedVar"))
                self.assertAssignOnlyProperty(.varInstance("simpleUnreadVarAssignedMultiple"))
                self.assertAssignOnlyProperty(.varStatic("simpleStaticUnreadVar"))

                self.assertReferenced(.varInstance("complexUnreadVar1"))
                self.assertNotAssignOnlyProperty(.varInstance("complexUnreadVar1"))

                self.assertReferenced(.varInstance("complexUnreadVar2"))
                self.assertNotAssignOnlyProperty(.varInstance("complexUnreadVar2"))

                self.assertReferenced(.varInstance("readVar"))
                self.assertNotAssignOnlyProperty(.varInstance("readVar"))

                self.assertReferenced(.varInstance("ignoredSimpleUnreadVar"))
                self.assertNotAssignOnlyProperty(.varInstance("ignoredSimpleUnreadVar"))

                self.assertReferenced(.varInstance("wrappedProperty"))
                self.assertNotAssignOnlyProperty(.varInstance("wrappedProperty"))
            }
        }

        analyze(retainPublic: true, retainAssignOnlyProperties: true) {
            assertReferenced(.class("FixtureClass70")) {
                self.assertReferenced(.varInstance("simpleUnreadVar"))
                self.assertNotAssignOnlyProperty(.varInstance("simpleUnreadVar"))

                self.assertReferenced(.varInstance("simpleUnreadShadowedVar"))
                self.assertNotAssignOnlyProperty(.varInstance("simpleUnreadShadowedVar"))

                self.assertReferenced(.varInstance("simpleUnreadVarAssignedMultiple"))
                self.assertNotAssignOnlyProperty(.varInstance("simpleUnreadVarAssignedMultiple"))

                self.assertReferenced(.varStatic("simpleStaticUnreadVar"))
                self.assertNotAssignOnlyProperty(.varStatic("simpleStaticUnreadVar"))

                self.assertReferenced(.varInstance("complexUnreadVar1"))
                self.assertNotAssignOnlyProperty(.varInstance("complexUnreadVar1"))

                self.assertReferenced(.varInstance("complexUnreadVar2"))
                self.assertNotAssignOnlyProperty(.varInstance("complexUnreadVar2"))

                self.assertReferenced(.varInstance("readVar"))
                self.assertNotAssignOnlyProperty(.varInstance("readVar"))

                self.assertReferenced(.varInstance("ignoredSimpleUnreadVar"))
                self.assertNotAssignOnlyProperty(.varInstance("ignoredSimpleUnreadVar"))

                self.assertReferenced(.varInstance("wrappedProperty"))
                self.assertNotAssignOnlyProperty(.varInstance("wrappedProperty"))
            }
        }
    }

    func testSimpleAssignOnlyPropertyNameConflict() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass131")) {
                self.assertAssignOnlyProperty(.varInstance("someProperty"))
                self.assertReferenced(.varStatic("someProperty"))
            }
        }
    }

    func testInferredTypePropertyAssignedButNeverRead() {
        analyze(
            retainPublic: true,
            retainAssignOnlyProperties: false,
            retainAssignOnlyPropertyTypes: ["CustomType", "Swift.Double"]
        ) {
            assertReferenced(.class("FixtureClass1500")) {
                self.assertAssignOnlyProperty(.varInstance("inferredLiteral"))
                self.assertAssignOnlyProperty(.varInstance("annotatedLiteral"))
                self.assertAssignOnlyProperty(.varInstance("inferredConstructor"))
                self.assertAssignOnlyProperty(.varStatic("inferredStatic"))
                self.assertAssignOnlyProperty(.varInstance("annotatedLazy"))
                self.assertAssignOnlyProperty(.varInstance("inferredLazy"))
                self.assertNotReferenced(.varInstance("inferredComputed"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredComputed"))

                self.assertReferenced(.varInstance("inferredRead"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredRead"))

                self.assertNotAssignOnlyProperty(.varInstance("inferredObserved"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredWillSet"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredWrapped"))

                self.assertReferenced(.varInstance("inferredRetainedCustom"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredRetainedCustom"))
                self.assertReferenced(.varInstance("inferredRetainedQualified"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredRetainedQualified"))

                #if canImport(Combine)
                    self.assertReferenced(.varInstance("inferredAnyCancellable"))
                    self.assertNotAssignOnlyProperty(.varInstance("inferredAnyCancellable"))
                    self.assertReferenced(.varInstance("inferredAnyCancellableSet"))
                    self.assertNotAssignOnlyProperty(.varInstance("inferredAnyCancellableSet"))
                #endif
            }
        }

        analyze(retainPublic: true, retainAssignOnlyProperties: true) {
            assertReferenced(.class("FixtureClass1500")) {
                self.assertReferenced(.varInstance("inferredLiteral"))
                self.assertNotAssignOnlyProperty(.varInstance("inferredLiteral"))
            }
        }
    }

    func testAssignOnlyPropertyReadInPropertyObserver() {
        analyze(retainPublic: true, retainAssignOnlyProperties: false) {
            assertReferenced(.class("FixtureClass1700")) {
                self.assertReferenced(.varInstance("isHydrating"))
                self.assertNotAssignOnlyProperty(.varInstance("isHydrating"))
                self.assertReferenced(.varInstance("isLoading"))
                self.assertNotAssignOnlyProperty(.varInstance("isLoading"))
                self.assertAssignOnlyProperty(.varInstance("neverRead"))
            }
        }
    }

    func testRetainsAssignOnlyPropertyTypes() {
        analyze(
            retainPublic: true,
            retainAssignOnlyProperties: false,
            retainAssignOnlyPropertyTypes: ["CustomType", "(CustomType, String)", "Swift.Double"]
        ) {
            assertReferenced(.class("FixtureClass123")) {
                self.assertReferenced(.varInstance("retainedSimpleProperty"))
                self.assertNotAssignOnlyProperty(.varInstance("retainedSimpleProperty"))

                self.assertReferenced(.varInstance("retainedSimplePropertyImplicitUnwrap"))
                self.assertNotAssignOnlyProperty(.varInstance("retainedSimplePropertyImplicitUnwrap"))

                self.assertReferenced(.varInstance("retainedModulePrefixedProperty"))
                self.assertNotAssignOnlyProperty(.varInstance("retainedModulePrefixedProperty"))

                self.assertReferenced(.varInstance("retainedTupleProperty"))
                self.assertNotAssignOnlyProperty(.varInstance("retainedTupleProperty"))

                self.assertReferenced(.varInstance("retainedDestructuredPropertyA"))
                self.assertNotAssignOnlyProperty(.varInstance("retainedDestructuredPropertyA"))

                self.assertReferenced(.varInstance("retainedMultipleBindingPropertyA"))
                self.assertNotAssignOnlyProperty(.varInstance("retainedMultipleBindingPropertyA"))

                #if canImport(Combine)
                    self.assertReferenced(.varInstance("retainedAnyCancellable"))
                #endif

                self.assertAssignOnlyProperty(.varInstance("notRetainedSimpleProperty"))
                self.assertAssignOnlyProperty(.varInstance("notRetainedModulePrefixedProperty"))
                self.assertAssignOnlyProperty(.varInstance("notRetainedTupleProperty"))
                self.assertAssignOnlyProperty(.varInstance("notRetainedDestructuredPropertyB"))
                self.assertAssignOnlyProperty(.varInstance("notRetainedMultipleBindingPropertyB"))
            }
        }
    }

    func testLetPropertyMutatedThroughSubscriptIsNotAssignOnly() {
        analyze(retainPublic: true, retainAssignOnlyProperties: false) {
            let globalLetCache = DeclarationDescription(kind: .varGlobal, name: "fixtureGlobalLetCache1800", line: nil)
            assertReferenced(globalLetCache)
            assertNotAssignOnlyProperty(globalLetCache)

            assertReferenced(.class("FixtureClass1800")) {
                for property in ["instanceLetCache", "initAssignedLetCache", "existentialLetCache", "nonmutatingLetBox", "memberLetCache", "tupleLetCacheA", "tupleLetCacheB", "varCache", "memberVarCache", "weakCache"] {
                    self.assertReferenced(.varInstance(property))
                    self.assertNotAssignOnlyProperty(.varInstance(property))
                }
                self.assertReferenced(.varStatic("staticLetCache"))
                self.assertNotAssignOnlyProperty(.varStatic("staticLetCache"))

                self.assertAssignOnlyProperty(.varInstance("unreadInitAssignedLet"))
                self.assertAssignOnlyProperty(.varInstance("unreadReassignedVarCache"))
            }
        }
    }
}
