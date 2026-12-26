import Configuration
import Logger
@testable import PeripheryKit
import SourceGraph
import SystemPackage
@testable import TestShared
import XCTest

final class RetentionTest: FixtureSourceGraphTestCase {
    func testReportExcludeByKind() throws {
        let results = analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClassReportExcludeByKind")) {
                self.assertNotReferenced(.functionMethodInstance("someMethod()"))
                self.assertNotReferenced(.varInstance("someVar"))
            }
        }

        func remainingKinds(_ entries: [ReportExcludeEntry]) throws -> Set<String> {
            let configuration = Configuration()
            configuration.reportExclude = entries
            let filtered = try OutputDeclarationFilter(
                configuration: configuration,
                logger: Logger(quiet: true, verbose: false, colorMode: .never)
            ).filter(results, with: nil)
            return Set(filtered
                .filter { $0.declaration.location.file.path == testFixturePath }
                .map { ResultKind.identifier(of: $0) })
        }

        let path = testFixturePath.string
        let all: Set = ["unused.function.method.instance", "unused.var.instance"]
        XCTAssertEqual(try remainingKinds([]), all)
        XCTAssertEqual(try remainingKinds([.pattern(path)]), [])
        XCTAssertEqual(try remainingKinds([.scoped(path: path, kinds: ["unused.function"])]), ["unused.var.instance"])
        XCTAssertEqual(try remainingKinds([.pattern("\(path):unused.var.instance")]), ["unused.function.method.instance"])
        XCTAssertEqual(try remainingKinds([.scoped(path: "**/Other/*.swift", kinds: ["unused"])]), all)
        XCTAssertEqual(try remainingKinds([.scoped(path: path, kinds: ["assignOnlyProperty"])]), all)
        XCTAssertThrowsError(try remainingKinds([.scoped(path: path, kinds: ["unused.functoin"])]))
    }

    func testNonReferencedClass() {
        analyze {
            assertNotReferenced(.class("FixtureClass1"))
        }
    }

    func testNonReferencedFreeFunction() {
        analyze {
            assertNotReferenced(.functionFree("someFunction()"))
        }
    }

    func testNonReferencedMethod() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass2")) {
                self.assertNotReferenced(.functionMethodInstance("someMethod()"))
            }
        }
    }

    func testNonReferencedProperty() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass3")) {
                self.assertNotReferenced(.varStatic("someStaticVar"))
                self.assertNotReferenced(.varInstance("someVar"))
            }
        }
    }

    func testNonReferencedMethodInClassExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass4")) {
                self.assertNotReferenced(.functionMethodInstance("someMethod()"))
            }
        }
    }

    func testConformingProtocolReferencedByNonReferencedClass() {
        analyze {
            assertNotReferenced(.class("FixtureClass6"))
            assertNotReferenced(.protocol("FixtureProtocol1"))
        }
    }

    func testSelfReferencedClass() {
        analyze {
            assertNotReferenced(.class("FixtureClass8"))
        }
    }

    func testSelfReferencedRecursiveMethod() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass9")) {
                self.assertNotReferenced(.functionMethodInstance("recursive()"))
            }
        }
    }

    func testRetainsSelfReferencedMethodViaReceiver() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass92")) {
                self.assertReferenced(.functionMethodInstance("someFunc()"))
            }
        }
    }

    func testRetainsReferencedMethodViaReceiver() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass113")) {
                self.assertReferenced(.functionMethodStatic("make()"))
            }
        }
    }

    func testSelfReferencedProperty() {
        analyze {
            assertNotReferenced(.class("FixtureClass39"))
        }
    }

    func testRetainsInheritedClass() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass13")) {
                self.assertReferenced(.varInstance("cls"))
            }

            assertReferenced(.class("FixtureClass11"))
            assertReferenced(.class("FixtureClass12"))
        }
    }

    func testCrossReferencedClasses() {
        analyze {
            assertNotReferenced(.class("FixtureClass14"))
            assertNotReferenced(.class("FixtureClass15"))
            assertNotReferenced(.class("FixtureClass16"))
        }
    }

    func testDeeplyNestedClassReferences() {
        analyze {
            assertNotReferenced(.class("FixtureClass17"))
        }
    }

    func testRetainPublicMembers() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass26")) {
                self.assertReferenced(.functionMethodInstance("funcPublic()"))
                self.assertNotReferenced(.functionMethodInstance("funcPrivate()"))
                self.assertNotReferenced(.functionMethodInstance("funcInternal()"))
                self.assertReferenced(.functionMethodInstance("funcOpen()"))
            }
        }
    }

    func testConformanceToExternalProtocolIsRetained() {
        analyze(retainPublic: true) {
            // Retained because it's a method from an external declaration (in this case, Equatable)
            assertReferenced(.class("FixtureClass55")) {
                self.assertReferenced(.functionOperatorInfix("==(_:_:)"))
            }
        }
    }

    func testSimpleRedundantProtocol() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass114"))
            assertReferenced(.protocol("FixtureProtocol114"))
            assertRedundantProtocol("FixtureProtocol114",
                                    implementedBy:
                                    .class("FixtureClass114"),
                                    .class("FixtureClass115"),
                                    .struct("FixtureStruct116"))
        }
    }

    func testRedundantProtocolThatInheritsAnyObject() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass121"))
            assertReferenced(.protocol("FixtureProtocol121"))
            assertRedundantProtocol("FixtureProtocol121", implementedBy: .class("FixtureClass121"))

            assertReferenced(.class("FixtureClass122"))
            assertReferenced(.protocol("FixtureProtocol122"))
            assertRedundantProtocol("FixtureProtocol122", implementedBy: .class("FixtureClass122"))
        }
    }

    func testRedundantProtocolThatInheritsForeignProtocol() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass118"))
            assertReferenced(.protocol("FixtureProtocol118"))
            // Protocols that inherit external protocols cannot be guaranteed to be redundant.
            assertNotRedundantProtocol("FixtureProtocol118")
        }
    }

    func testRedundantProtocolThatInheritsOtherProtocols() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass134"))

            assertReferenced(.protocol("FixtureProtocol128"))
            assertRedundantProtocol(
                "FixtureProtocol128",
                implementedBy: .class("FixtureClass134"),
                inherits: .protocol("FixtureProtocol128_Inherited")
            )
        }
    }

    func testProtocolUsedAsExistentialType() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass119"))
            assertReferenced(.protocol("FixtureProtocol119")) {
                self.assertNotReferenced(.functionMethodInstance("protocolFunc()"))
            }
            // Protocol is not redundant even though none of its members are called as it's used an existential type.
            assertNotRedundantProtocol("FixtureProtocol119")
        }
    }

    func testProtocolVarReferencedByProtocolMethodInSameClassIsRedundant() {
        // Despite the conforming class depending internally upon the protocol methods, the protocol
        // itself is unused. In a real situation the protocol could be removed and the conforming
        // class refactored.
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass51")) {
                self.assertReferenced(.functionMethodInstance("publicMethod()"))
                self.assertReferenced(.functionMethodInstance("protocolMethod()"))
                self.assertReferenced(.varInstance("protocolVar"))
            }
            assertReferenced(.protocol("FixtureProtocol51"))
            assertRedundantProtocol("FixtureProtocol51", implementedBy: .class("FixtureClass51"))
        }
    }

    func testProtocolMethodCalledIndirectlyByProtocolIsRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass52")) {
                self.assertReferenced(.functionMethodInstance("protocolMethod()"))
            }
            assertReferenced(.protocol("FixtureProtocol52"))
        }
    }

    func testDoesNotRetainProtocolMethodInSubclassWithDefaultImplementation() {
        // Protocol witness tables are only associated with the conforming class, and do not
        // descent to subclasses. Therefore, a protocol method that's only implemented in a subclass
        // and not the parent conforming class is actually unused.
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol83")) {
                self.assertReferenced(.functionMethodInstance("protocolMethod()"))
            }

            assertReferenced(.extensionProtocol("FixtureProtocol83")) {
                self.assertReferenced(.functionMethodInstance("protocolMethod()"))
            }

            assertReferenced(.class("FixtureClass84")) {
                self.assertNotReferenced(.functionMethodInstance("protocolMethod()"))
            }
        }
    }

    func testRetainsProtocolExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureProtocol81"))
        }
    }

    func testUnusedProtocolWithExtension() {
        analyze(retainPublic: true) {
            assertNotReferenced(.protocol("FixtureProtocol82"))
            assertNotReferenced(.extensionProtocol("FixtureProtocol82"))
        }
    }

    func testProtocolRequirementImplementedInConformanceExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1100")) {
                self.assertReferenced(.functionMethodInstance("calledRequirement()"))
                self.assertNotReferenced(.functionMethodInstance("uncalledRequirement()"))
            }
            assertReferenced(.class("FixtureClass1100"))
            assertReferenced(.class("FixtureClass1100")) {
                self.assertReferenced(.functionMethodInstance("calledRequirement()"))
                self.assertNotReferenced(.functionMethodInstance("uncalledRequirement()"))
            }
        }
    }

    func testProtocolRequirementImplementedInSeparateExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1101")) {
                self.assertReferenced(.functionMethodInstance("calledRequirement()"))
                self.assertNotReferenced(.functionMethodInstance("uncalledRequirement()"))
            }
            assertReferenced(.struct("FixtureStruct1101")) {
                self.assertReferenced(.functionMethodInstance("calledRequirement()"))
                self.assertNotReferenced(.functionMethodInstance("uncalledRequirement()"))
            }
        }
    }

    func testProtocolRequirementImplementedInExtensionOfUsedProtocolNeverCalled() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1102")) {
                self.assertNotReferenced(.varInstance("requiredValue"))
                self.assertNotReferenced(.functionMethodInstance("requiredMethod()"))
            }
            assertReferenced(.struct("FixtureStruct1102")) {
                self.assertNotReferenced(.varInstance("requiredValue"))
                self.assertNotReferenced(.functionMethodInstance("requiredMethod()"))
            }
        }
    }

    func testProtocolWithDefaultImplementationAndExtensionMember() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1103")) {
                self.assertNotReferenced(.functionMethodInstance("withDefault()"))
                self.assertNotReferenced(.functionMethodInstance("withoutDefault()"))
            }
            assertReferenced(.struct("FixtureStruct1103")) {
                self.assertNotReferenced(.functionMethodInstance("withDefault()"))
                self.assertNotReferenced(.functionMethodInstance("withoutDefault()"))
            }
        }
    }

    func testProtocolRequirementImplementedBySuperclassExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1104")) {
                self.assertNotReferenced(.functionMethodInstance("requiredMethod()"))
            }
            assertReferenced(.class("FixtureClass1104Base")) {
                self.assertNotReferenced(.functionMethodInstance("requiredMethod()"))
            }
        }
    }

    func testExternalProtocolMembersImplementedInExtensions() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct1110")) {
                self.assertReferenced(.varInstance("description"))
                self.assertReferenced(.functionOperatorInfix("<(_:_:)"))
                self.assertReferenced(.functionMethodInstance("hash(into:)"))
            }
            assertReferenced(.class("FixtureClass1110")) {
                self.assertReferenced(.functionMethodInstance("copy(with:)"))
                self.assertReferenced(.varStatic("supportsSecureCoding"))
                self.assertReferenced(.functionMethodInstance("encode(with:)"))
                self.assertReferenced(.functionConstructor("init(coder:)"))
            }
        }
    }

    func testLocalProtocolInitSubscriptStaticAssociatedTypeInExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1111")) {
                self.assertReferenced(.functionConstructor("init(value:)"))
                self.assertReferenced(.functionMethodStatic("make()"))
                self.assertReferenced(.varStatic("defaultValue"))
                self.assertNotReferenced(.functionSubscript("subscript(_:)"))
                self.assertNotReferenced(.functionMethodInstance("produce()"))
                self.assertNotReferenced(.associatedtype("Output"))
            }
            assertReferenced(.struct("FixtureStruct1111")) {
                self.assertReferenced(.functionMethodStatic("make()"))
                self.assertReferenced(.varStatic("defaultValue"))
                self.assertNotReferenced(.functionSubscript("subscript(_:)"))
                self.assertNotReferenced(.functionMethodInstance("produce()"))
            }
        }
    }

    func testConditionalConformanceMembersInExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct1112")) {
                self.assertReferenced(.functionMethodInstance("conditionalRequirement()"))
            }
            assertReferenced(.struct("FixtureStruct1113")) {
                self.assertReferenced(.functionMethodInstance("baseRequirement()"))
                self.assertReferenced(.functionMethodInstance("derivedRequirement()"))
            }
        }
    }

    #if os(macOS)
        func testObjcOptionalProtocolMembersInExtension() {
            analyze(retainPublic: true) {
                assertReferenced(.class("FixtureClass1114")) {
                    self.assertReferenced(.functionMethodInstance("optionalRequirement()"))
                    self.assertReferenced(.functionMethodInstance("requiredRequirement()"))
                }
            }
        }
    #endif

    func testRetainsProtocolMethodImplementedInExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass80")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
                self.assertReferenced(.functionMethodInstance("protocolMethodWithUnusedDefault()"))
            }
            assertReferenced(.protocol("FixtureProtocol80")) {
                self.assertReferenced(.functionMethodInstance("protocolMethod()"))
                self.assertReferenced(.functionMethodInstance("protocolMethodWithUnusedDefault()"))
            }
            assertReferenced(.extensionProtocol("FixtureProtocol80")) {
                // The protocol extension contains a default implementation but it's unused because
                // the class also implements the function. Regardless, it needs to be retained.
                self.assertReferenced(.functionMethodInstance("protocolMethodWithUnusedDefault()"))
            }
        }
    }

    func testRetainsNonProtocolMethodDefinedInProtocolExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass66")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
            assertReferenced(.protocol("FixtureProtocol66")) {
                // Even though the protocol is retained because of the use of method declared
                // within the extension, the protocol method itself is not used.
                self.assertNotReferenced(.functionMethodInstance("protocolMethod()"))
            }
            assertReferenced(.extensionProtocol("FixtureProtocol66")) {
                self.assertReferenced(.functionMethodInstance("nonProtocolMethod()"))
            }
        }
    }

    func testDoesNotRetainUnusedProtocolMethodWithDefaultImplementation() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol84")) {
                self.assertReferenced(.functionMethodInstance("usedMethod()"))
                self.assertNotReferenced(.functionMethodInstance("unusedMethod()"))
            }
            assertReferenced(.extensionProtocol("FixtureProtocol84")) {
                self.assertReferenced(.functionMethodInstance("usedMethod()"))
                self.assertNotReferenced(.functionMethodInstance("unusedMethod()"))
            }
        }
    }

    func testRetainedProtocolDoesNotRetainUnusedClass() {
        analyze(retainPublic: true) {
            assertNotReferenced(.class("FixtureClass57"))
            assertReferenced(.protocol("FixtureProtocol57"))
        }
    }

    func testRetainedProtocolDoesNotRetainImplementationInUnusedClass() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol200")) {
                self.assertReferenced(.functionMethodInstance("protocolFunc()"))
            }
            assertNotReferenced(.class("FixtureClass200"))
            assertNotReferenced(.class("FixtureClass201"))
        }
    }

    func testRetainOverridingMethod() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass67")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
            assertReferenced(.class("FixtureClass68")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
        }
    }

    func testUnusedOverriddenMethod() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass81Base")) {
                self.assertNotReferenced(.functionMethodInstance("someMethod()"))
            }
            assertReferenced(.class("FixtureClass81Sub")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
        }
    }

    func testOverriddenMethodRetainedBySuper() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass82Base")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
            assertReferenced(.class("FixtureClass82Sub")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
        }
    }

    func testEnumCases() {
        let enumTypes = ["String", "Character", "Int", "Float", "Double", "RawRepresentable"]
        analyze(retainPublic: true) {
            assertReferenced(.enum("Fixture28Enum_Bare")) {
                self.assertReferenced(.enumelement("used"))
                self.assertNotReferenced(.enumelement("unused"))
            }

            for enumType in enumTypes {
                let enumName = "Fixture28Enum_\(enumType)"

                assertReferenced(.enum(enumName)) {
                    self.assertReferenced(.enumelement("used"))
                    self.assertReferenced(.enumelement("unused"))
                }
            }
        }
    }

    func testRetainsPublicEnumCases() {
        analyze(retainPublic: true) {
            assertReferenced(.enum("FixtureEnum179")) {
                self.assertReferenced(.enumelement("someCase"))
            }
        }
    }

    func testRetainsDestructor() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass40")) {
                self.assertReferenced(.functionDestructor("deinit"))
            }
        }
    }

    func testRetainsDeclarationsUnavailableOnPlatform() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass223")) {
                self.assertReferenced(.functionMethodInstance("unavailableOnIOS()"))
                self.assertReferenced(.functionMethodInstance("unavailableOnMacOS()"))
                self.assertReferenced(.functionMethodInstance("unavailableOnTvOS()"))
                self.assertNotReferenced(.functionMethodInstance("introducedOnMacOS()"))
                self.assertNotReferenced(.functionMethodInstance("unusedMethod()"))
            }
            assertReferenced(.class("FixtureClass224")) {
                self.assertReferenced(.functionMethodInstance("someMethod()"))
            }
        }
    }

    func testRetainsDeclarationsReferencedInPlatformConditionalBlocks() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass225")) {
                self.assertReferenced(.functionMethodInstance("onlyUsedOnIOS()"))
                self.assertReferenced(.varInstance("onlyUsedOnIOSProperty"))
                self.assertReferenced(.functionMethodInstance("onlyUsedOnWindows()"))
                self.assertNotReferenced(.functionMethodInstance("onlyUsedUnderCustomFlag()"))
                self.assertNotReferenced(.functionMethodInstance("unusedMethod()"))
            }
        }
    }

    func testDoesNotRetainDeclarationsOnlyNamedInPlatformConditionalBlocks() {
        analyze(retainPublic: true) {
            // A conformance extension, a declared function, protocol and typealias only write their own name.
            assertNotReferenced(.struct("FixturePlatformExtendedStruct"))
            assertNotReferenced(.functionFree("fixturePlatformDeclaredFunction()"))
            assertNotReferenced(.protocol("FixturePlatformDeclaredProtocol"))
            assertNotReferenced(.typealias("FixturePlatformDeclaredAlias"))
            // A real use from a branch that was not compiled still retains the type.
            assertReferenced(.struct("FixturePlatformUsedStruct"))
        }
    }

    /// The clause the indexed build compiled is in the index store, so its names retain nothing more.
    func testReportsSameNamedMembersCalledOnlyInCompiledPlatformConditionalClause() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureCompiledClauseAlpha")) {
                self.assertReferenced(.functionMethodInstance("compiledClauseDraw()"))
            }
            assertReferenced(.struct("FixtureCompiledClauseBeta")) {
                self.assertNotReferenced(.functionMethodInstance("compiledClauseDraw()"))
                self.assertNotReferenced(.functionMethodInstance("compiledClauseUnused()"))
            }
            // A call in a clause that was not compiled still retains every same-named member.
            assertReferenced(.struct("FixtureCompiledClauseGamma")) {
                self.assertReferenced(.functionMethodInstance("compiledClausePaint()"))
            }
            assertReferenced(.struct("FixtureCompiledClauseDelta")) {
                self.assertReferenced(.functionMethodInstance("compiledClausePaint()"))
            }
        }
    }

    func testRetainsNamesFromUncompiledClausesOfPlatformConditionalChain() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureUncompiledChainHelper")) {
                self.assertReferenced(.struct("Nested")) {
                    self.assertReferenced(.functionMethodInstance("uncompiledChainRender()"))
                }
                self.assertReferenced(.functionMethodInstance("uncompiledChainPrepare()"))
            }
            assertReferenced(.class("FixtureUncompiledChainUser")) {
                self.assertReferenced(.functionMethodInstance("onlyOnTVOS()"))
                self.assertReferenced(.functionMethodInstance("onlyInElse()"))
            }
            assertReferenced(.struct("FixtureUncompiledChainActive")) {
                self.assertReferenced(.functionMethodInstance("uncompiledChainCompiled()"))
            }
            assertReferenced(.struct("FixtureUncompiledChainDecoy")) {
                self.assertNotReferenced(.functionMethodInstance("uncompiledChainCompiled()"))
            }
        }
    }

    func testRetainsTypeDeclaredInEveryClauseOfPlatformConditional() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixturePlatformSpecificView")) {
                self.assertReferenced(.functionMethodInstance("platformSpecificTitle()"))
            }
        }
    }

    /// Custom flags, `canImport()`, version checks and nested blocks keep the whole-block retention.
    func testRetainsWholeBlockWhenPlatformConditionalCannotBeEvaluated() {
        analyze(retainPublic: true) {
            for name in ["Flag", "Import", "Version", "Nested", "Inner"] {
                let member = "unevaluated\(name)()"
                assertReferenced(.struct("FixtureUnevaluated\(name)Alpha")) {
                    self.assertReferenced(.functionMethodInstance(member))
                }
                assertReferenced(.struct("FixtureUnevaluated\(name)Beta")) {
                    self.assertReferenced(.functionMethodInstance(member))
                }
            }
        }
    }

    func testRetainsSameNamedMembersCalledThroughUnknownReceiver() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct234")) {
                self.assertReferenced(.functionMethodInstance("method()"))
            }
            assertReferenced(.struct("FixtureStruct235")) {
                self.assertReferenced(.functionMethodInstance("method()"))
            }
            assertReferenced(.class("FixtureClass234")) {
                self.assertNotReferenced(.functionMethodInstance("uniqueUnusedFunction()"))
            }
        }
    }

    func testRetainsInheritedMemberCalledThroughSubclassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass236")) {
                self.assertReferenced(.functionMethodInstance("refresh()"))
            }
        }
    }

    func testRetainsProtocolExtensionMemberCalledThroughConformingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureProtocol237")) {
                self.assertReferenced(.functionMethodInstance("describe()"))
            }
            // Through the inherited protocol FixtureProtocol239.
            assertReferenced(.extensionProtocol("FixtureProtocol238")) {
                self.assertReferenced(.functionMethodInstance("summarize()"))
            }
        }
    }

    func testRetainsNestedTypeMemberCalledThroughQualifiedReceiverInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct240")) {
                self.assertReferenced(.struct("Inner")) {
                    self.assertReferenced(.functionMethodInstance("reload()"))
                }
            }
        }
    }

    func testRetainsExtensionMemberOfReceiverTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct242")) {
                self.assertReferenced(.functionMethodInstance("prepare()"))
            }
        }
    }

    func testRetainsStaticMemberCalledThroughTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct244")) {
                self.assertReferenced(.varStatic("fallback"))
                self.assertReferenced(.functionMethodStatic("makeFixture()"))
            }
        }
    }

    func testRetainsMemberCalledThroughAnnotatedValueInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct246")) {
                self.assertReferenced(.functionMethodInstance("apply()"))
            }
        }
    }

    /// Implicit members, unannotated values, type aliases, `self.`, bare calls and generic parameters do not name a
    /// receiver type, so every member sharing the name is retained.
    func testRetainsSameNamedMembersCalledWithoutReceiverTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            for structName in ["FixtureStruct250", "FixtureStruct251"] {
                assertReferenced(.struct(structName)) {
                    self.assertReferenced(.functionMethodStatic("make()"))
                    self.assertReferenced(.functionMethodStatic("reset()"))
                    self.assertReferenced(.functionMethodInstance("load()"))
                    self.assertReferenced(.functionMethodInstance("store()"))
                    self.assertReferenced(.functionMethodInstance("reload()"))
                    self.assertReferenced(.functionMethodInstance("refresh()"))
                }
            }
            assertReferenced(.class("FixtureClass250")) {
                self.assertReferenced(.functionMethodClass("reset()"))
                self.assertReferenced(.functionMethodInstance("reload()"))
                self.assertReferenced(.functionMethodInstance("refresh()"))
            }
        }
    }

    /// The branch that was not compiled may add a conformance to the receiver, so every same-named member stays retained.
    func testRetainsSameNamedMembersOfTypeExtendedInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureProtocol252")) {
                self.assertReferenced(.functionMethodInstance("prepare()"))
            }
            assertReferenced(.struct("FixtureStruct254")) {
                self.assertReferenced(.functionMethodInstance("prepare()"))
            }
        }
    }

    /// The members and conformances of an external superclass, retroactive ones included, are unknown, so every
    /// same-named member called through its subclass stays retained.
    func testRetainsSameNamedMembersCalledThroughSubclassOfExternalTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionClass("NSObject")) {
                self.assertReferenced(.functionMethodInstance("fixtureConfigure()"))
            }
            assertReferenced(.struct("FixtureStruct255")) {
                self.assertReferenced(.functionMethodInstance("fixtureConfigure()"))
            }
        }
    }

    func testRetainsProtocolExtensionMemberOfRetroactivelyConformedNSObjectInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureModulesThemeable")) {
                self.assertReferenced(.functionMethodInstance("modulesApplyTheme()"))
            }
        }
    }

    func testRetainsProtocolExtensionMemberOfRetroactivelyConformedNSObjectInActivePlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureModulesThemeableActive")) {
                self.assertReferenced(.functionMethodInstance("modulesApplyThemeActive()"))
            }
        }
    }

    func testRetainsRequirementImplementedByRetroactiveNSObjectConformanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureModulesStylable")) {
                self.assertReferenced(.functionMethodInstance("modulesApplyStyle()"))
            }
            assertReferenced(.extensionClass("NSObject")) {
                self.assertReferenced(.functionMethodInstance("modulesApplyStyle()"))
            }
        }
    }

    func testRetainsMemberCalledThroughTypeShadowingExternalAssociatedTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureModulesRealItem")) {
                self.assertReferenced(.functionMethodInstance("modulesItemRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughTypeShadowingExternalGenericParameterInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureModulesRealSlot")) {
                self.assertReferenced(.functionMethodInstance("modulesSlotRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughTypeShadowingGenericParameterInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureModulesGPRunnable")) {
                self.assertReferenced(.functionMethodInstance("modulesGPRun()"))
            }
            assertReferenced(.struct("FixtureModulesGPImpl")) {
                self.assertReferenced(.functionMethodInstance("modulesGPRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughNestedTypealiasInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureModulesAliasTarget")) {
                self.assertReferenced(.functionMethodInstance("modulesAliasRun()"))
                self.assertReferenced(.functionMethodInstance("modulesAliasAnnotatedRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughTopLevelTypealiasInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureModulesTopAliasTarget")) {
                self.assertReferenced(.functionMethodInstance("modulesTopAliasRun()"))
                self.assertReferenced(.functionMethodInstance("modulesTopAliasAnnotatedRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughModuleQualifiedTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureModulesQualified")) {
                self.assertReferenced(.functionMethodInstance("modulesQualifiedRun()"))
                self.assertReferenced(.functionMethodInstance("modulesQualifiedAnnotatedRun()"))
            }
        }
    }

    func testRetainsExtensionMembersOfIndexedExternalSuperclassInPlatformConditionalBlock() {
        let additionalFilesToIndex = [
            FixturesProjectPath.appending("Sources/ExternalModuleFixtures/ExternalIndexedDeclarations.swift"),
        ]

        analyze(retainPublic: true, additionalFilesToIndex: additionalFilesToIndex) {
            assertReferenced(.extensionProtocol("FixtureModulesIndexedRetroProto")) {
                self.assertReferenced(.functionMethodInstance("modulesIndexedRetroRun()"))
            }
            assertReferenced(.class("FixtureModulesIndexedBase")) {
                self.assertReferenced(.functionMethodInstance("modulesIndexedExtRun()"))
            }
        }
    }

    func testRetainsExtensionMembersOfUnindexedExternalSuperclassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureModulesExternalRetroProto")) {
                self.assertReferenced(.functionMethodInstance("modulesExternalRetroRun()"))
            }
            assertReferenced(.extensionClass("FixtureModulesExternalBase")) {
                self.assertReferenced(.functionMethodInstance("modulesExternalExtRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughTypeSharingNameWithExternalTypeInPlatformConditionalBlock() {
        let additionalFilesToIndex = [
            FixturesProjectPath.appending("Sources/ExternalModuleFixtures/ExternalIndexedDeclarations.swift"),
        ]

        analyze(retainPublic: false, additionalFilesToIndex: additionalFilesToIndex) {
            assertReferenced(.struct("FixtureModulesShared", line: 5)) {
                self.assertReferenced(.functionMethodInstance("modulesSharedRun()"))
                self.assertReferenced(.functionMethodInstance("modulesSharedAnnotatedRun()"))
            }
        }
    }

    func testRetainsExtensionMemberDeclaredInAnotherFileInPlatformConditionalBlock() {
        let additionalFilesToIndex = [
            FixturesProjectPath.appending("Sources/RetentionFixtures/SplitExtensionDeclaration.swift"),
        ]

        analyze(retainPublic: true, additionalFilesToIndex: additionalFilesToIndex) {
            assertReferenced(.struct("FixtureModulesSplit")) {
                self.assertReferenced(.functionMethodInstance("modulesSplitRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughTypeShadowingStandardLibraryTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("CollectionOfOne")) {
                self.assertReferenced(.functionMethodInstance("modulesResultLocal()"))
            }
            assertReferenced(.extensionStruct("CollectionOfOne")) {
                self.assertReferenced(.functionMethodInstance("modulesResultSwift()"))
            }
        }
    }

    func testRetainsMemberOfTypeFromReexportedModuleInPlatformConditionalBlock() {
        let additionalFilesToIndex = [
            FixturesProjectPath.appending("Sources/ExternalModuleFixtures/ExternalIndexedDeclarations.swift"),
        ]

        analyze(retainPublic: false, additionalFilesToIndex: additionalFilesToIndex) {
            assertReferenced(.struct("FixtureModulesExportedType")) {
                self.assertReferenced(.functionMethodInstance("modulesExportedRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughLocalVariableShadowingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax01Other")) {
                self.assertReferenced(.functionMethodInstance("run01()"))
            }
        }
    }

    func testRetainsMemberCalledThroughLocalConstantNamedLikeTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureModulesLocalReal")) {
                self.assertReferenced(.functionMethodInstance("modulesLocalRun()"))
            }
        }
    }

    func testRetainsMemberCalledThroughParameterShadowingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax02Other")) {
                self.assertReferenced(.functionMethodInstance("run02()"))
            }
        }
    }

    func testRetainsMemberCalledThroughLocalTypealiasShadowingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax03Other")) {
                self.assertReferenced(.functionMethodInstance("run03()"))
            }
        }
    }

    func testRetainsStaticMemberCalledThroughGenericParameterShadowingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureSyntax04Proto")) {
                self.assertReferenced(.functionMethodStatic("make04()"))
                self.assertReferenced(.functionMethodStatic("make04b()"))
            }
        }
    }

    func testRetainsStaticRequirementCalledThroughGenericParameterShadowingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureTypesP10")) {
                self.assertReferenced(.functionMethodStatic("typesGeneric()"))
            }
        }
    }

    func testRetainsStaticMemberCalledThroughGenericParameterOfExternalTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureSyntax05Proto")) {
                self.assertReferenced(.functionMethodStatic("make05()"))
            }
        }
    }

    func testRetainsMembersReferencedThroughMethodReferenceAndKeyPathInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureSyntax09Base")) {
                self.assertReferenced(.functionMethodInstance("ref09()"))
                self.assertReferenced(.varInstance("path09"))
                self.assertReferenced(.functionMethodInstance("label09(_:)"))
            }
        }
    }

    func testRetainsMembersCalledOnChainedExpressionsInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax10Product")) {
                self.assertReferenced(.functionMethodInstance("useA()"))
                self.assertReferenced(.functionMethodInstance("useB()"))
                self.assertReferenced(.functionMethodInstance("useC()"))
                self.assertReferenced(.functionMethodInstance("useD()"))
            }
        }
    }

    func testRetainsMembersCalledThroughOptionalTryAndAwaitInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax11Target")) {
                self.assertReferenced(.functionMethodInstance("optA()"))
                self.assertReferenced(.functionMethodInstance("optB()"))
                self.assertReferenced(.functionMethodInstance("optC()"))
                self.assertReferenced(.functionMethodInstance("optD()"))
            }
        }
    }

    func testRetainsMemberCalledThroughAnnotatedValueInNestedPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureSyntax12Base")) {
                self.assertReferenced(.functionMethodInstance("draw12()"))
            }
            assertReferenced(.class("FixtureSyntax12Sub")) {
                self.assertReferenced(.functionMethodInstance("draw12()"))
            }
        }
    }

    func testRetainsMemberCalledThroughStaticPropertySharingNameWithInstancePropertyInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax13Other")) {
                self.assertReferenced(.functionMethodInstance("fetch13()"))
            }
        }
    }

    func testRetainsMemberCalledThroughPropertyShadowingGlobalInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureSyntax14Other")) {
                self.assertReferenced(.functionMethodInstance("log14()"))
            }
        }
    }

    #if os(macOS)
        func testRetainsViewExtensionMembersCalledInPostfixPlatformConditionalBlock() {
            analyze(retainPublic: true) {
                assertReferenced(.extensionProtocol("View")) {
                    self.assertReferenced(.functionMethodInstance("fixtureSyntax15Style()"))
                    self.assertReferenced(.functionMethodInstance("fixtureSyntax15Other()"))
                }
            }
        }
    #endif

    func testRetainsMembersCalledInInterpolationClosureAndSelfInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureSyntax16Model")) {
                self.assertReferenced(.functionMethodInstance("title16()"))
                self.assertReferenced(.functionMethodInstance("closure16()"))
                self.assertReferenced(.functionMethodInstance("trailing16()"))
                self.assertReferenced(.functionMethodInstance("selfUse16()"))
                self.assertReferenced(.functionMethodStatic("staticUse16()"))
            }
        }
    }

    func testRetainsMemberCalledThroughPropertyInheritedByNestedClassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureSyntax17Other")) {
                self.assertReferenced(.functionMethodInstance("start17()"))
            }
        }
    }

    func testRetainsMemberOfGrandSuperclassCalledThroughSubclassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureTypesG1A")) {
                self.assertReferenced(.functionMethodInstance("typesG1()"))
            }
        }
    }

    func testRetainsOverriddenMemberCalledThroughBaseClassValueInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureTypesG2A")) {
                self.assertReferenced(.functionMethodInstance("typesG2()"))
            }
            assertReferenced(.class("FixtureTypesG2B")) {
                self.assertReferenced(.functionMethodInstance("typesG2()"))
            }
            assertReferenced(.class("FixtureTypesG2C")) {
                self.assertReferenced(.functionMethodInstance("typesG2()"))
            }
        }
    }

    func testRetainsProtocolExtensionMemberCalledThroughConditionalConformanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureTypesP3")) {
                self.assertReferenced(.functionMethodInstance("typesCond()"))
            }
        }
    }

    func testRetainsConstrainedExtensionMemberInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureTypesBox4")) {
                self.assertReferenced(.functionMethodInstance("typesConstrained()"))
            }
        }
    }

    func testRetainsMemberOfNestedGenericTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureTypesOuter5")) {
                self.assertReferenced(.struct("Inner")) {
                    self.assertReferenced(.functionMethodInstance("typesNested()"))
                }
            }
        }
    }

    func testRetainsEnumCaseAndStaticMemberInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.enum("FixtureTypesEnum6")) {
                self.assertReferenced(.enumelement("typesCase(_:)"))
                self.assertReferenced(.functionMethodStatic("typesStatic()"))
            }
        }
    }

    func testRetainsStaticAndInstanceMembersSharingNameInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureTypesStruct7")) {
                self.assertReferenced(.functionMethodStatic("typesBoth()"))
                self.assertReferenced(.functionMethodInstance("typesBoth(value:)"))
            }
        }
    }

    func testRetainsExtensionMemberOfImplicitHashableConformanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("Hashable")) {
                self.assertReferenced(.functionMethodInstance("typesHashable()"))
            }
        }
    }

    func testRetainsStaticExtensionMemberOfImplicitHashableEnumInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("Hashable")) {
                self.assertReferenced(.functionMethodStatic("fixtureSyntax06Make()"))
            }
        }
    }

    func testRetainsExtensionMemberOfImplicitActorConformanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("Actor")) {
                self.assertReferenced(.functionMethodInstance("typesActor()"))
            }
        }
    }

    func testRetainsActorExtensionMemberCalledOnActorInstanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("Actor")) {
                self.assertReferenced(.functionMethodInstance("fixtureSyntax08Run()"))
            }
        }
    }

    func testRetainsStaticMemberCalledThroughAssociatedTypeShadowingTypeInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureTypesNodeProtocol11")) {
                self.assertReferenced(.functionMethodStatic("typesAssoc()"))
            }
        }
    }

    func testRetainsProtocolExtensionMemberOfSuperclassConformanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("FixtureTypesP12")) {
                self.assertReferenced(.functionMethodInstance("typesSuperExt()"))
            }
        }
    }

    func testRetainsConstrainedExtensionMemberOfGenericSuperclassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureTypesBase13")) {
                self.assertReferenced(.functionMethodInstance("typesGenSuper()"))
            }
        }
    }

    func testRetainsMemberCalledThroughNestedTypeInheritedFromSuperclassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureTypesBase14")) {
                self.assertReferenced(.struct("FixtureTypesItem14")) {
                    self.assertReferenced(.functionMethodInstance("typesInheritedNested()"))
                }
            }
        }
    }

    func testRetainsRequirementImplementedInSuperclassInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureTypesBase15")) {
                self.assertReferenced(.functionMethodInstance("typesReq()"))
            }
        }
    }

    func testRetainsStaticExtensionMemberOfImplicitEquatableConformanceInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionProtocol("Equatable")) {
                self.assertReferenced(.functionMethodStatic("typesEquatableStatic()"))
            }
        }
    }

    func testRetainsMemberOfStructWithSubscriptAndOperatorCalledThroughAnnotatedValueInPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureTypesStruct17")) {
                self.assertReferenced(.functionMethodInstance("typesCallAsFunction()"))
            }
        }
    }

    func testRetainsPropertyWrapperReferencedInNegatedPlatformConditionalBlock() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct227")) {
                self.assertReferenced(.varInstance("sizeClass"))
                self.assertNotReferenced(.varInstance("unusedSizeClass"))
            }
        }
    }

    #if os(macOS)
        func testRetainsMacroStatePropertyReferencedOnlyViaProjectedValue() {
            analyze(retainPublic: true) {
                assertReferenced(.struct("FixtureStruct228")) {
                    self.assertReferenced(.varInstance("onlyProjected"))
                    self.assertNotReferenced(.varInstance("unusedState"))
                }
            }
        }
    #endif

    #if os(macOS)
        func testRetainsMacroStatePropertyReferencedOnlyViaBackingStorage() {
            analyze(retainPublic: true) {
                assertReferenced(.struct("FixtureStruct229")) {
                    self.assertReferenced(.varInstance("onlyBacking"))
                    self.assertNotReferenced(.varInstance("unusedState"))
                }
            }
        }
    #endif

    #if os(macOS)
        /// Under Xcode 27 only `@State` is an attached macro in SwiftUI; `@Environment`, `@FocusState`, `@AppStorage`,
        /// `@SceneStorage`, `@StateObject` and `@Binding` remain property wrappers, whose `$foo` references
        /// resolve to the wrapped property. Pinned so a toolchain change surfaces here.
        func testRetainsPropertyWrapperPropertiesReferencedOnlyViaProjectedValue() {
            analyze(retainPublic: true) {
                assertReferenced(.struct("FixtureStruct230")) {
                    self.assertReferenced(.varInstance("dismiss"))
                    self.assertReferenced(.varInstance("focused"))
                    self.assertReferenced(.varInstance("stored"))
                    self.assertReferenced(.varInstance("scene"))
                    self.assertReferenced(.varInstance("model"))
                    self.assertReferenced(.varInstance("binding"))
                    self.assertNotReferenced(.varInstance("unusedEnvironment"))
                    self.assertNotReferenced(.varInstance("unusedFocus"))
                    self.assertNotReferenced(.varInstance("unusedStored"))
                }
            }
        }
    #endif

    #if os(macOS)
        /// Assigning the backing storage (`_foo = State(wrappedValue:)`) under Xcode 27 `@State` still retains `foo`,
        /// so there is no false negative for the explicit-initializer pattern. Pinned to detect toolchain changes.
        func testRetainsMacroStatePropertyInitializedViaBackingStorage() {
            analyze(retainPublic: true) {
                assertReferenced(.struct("FixtureStruct231")) {
                    self.assertReferenced(.varInstance("assignedViaBacking"))
                }
            }
        }
    #endif

    func testDoesNotRetainPlatformConditionalDeclarationsWhenDisabled() {
        analyze(retainPublic: true, disablePlatformConditionalRetention: true) {
            assertReferenced(.class("FixtureClass226")) {
                self.assertNotReferenced(.functionMethodInstance("unavailableOnIOS()"))
                self.assertNotReferenced(.functionMethodInstance("onlyUsedOnIOS()"))
            }
        }
    }

    func testDoesNotRetainPlatformConditionalDeclarationsByDefault() {
        let defaultValue = Configuration().disablePlatformConditionalRetention
        XCTAssertTrue(defaultValue)

        analyze(retainPublic: true, disablePlatformConditionalRetention: defaultValue) {
            assertReferenced(.class("FixtureClass226Default")) {
                self.assertNotReferenced(.functionMethodInstance("unavailableOnIOS()"))
                self.assertNotReferenced(.functionMethodInstance("onlyUsedOnIOS()"))
            }
        }

        analyze(retainPublic: true, disablePlatformConditionalRetention: false) {
            assertReferenced(.class("FixtureClass226Default")) {
                self.assertReferenced(.functionMethodInstance("unavailableOnIOS()"))
                self.assertReferenced(.functionMethodInstance("onlyUsedOnIOS()"))
            }
        }
    }

    func testRetainsDefaultConstructor() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass41")) {
                self.assertReferenced(.functionConstructor("init()"))
            }
        }
    }

    func testRetainPublicMacroAndMiscKinds() {
        analyze(retainPublic: true) {
            assertReferenced(.macro("FixtureRetainPublicMacro()"))
            assertNotReferenced(.macro("FixtureInternalMacro()"))
            assertReferenced(.protocol("FixtureRetainPublicProtocol")) {
                self.assertReferenced(.associatedtype("FixtureRetainPublicAssoc"))
            }
        }
    }

    func testAccessibility() {
        analyze {
            assertAccessibility(.class("FixtureClass31"), .public) {
                self.assertAccessibility(.functionConstructor("init(arg:)"), .public)
                self.assertAccessibility(.functionMethodInstance("openFunc()"), .open)

                self.assertAccessibility(.class("FixtureClass31Inner"), .public) {
                    self.assertAccessibility(.functionMethodInstance("privateFunc()"), .private)
                }
            }

            assertAccessibility(.class("FixtureClass32"), .private) {
                self.assertAccessibility(.varInstance("publicVar"), .public)
            }

            assertAccessibility(.class("FixtureClass33"), .internal)

            assertAccessibility(.enum("Enum1"), .internal) {
                self.assertAccessibility(.functionMethodInstance("publicEnumFunc()"), .public)
            }

            assertAccessibility(.class("FixtureClass50"), .public) {
                self.assertAccessibility(.functionMethodInstance("publicMethodInExtension()"), .public)
                self.assertAccessibility(.functionMethodInstance("methodInPublicExtension()"), .public)
                self.assertAccessibility(.functionMethodStatic("staticMethodInPublicExtension()"), .public)
                self.assertAccessibility(.varStatic("staticVarInExtension"), .public)
                self.assertAccessibility(.functionMethodInstance("privateMethodInPublicExtension()"), .private)
                self.assertAccessibility(.functionMethodInstance("internalMethodInPublicExtension()"), .internal)
            }

            assertAccessibility(.extensionStruct("Array"), .public) {
                self.assertAccessibility(.functionMethodInstance("methodInExternalStructTypeExtension()"), .public)
            }

            assertAccessibility(.extensionProtocol("Sequence"), .public) {
                self.assertAccessibility(.functionMethodInstance("methodInExternalProtocolTypeExtension()"), .public)
            }

            assertAccessibility(.extensionStruct("Name"), .public) {
                self.assertAccessibility(.varStatic("CustomNotification"), .public)
            }
        }
    }

    func testXCTestCaseClassesAndMethodsAreRetained() {
        analyze {
            assertReferenced(.class("FixtureClass34")) {
                self.assertReferenced(.functionMethodInstance("testSomething()"))
                self.assertNotReferenced(.functionMethodInstance("testNotATest(param:)"))
                self.assertReferenced(.functionMethodInstance("setUp()"))
                self.assertReferenced(.functionMethodStatic("setUp()"))
            }
            assertReferenced(.class("FixtureClass34Subclass")) {
                self.assertReferenced(.functionMethodInstance("testSubclass()"))
            }
        }
    }

    func testExternalXCTestCaseClass() {
        analyze(externalTestCaseClasses: ["ExternalTestCase"]) {
            assertReferenced(.class("FixtureClass217")) {
                self.assertReferenced(.functionMethodInstance("testSomeTestCase()"))
            }
        }
    }

    func testRetainsMethodDefinedInExtensionOnStandardType() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass35")) {
                self.assertReferenced(.functionMethodInstance("testSomething()"))
            }
            assertReferenced(.extensionStruct("String")) {
                self.assertReferenced(.varInstance("trimmed"))
            }
        }
    }

    func testRetainsGenericType() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass37"))
            assertReferenced(.protocol("FixtureProtocol37"))
        }
    }

    func testRetainsGenericProtocolExtensionMembers() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol38"))
            assertReferenced(.extensionProtocol("FixtureProtocol38")) {
                self.assertReferenced(.functionMethodInstance("someFunc()"))
            }

            assertReferenced(.protocol("FixtureProtocol39"))
            assertReferenced(.extensionProtocol("FixtureProtocol39")) {
                self.assertReferenced(.functionMethodInstance("someFunc()"))
            }

            assertReferenced(.protocol("FixtureProtocol40"))
            assertReferenced(.extensionProtocol("FixtureProtocol40")) {
                self.assertReferenced(.functionMethodInstance("someFunc()"))
            }
        }
    }

    func testUnusedTypealias() {
        analyze {
            assertNotReferenced(.typealias("UnusedAlias"))
        }
    }

    func testRetainsConstructorOfGenericClassAndStruct() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass61")) {
                self.assertReferenced(.functionConstructor("init(someVar:)"))
            }
            assertReferenced(.struct("FixtureStruct61")) {
                self.assertReferenced(.functionConstructor("init(someVar:)"))
            }
        }
    }

    func testFunctionAccessorsRetainReferences() {
        analyze(retainPublic: true, retainAssignOnlyProperties: true) {
            assertReferenced(.class("FixtureClass63")) {
                self.assertReferenced(.varInstance("referencedByGetter"))
                self.assertReferenced(.varInstance("referencedBySetter"))
                self.assertReferenced(.varInstance("referencedByDidSet"))
            }
        }
    }

    func testAssignOnlyPropertyAnalysisDoesNotApplyToProtocolProperties() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol124")) {
                self.assertReferenced(.varInstance("someProperty"))
            }
            assertReferenced(.class("FixtureClass124")) {
                self.assertReferenced(.varInstance("someProperty"))
            }
        }
    }

    func testPropertyReferencedByComputedValue() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass78")) {
                self.assertReferenced(.varInstance("someVar"))
                self.assertReferenced(.varInstance("someOtherVar"))
                self.assertNotReferenced(.varInstance("unusedVar"))
            }
        }
    }

    func testInstanceVarReferencedInClosure() {
        analyze(retainPublic: true, retainAssignOnlyProperties: true) {
            assertReferenced(.class("FixtureClass69")) {
                self.assertReferenced(.varInstance("someVar"))
            }
        }
    }

    func testCodingKeyEnum() {
        analyze(
            retainPublic: true,
            // CustomStringConvertible doesn't actually inherit Codable, we're just using it because we don't have an
            // external module in which to declare our own type.
            externalCodableProtocols: ["CustomStringConvertible"]
        ) {
            assertReferenced(.class("FixtureClass74")) {
                self.assertReferenced(.enum("CodingKeys"))
            }
            assertReferenced(.class("FixtureClass75")) {
                self.assertReferenced(.enum("CodingKeys"))
            }
            assertReferenced(.class("FixtureClass203")) {
                self.assertReferenced(.enum("CodingKeys"))
            }
            assertReferenced(.class("FixtureClass111")) {
                self.assertReferenced(.enum("CodingKeys"))
            }
            assertReferenced(.class("FixtureClass76")) {
                // Not referenced because the enclosing class does not conform to Codable.
                self.assertNotReferenced(.enum("CodingKeys"))
            }
            assertReferenced(.struct("FixtureClass120")) {
                self.assertReferenced(.enum("CodingKeys"))
            }
            assertReferenced(.struct("FixtureClass218")) {
                self.assertReferenced(.enum("CodingKeys"))
            }
        }
    }

    func testRequiredInitInSubclass() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass77Base")) {
                self.assertReferenced(.functionConstructor("init(a:)"))
                self.assertReferenced(.functionConstructor("init(b:)"))
            }
            assertReferenced(.class("FixtureClass77")) {
                self.assertReferenced(.functionConstructor("init(a:)"))
                self.assertReferenced(.functionConstructor("init(b:)"))
                self.assertReferenced(.functionConstructor("init(c:)"))
            }
        }
    }

    func testRetainsExternalTypeExtension() {
        analyze {
            assertReferenced(.extensionProtocol("Sequence"))
            assertReferenced(.extensionStruct("Array"))
            assertReferenced(.extensionClass("NumberFormatter"))
        }
    }

    func testRetainsExtendedTypeAlias() {
        analyze(retainPublic: true) {
            assertReferenced(.typealias("Fixture214TypeAlias"))
            assertReferenced(.class("FixtureClass214")) {
                self.assertReferenced(.varInstance("someExtensionProperty"))
            }
        }
    }

    func testRetainsExtendedExternalTypeAlias() {
        analyze(retainPublic: true) {
            assertReferenced(.typealias("Fixture215TypeAlias"))
            assertReferenced(.extensionStruct("Int")) {
                self.assertReferenced(.varInstance("someExtensionProperty"))
            }
        }
    }

    func testRetainsExtendedProtocolTypeAlias() {
        analyze(retainPublic: true) {
            assertReferenced(.typealias("Fixture216TypeAlias"))
            assertReferenced(.extensionProtocol("FixtureProtocol216")) {
                self.assertReferenced(.varInstance("someExtensionProperty"))
            }
        }
    }

    func testRetainsInferredAssociatedType() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct120")) {
                self.assertReferenced(.enum("AssociatedType"))
            }
            assertReferenced(.protocol("FixtureProtocol120")) {
                self.assertReferenced(.associatedtype("AssociatedType"))
            }
        }
    }

    func testRetainsAssociatedTypeTypeAlias() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass87Usage")) {
                self.assertReferenced(.functionMethodInstance("somePublicFunction()"))
            }
            assertReferenced(.class("Fixture87StateMachine")) {
                self.assertReferenced(.functionMethodInstance("someFunction(_:)"))
            }
            assertReferenced(.struct("Fixture87AssociatedType"))
            assertReferenced(.protocol("Fixture87State")) {
                self.assertReferenced(.associatedtype("AssociatedType"))
            }
            assertReferenced(.enum("Fixture87MyState")) {
                self.assertReferenced(.typealias("AssociatedType"))
            }
        }
    }

    func testRetainsExternalAssociatedTypeTypeAlias() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("Fixture110")) {
                self.assertReferenced(.typealias("Value"))
            }
        }
    }

    func testUnusedAssociatedType() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass88Usage")) {
                self.assertReferenced(.functionMethodInstance("somePublicFunction()"))
            }
            assertReferenced(.class("Fixture88StateMachine")) {
                self.assertReferenced(.functionMethodInstance("someFunction()"))
            }
            assertReferenced(.protocol("Fixture88State")) {
                self.assertNotReferenced(.associatedtype("AssociatedType"))
            }
            assertReferenced(.enum("Fixture88MyState")) {
                self.assertNotReferenced(.typealias("AssociatedType"))
            }
        }
    }

    func testIsolatedCyclicRootReferences() {
        analyze(retainPublic: true) {
            assertNotReferenced(.class("FixtureClass90"))
            assertNotReferenced(.class("FixtureClass91"))
        }
    }

    func testRetainsUsedProtocolThatInheritsForeignProtocol() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol96")) {
                self.assertReferenced(.varInstance("usedValue"))
                self.assertNotReferenced(.varInstance("unusedValue"))
            }
            assertReferenced(.extensionProtocol("FixtureProtocol96")) {
                self.assertReferenced(.functionOperatorInfix("<(_:_:)"))
            }
            assertReferenced(.class("FixtureClass96")) {
                self.assertReferenced(.varInstance("usedValue"))
                self.assertNotReferenced(.varInstance("unusedValue"))
            }
        }
    }

    func testRetainsProtocolMethodsImplementedInSuperclasss() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol97")) {
                self.assertReferenced(.functionMethodInstance("someProtocolMethod1()"))
                self.assertReferenced(.functionMethodInstance("someProtocolMethod2()"))
                self.assertReferenced(.varInstance("someProtocolVar"))
                self.assertNotReferenced(.functionMethodInstance("someUnusedProtocolMethod()"))
            }
            assertReferenced(.class("FixtureClass97"))
            assertReferenced(.class("FixtureClass97Base1")) {
                self.assertReferenced(.functionMethodInstance("someProtocolMethod1()"))
                self.assertReferenced(.varInstance("someProtocolVar"))
            }
            assertReferenced(.class("FixtureClass97Base2")) {
                self.assertReferenced(.functionMethodInstance("someProtocolMethod2()"))
                self.assertNotReferenced(.functionMethodInstance("someUnusedProtocolMethod()"))
            }
        }
    }

    func testProtocolMethodsImplementedOnlyInExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol115"))
            assertNotRedundantProtocol("FixtureProtocol115")
            assertReferenced(.extensionProtocol("FixtureProtocol115")) {
                self.assertReferenced(.functionMethodInstance("used()"))
                self.assertNotReferenced(.functionMethodInstance("unused()"))
            }
        }
    }

    func testPublicProtocolMethodImplementedOnlyInExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol116"))
            assertNotRedundantProtocol("FixtureProtocol116")
            assertReferenced(.extensionProtocol("FixtureProtocol116")) {
                self.assertReferenced(.functionMethodInstance("used()"))
                self.assertNotReferenced(.functionMethodInstance("unused()"))
            }
        }
    }

    func testProtocolImplementInClassAndExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass98")) {
                self.assertReferenced(.functionMethodInstance("method1()"))
                self.assertReferenced(.functionMethodInstance("method2()"))
            }
            assertReferenced(.protocol("FixtureProtocol98")) {
                self.assertReferenced(.functionMethodInstance("method1()"))
                self.assertReferenced(.functionMethodInstance("method2()"))
            }
        }
    }

    func testConstrainedProtocolExtensionSatisfiesProtocolRequirement() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1021A")) {
                self.assertReferenced(.varInstance("value"))
            }
            assertReferenced(.protocol("FixtureProtocol1021B"))
            assertReferenced(.extensionProtocol("FixtureProtocol1021B")) {
                // The extension's value satisfies FixtureProtocol1021A's requirement
                self.assertReferenced(.varInstance("value"))
            }
        }
    }

    func testWhereSelfStaticMemberLookupRetainsTypeOnlyThroughUsedMember() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct223UsedStyle"))
            assertNotReferenced(.struct("FixtureStruct223UnusedStyle"))
            assertReferenced(.enum("FixtureEnum223Namespace")) {
                self.assertReferenced(.struct("UsedNestedStyle"))
                self.assertNotReferenced(.struct("UnusedNestedStyle"))
            }
        }
    }

    func testWhereClauseTypeOfMemberlessProtocolExtensionIsRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct223Memberless"))
        }
    }

    func testWhereSelfProtocolConstraintRetainsProtocol() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol223Constrained"))
            assertReferenced(.protocol("FixtureProtocol223Constraint"))
            assertReferenced(.extensionProtocol("FixtureProtocol223Constrained")) {
                self.assertNotReferenced(.functionMethodInstance("unusedConstrainedMember()"))
            }
        }
    }

    func testConditionalConformanceWhereClauseTypeIsUnaffected() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct223ConditionalElement"))
        }
    }

    func testWhereClauseTypeOfUnusedConstrainedExtensionIsNotRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass261Box")) {
                self.assertNotReferenced(.functionMethodInstance("unusedProducerMember()"))
            }
            assertNotReferenced(.class("FixtureClass261Producer"))
        }
    }

    func testWhereClauseTypeOfUsedConstrainedExtensionMemberIsRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct261Wrapper")) {
                self.assertReferenced(.functionMethodInstance("usedConstrainedMember()"))
            }
            assertReferenced(.protocol("FixtureProtocol261Constraint"))
            assertNotRedundantProtocol("FixtureProtocol261Constraint")
        }
    }

    func testWhereClauseOfUsedConditionalConformanceIsRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct261ConditionalBox")) {
                self.assertNotReferenced(.functionMethodInstance("unusedConditionalMember()"))
            }
            assertReferenced(.protocol("FixtureProtocol261Marker"))
            assertReferenced(.protocol("FixtureProtocol261ConditionalConstraint"))
            assertNotRedundantProtocol("FixtureProtocol261ConditionalConstraint")
        }
    }

    func testDoesNotRetainProtocolMembersImplementedByExternalType() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol110")) {
                self.assertReferenced(.functionMethodInstance("sync(execute:)"))
                self.assertNotReferenced(.functionMethodInstance("async(execute:)"))
                self.assertReferenced(.functionMethodInstance("customImplementedByExtensionUsed()"))
                self.assertNotReferenced(.functionMethodInstance("customImplementedByExtensionUnused()"))
            }
            assertReferenced(.extensionProtocol("FixtureProtocol110")) {
                self.assertReferenced(.functionMethodInstance("customImplementedByExtensionUsed()"))
                self.assertNotReferenced(.functionMethodInstance("customImplementedByExtensionUnused()"))
            }
            assertReferenced(.extensionClass("DispatchQueue")) {
                // Unused because DispatchQueue already provides an implementation, it appears Swift
                // always favors the original implementation.
                self.assertNotReferenced(.functionMethodInstance("sync(execute:)"))
                self.assertNotReferenced(.functionMethodInstance("async(execute:)"))
                self.assertReferenced(.functionMethodInstance("customImplementedByExtensionUsed()"))
                self.assertNotReferenced(.functionMethodInstance("customImplementedByExtensionUnused()"))
            }
        }
    }

    func testDoesNotRetainDescendantsOfUnusedDeclaration() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass99Outer")) {
                self.assertNotReferenced(.class("FixtureClass99"))
            }
        }
    }

    func testNestedDeclarations() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass102")) {
                self.assertReferenced(.functionMethodInstance("nested1()"))
                self.assertReferenced(.functionMethodInstance("nested2()"))
            }
        }
    }

    func testIdenticallyNamedVarsInStaticAndInstanceScopes() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass95")) {
                self.assertReferenced(.varInstance("someVar"))
                self.assertReferenced(.varStatic("someVar"))
            }
        }
    }

    func testProtocolConformingMembersAreRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass27")) {
                self.assertReferenced(.functionMethodInstance("protocolMethod()"))
                self.assertReferenced(.functionMethodClass("staticProtocolMethod()"))
                self.assertReferenced(.varClass("staticProtocolVar"))
            }
            assertReferenced(.protocol("FixtureProtocol27"))
            assertReferenced(.class("FixtureClass28")) {
                self.assertReferenced(.functionMethodStatic("overrideStaticProtocolMethod()"))
                self.assertReferenced(.varStatic("overrideStaticProtocolVar"))
            }
            assertReferenced(.class("FixtureClass28Base")) {
                self.assertReferenced(.functionMethodClass("overrideStaticProtocolMethod()"))
                self.assertReferenced(.varClass("overrideStaticProtocolVar"))
            }
            assertReferenced(.protocol("FixtureProtocol28"))
        }
    }

    func testProtocolConformedByStaticMethodOutsideExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass64")) // public
            assertReferenced(.class("FixtureClass65")) // retained by FixtureClass64
            assertReferenced(.functionOperatorInfix("==(_:_:)")) // Equatable
        }
    }

    func testClassRetainedByUnusedInstanceVariable() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass71")) {
                self.assertNotReferenced(.varInstance("someVar"))
            }
            assertNotReferenced(.class("FixtureClass72"))
        }
    }

    func testStaticPropertyDeclaredWithCompositeValuesIsNotRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass38")) {
                self.assertNotReferenced(.varStatic("propertyA"))
                self.assertNotReferenced(.varStatic("propertyB"))
            }
        }
    }

    func testRetainImplicitDeclarations() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct2")) {
                self.assertReferenced(.functionConstructor("init(someVar:)"))
            }
        }
    }

    func testRetainsPropertyWrapperEnclosingInstanceSubscript() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureEnclosingInstanceWrapper")) {
                self.assertReferenced(.functionSubscript("subscript(_enclosingInstance:wrapped:storage:)"))
            }
        }
    }

    func testRetainsPropertyWrappers() {
        analyze(retainPublic: true) {
            assertReferenced(.class("Fixture111")) {
                self.assertReferenced(.varInstance("someVar"))
                self.assertReferenced(.functionMethodStatic("buildBlock()"))
            }
            assertReferenced(.class("Fixture111Wrapper")) {
                self.assertReferenced(.varInstance("wrappedValue"))
                self.assertReferenced(.varInstance("projectedValue"))
            }
        }
    }

    func testRetainsStringInterpolationAppendInterpolation() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionStruct("DefaultStringInterpolation")) {
                self.assertReferenced(.functionMethodInstance("appendInterpolation(test:)"))
            }
        }
    }

    func testReportsUnusedStringInterpolationAppendInterpolation() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionStruct("DefaultStringInterpolation")) {
                self.assertReferenced(.functionMethodInstance("appendInterpolation(fixtureUsedHex:)"))
                #if compiler(>=6.4)
                    self.assertNotReferenced(.functionMethodInstance("appendInterpolation(fixtureDeadOctal:)"))
                #else
                    // swiftlang/swift#56189: the reference is missing, the retainer keeps every overload.
                    self.assertReferenced(.functionMethodInstance("appendInterpolation(fixtureDeadOctal:)"))
                #endif
            }
        }
    }

    func testRetainsProtocolsViaCompositeTypealias() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("Fixture200"))
            assertReferenced(.protocol("Fixture201"))
            assertReferenced(.typealias("Fixture202"))
        }
    }

    func testCircularTypeInheritance() {
        analyze {
            // Intentionally blank.
            // Fixture contains a circular reference that shouldn't cause a stack overflow.
        }
    }

    func testRetainsResultBuilderMethods() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass130")) {
                self.assertReferenced(.functionMethodStatic("buildExpression(_:)"))
                self.assertReferenced(.functionMethodStatic("buildOptional(_:)"))
                self.assertReferenced(.functionMethodStatic("buildEither(first:)"))
                self.assertReferenced(.functionMethodStatic("buildEither(second:)"))
                self.assertReferenced(.functionMethodStatic("buildArray(_:)"))
                self.assertReferenced(.functionMethodStatic("buildBlock(_:)"))
                self.assertReferenced(.functionMethodStatic("buildFinalResult(_:)"))
                self.assertReferenced(.functionMethodStatic("buildLimitedAvailability(_:)"))
            }
        }
    }

    func testRetainsAllResultBuilderEntryPoints() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureResultBuilderPartial")) {
                self.assertReferenced(.functionMethodStatic("buildPartialBlock(first:)"))
                self.assertReferenced(.functionMethodStatic("buildPartialBlock(accumulated:next:)"))
                self.assertNotReferenced(.functionMethodStatic("unusedHelper()"))
            }
            assertReferenced(.struct("FixtureResultBuilderArities")) {
                self.assertReferenced(.functionMethodStatic("buildBlock()"))
                self.assertReferenced(.functionMethodStatic("buildBlock(_:_:)"))
                self.assertReferenced(.functionMethodStatic("buildBlock(_:)"))
                self.assertReferenced(.functionMethodStatic("buildEither(first:)"))
                self.assertNotReferenced(.functionMethodStatic("unusedHelper()"))
            }
        }
    }

    func testRetainsResultBuilderPartialBlockMethods() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct225")) {
                self.assertReferenced(.functionMethodStatic("buildPartialBlock(first:)"))
                self.assertReferenced(.functionMethodStatic("buildPartialBlock(accumulated:next:)"))
                self.assertNotReferenced(.functionMethodStatic("unusedMethod()"))
            }
            assertNotReferenced(.struct("FixtureStruct226"))
        }
    }

    func testRetainsCallAsFunction() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct1")) {
                self.assertReferenced(.functionMethodInstance("callAsFunction(_:)"))
            }
        }
    }

    func testDoesNotRetainLazyProperty() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass36")) {
                self.assertNotReferenced(.varInstance("someLazyVar"))
                self.assertNotReferenced(.varInstance("someVar"))
            }
        }
    }

    func testRetainsVoidPropertyInitializedByCall() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureSideEffectOwner")) {
                self.assertReferenced(.varInstance("instanceEffect"))
                self.assertReferenced(.varInstance("variableEffect"))
                self.assertReferenced(.varInstance("closureEffect"))
                self.assertReferenced(.varInstance("inferredEffect"))
                self.assertReferenced(.varInstance("staticReadEffect"))
                self.assertReferenced(.varInstance("globalReadEffect"))
            }
            assertReferenced(.enum("FixtureOneShot")) {
                self.assertReferenced(.varStatic("runOnce"))
            }
            assertReferenced(DeclarationDescription(kind: .varGlobal, name: "fixtureGlobalOnce", line: nil))
            assertReferenced(.enum("FixtureSideEffects")) {
                self.assertReferenced(.functionMethodStatic("runForInstance()"))
                self.assertReferenced(.functionMethodStatic("runForVariable()"))
                self.assertReferenced(.functionMethodStatic("runInClosure()"))
                self.assertReferenced(.functionMethodStatic("runForInferred()"))
                self.assertReferenced(.functionMethodStatic("runOnceForStatic()"))
                self.assertReferenced(.functionMethodStatic("runOnceForGlobal()"))
            }
        }
    }

    func testDoesNotRetainVoidPropertyWithoutInitializingCall() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureLazyEffectOwner")) {
                self.assertNotReferenced(.varStatic("staticEffect"))
                self.assertNotReferenced(.varInstance("lazyEffect"))
                self.assertNotReferenced(.varInstance("lazyReadEffect"))
                self.assertNotReferenced(.varInstance("literalEffect"))
                self.assertAssignOnlyProperty(.varInstance("unassignedEffect"))
                self.assertNotReferenced(.varInstance("unreadValue"))
                self.assertNotReferenced(.varInstance("computedEffect"))
            }
            assertNotReferenced(DeclarationDescription(kind: .varGlobal, name: "fixtureGlobalEffect", line: nil))
            // Nothing calls the helpers, so the whole enum is unused.
            assertNotReferenced(.enum("FixtureLazyEffects"))
        }
    }

    func testRetainsDynamicMemberLookupSubscript() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct7")) {
                self.assertReferenced(.functionSubscript("subscript(dynamicMember:)"))
                self.assertNotReferenced(.functionSubscript("subscript(_:)"))
            }
        }
    }

    func testRetainsDynamicMemberLookupSubscriptInExternalTypeExtension() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionEnum("AttributeDynamicLookup")) {
                self.assertReferenced(.functionSubscript("subscript(dynamicMember:)"))
            }
        }
    }

    func testRetainsCodableProperties() {
        analyze(
            retainPublic: true,
            retainCodableProperties: false,
            retainAssignOnlyProperties: false
        ) {
            assertReferenced(.struct("FixtureStruct14")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertAssignOnlyProperty(.varInstance("unused"))
            }
        }

        analyze(
            retainPublic: true,
            retainCodableProperties: true
        ) {
            assertReferenced(.struct("FixtureStruct14")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertReferenced(.varInstance("unused"))
                self.assertNotAssignOnlyProperty(.varInstance("unused"))
            }
        }
    }

    func testRetainsEncodableProperties() {
        analyze(
            retainPublic: true,
            retainEncodableProperties: false,
            retainAssignOnlyProperties: false
        ) {
            assertReferenced(.struct("FixtureStruct15")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertAssignOnlyProperty(.varInstance("unused"))
            }
        }

        analyze(
            retainPublic: true,
            retainEncodableProperties: true
        ) {
            assertReferenced(.struct("FixtureStruct15")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertReferenced(.varInstance("unused"))
                self.assertNotAssignOnlyProperty(.varInstance("unused"))
            }
        }
    }

    func testRetainsEquatableProperties() {
        analyze(
            retainPublic: true,
            retainEquatableProperties: false,
            retainAssignOnlyProperties: false
        ) {
            assertReferenced(.struct("FixtureStruct222")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertAssignOnlyProperty(.varInstance("unused"))
            }
        }

        analyze(
            retainPublic: true,
            retainEquatableProperties: true
        ) {
            for name in ["FixtureStruct222", "FixtureStruct223", "FixtureStruct222Comparable", "FixtureStruct222Refining"] {
                assertReferenced(.struct(name)) {
                    self.assertNotReferenced(.functionConstructor("init(unused:)"))
                    self.assertReferenced(.varInstance("unused"))
                    self.assertNotAssignOnlyProperty(.varInstance("unused"))
                }
            }

            assertReferenced(.class("FixtureClass222")) {
                self.assertAssignOnlyProperty(.varInstance("unused"))
            }
        }
    }

    func testRetainsHashableProperties() {
        analyze(
            retainPublic: true,
            retainHashableProperties: false,
            retainAssignOnlyProperties: false
        ) {
            assertReferenced(.struct("FixtureStruct224")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertAssignOnlyProperty(.varInstance("unused"))
            }
        }

        analyze(
            retainPublic: true,
            retainHashableProperties: true
        ) {
            assertReferenced(.struct("FixtureStruct224")) {
                self.assertNotReferenced(.functionConstructor("init(unused:)"))
                self.assertReferenced(.varInstance("unused"))
                self.assertNotAssignOnlyProperty(.varInstance("unused"))
            }
        }
    }

    func testRetainsFilesOption() {
        analyze(retainFiles: [testFixturePath.string]) {
            assertReferenced(.class("FixtureClass100"))
        }

        analyze(retainFiles: []) {
            assertNotReferenced(.class("FixtureClass100"))
        }
    }

    func testMainActorAnnotation() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass132")) {
                self.assertReferenced(.functionConstructor("init(value:)"))
            }
            assertReferenced(.class("FixtureClass133"))
        }
    }

    /// https://github.com/swiftlang/swift/issues/64686
    /// https://github.com/peripheryapp/periphery/issues/264
    func testSelfReferencedConstructor() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct3")) {
                self.assertReferenced(.functionConstructor("init(value:)"))
            }
            assertReferenced(.struct("FixtureStruct4")) {
                self.assertReferenced(.functionConstructor("init(value:)"))
            }
            assertReferenced(.struct("FixtureStruct5")) {
                self.assertNotReferenced(.functionConstructor("init(value:)"))
            }
        }
    }

    /// https://github.com/swiftlang/swift/issues/56541
    func testStaticMemberUsedAsSubscriptKey() {
        analyze(retainPublic: true) {
            assertReferenced(.enum("FixtureEnum128")) {
                self.assertReferenced(.varStatic("someVar"))
            }
        }
    }

    func testRetainsPropertyUsedAsDictionaryKey() throws {
        #if compiler(<6.2)
            // The index store of older toolchains records no read of the key property.
            throw XCTSkip("needs the index store of Swift 6.2 or later")
        #endif
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct1200")) {
                self.assertReferenced(.varInstance("path"))
                self.assertNotAssignOnlyProperty(.varInstance("path"))
                self.assertReferenced(.varInstance("name"))
            }
            assertReferenced(.class("FixtureClass1201")) {
                self.assertReferenced(.varInstance("identifier"))
                self.assertNotAssignOnlyProperty(.varInstance("identifier"))
            }
            assertReferenced(.class("FixtureClass1203")) {
                self.assertReferenced(.varInstance("key"))
                self.assertNotAssignOnlyProperty(.varInstance("key"))
            }
        }
    }

    func testRetainsDeclarationsWithConfiguredAttributes() {
        analyze(retainPublic: true, retainAssignOnlyProperties: true) {
            assertReferenced(.class("FixtureClass1301")) {
                self.assertNotReferenced(.varInstance("wrapped"))
                self.assertNotReferenced(.varInstance("plain"))
                self.assertNotReferenced(.functionMethodInstance("tagged()"))
                self.assertNotReferenced(.functionMethodInstance("untagged()"))
            }
        }

        analyze(retainPublic: true, retainAssignOnlyProperties: true, retainAttributes: ["@FixtureStruct1300Wrapper", "discardableResult"]) {
            assertReferenced(.class("FixtureClass1301")) {
                self.assertReferenced(.varInstance("wrapped"))
                self.assertReferenced(.functionMethodInstance("tagged()"))
                self.assertNotReferenced(.varInstance("plain"))
                self.assertNotReferenced(.functionMethodInstance("untagged()"))
            }
        }

        analyze(retainPublic: true, retainAssignOnlyProperties: true, retainAttributes: ["FixtureStruct1300Wrapper:var", "discardableResult:var.instance"]) {
            assertReferenced(.class("FixtureClass1301")) {
                self.assertReferenced(.varInstance("wrapped"))
                self.assertNotReferenced(.functionMethodInstance("tagged()"))
            }
        }

        analyze(retainPublic: true, retainAssignOnlyProperties: true, retainAttributes: ["discardableResult:function.method"]) {
            assertReferenced(.class("FixtureClass1301")) {
                self.assertReferenced(.functionMethodInstance("tagged()"))
                self.assertNotReferenced(.varInstance("wrapped"))
            }
        }
    }

    #if os(macOS)
        func testDetectsUnusedAssetCatalogColors() {
            let generatedSymbols = FixturesProjectPath.appending("Sources/RetentionFixtures/AssetCatalogs/GeneratedAssetSymbols.swift")
            let catalog = FixturesProjectPath.appending("AssetCatalogs/FixtureAssets.xcassets")

            func assetCatalogResults(_ results: [ScanResult]) -> [(Declaration, AssetCatalogSymbol)] {
                results.compactMap { result in
                    guard case let .unusedAssetCatalogSymbol(symbol) = result.annotation else { return nil }

                    return (result.declaration, symbol)
                }
            }

            let xib = FixturesProjectPath.appending("AssetCatalogs/FixtureView.xib")
            let results = analyze(retainPublic: true, additionalFilesToIndex: [generatedSymbols], xibPaths: [xib], detectUnusedAssetCatalogColors: true) {
                assertReferenced(.struct("FixtureStruct1400"))
            }
            let colors = assetCatalogResults(results)

            XCTAssertEqual(colors.map(\.1), [
                AssetCatalogSymbol(kind: .color, assetName: "FixtureUnusedColor", assetPaths: [catalog.appending("FixtureUnusedColor.colorset")]),
            ])
            // FixtureNamedColor is used by name from Swift, FixtureXibColor from a xib, AccentColor as the default global accent color.
            XCTAssertEqual(colors.first?.0.name, "fixtureUnusedColor")
            XCTAssertEqual(colors.first?.0.parent?.name, "ColorResource")
            XCTAssertEqual(results.filter { $0.declaration.location.file.path == generatedSymbols }.count, 1, "only the unused color is reported from the generated file")

            let defaultResults = analyze(retainPublic: true, additionalFilesToIndex: [generatedSymbols]) {
                assertReferenced(.struct("FixtureStruct1400"))
            }

            XCTAssertTrue(assetCatalogResults(defaultResults).isEmpty)
        }
    #endif

    func testRetainsSynthesizedUses() {
        analyze(retainPublic: true, retainSynthesizedUses: false) {
            assertReferenced(.struct("FixtureStruct1210")) {
                self.assertAssignOnlyProperty(.varInstance("id"))
                self.assertAssignOnlyProperty(.varInstance("name"))
                self.assertAssignOnlyProperty(.varInstance("nested"))
            }
            assertReferenced(.struct("FixtureStruct1211")) {
                self.assertAssignOnlyProperty(.varInstance("value"))
            }
            assertReferenced(.struct("FixtureStruct1212")) {
                self.assertAssignOnlyProperty(.varInstance("described"))
            }
            assertReferenced(.struct("FixtureStruct1213")) {
                self.assertAssignOnlyProperty(.varInstance("interpolated"))
            }
            assertReferenced(.struct("FixtureStruct1214")) {
                self.assertAssignOnlyProperty(.varInstance("annotated"))
            }
            assertReferenced(.class("FixtureClass1217")) {
                self.assertAssignOnlyProperty(.varInstance("dumped"))
            }
        }

        analyze(retainPublic: true, retainSynthesizedUses: true) {
            assertReferenced(.struct("FixtureStruct1210")) {
                self.assertReferenced(.varInstance("id"))
                self.assertReferenced(.varInstance("name"))
                self.assertReferenced(.varInstance("nested"))
                self.assertNotReferenced(.varInstance("computed"))
            }
            assertReferenced(.struct("FixtureStruct1211")) {
                self.assertReferenced(.varInstance("value"))
            }
            assertReferenced(.struct("FixtureStruct1212")) {
                self.assertReferenced(.varInstance("described"))
            }
            assertReferenced(.struct("FixtureStruct1213")) {
                self.assertReferenced(.varInstance("interpolated"))
            }
            assertReferenced(.struct("FixtureStruct1214")) {
                self.assertReferenced(.varInstance("annotated"))
            }
            assertReferenced(.struct("FixtureStruct1215")) {
                self.assertAssignOnlyProperty(.varInstance("custom"))
            }
            assertReferenced(.class("FixtureClass1216")) {
                self.assertAssignOnlyProperty(.varInstance("printed"))
            }
            assertReferenced(.class("FixtureClass1217")) {
                self.assertReferenced(.varInstance("dumped"))
            }
            assertReferenced(.struct("FixtureStruct1218")) {
                self.assertAssignOnlyProperty(.varInstance("unused"))
            }
        }
    }

    func testRetainsDynamicReplacement() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct8")) {
                self.assertReferenced(.functionMethodStatic("originalStaticMethod()"))
                self.assertReferenced(.functionMethodStatic("replacementStaticMethod()"))

                self.assertReferenced(.functionMethodInstance("originalMethod()"))
                self.assertReferenced(.functionMethodInstance("replacementMethod()"))

                self.assertReferenced(.varInstance("originalProperty"))
                self.assertReferenced(.varInstance("replacementProperty"))

                self.assertReferenced(.functionSubscript("subscript(original:)"))
                self.assertReferenced(.functionSubscript("subscript(replacement:)"))
            }
        }
    }
}
