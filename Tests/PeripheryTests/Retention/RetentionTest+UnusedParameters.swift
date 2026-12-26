@testable import TestShared
import XCTest

extension RetentionTest {
    func testRetainsParamUsedInOverriddenMethod() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass101Base")) {
                // Not used and not overridden.
                self.assertReferenced(.functionMethodInstance("func1(param:)")) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // The param is used.
                self.assertReferenced(.functionMethodInstance("func2(param:)")) {
                    self.assertUsedParameter("param")
                }

                // Used in override.
                self.assertReferenced(.functionMethodInstance("func3(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }

                // Used in override.
                // func4(param: String)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 14)) {
                    self.assertReferenced(.varParameter("param"))
                }

                // Not used in any function.
                // func4(param: Int)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 17)) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Not used in any function.
                self.assertReferenced(.functionMethodInstance("func5(param:)")) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Overridden in multiple subclass branches.
                self.assertReferenced(.functionMethodInstance("func7(param1:param2:)")) {
                    self.assertReferenced(.varParameter("param1"))
                    self.assertNotReferenced(.varParameter("param2"))
                }
            }

            assertReferenced(.class("FixtureClass101Subclass1")) {
                // Used in base.
                self.assertReferenced(.functionMethodInstance("func2(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }

                // The param is used.
                self.assertReferenced(.functionMethodInstance("func3(param:)")) {
                    self.assertUsedParameter("param")
                }

                // Not used in any function.
                // func4(param: Int)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 36)) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Overridden in multiple subclass branches.
                self.assertReferenced(.functionMethodInstance("func7(param1:param2:)")) {
                    self.assertUsedParameter("param1")
                    self.assertNotReferenced(.varParameter("param2"))
                }
            }

            assertReferenced(.class("FixtureClass101Subclass2")) {
                // The param is used.
                // func4(param: String)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 44)) {
                    self.assertUsedParameter("param")
                }

                // Not used in any function.
                // func4(param: Int)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 48)) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Not used in any function.
                self.assertReferenced(.functionMethodInstance("func5(param:)")) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Overridden in multiple subclass branches.
                self.assertReferenced(.functionMethodInstance("func7(param1:param2:)")) {
                    self.assertReferenced(.varParameter("param1"))
                    self.assertNotReferenced(.varParameter("param2"))
                }
            }

            assertReferenced(.class("FixtureClass101Subclass3")) {
                // Overridden in multiple subclass branches.
                self.assertReferenced(.functionMethodInstance("func7(param1:param2:)")) {
                    self.assertReferenced(.varParameter("param1"))
                    self.assertNotReferenced(.varParameter("param2"))
                }
            }

            assertReferenced(.class("FixtureClass101InheritForeignBase")) {
                // Overrides foreign function.
                self.assertReferenced(.functionMethodInstance("isEqual(_:)")) {
                    self.assertReferenced(.varParameter("object"))
                }
            }

            assertReferenced(.class("FixtureClass101InheritForeignSubclass1")) {
                // Overrides foreign function.
                self.assertReferenced(.functionMethodInstance("isEqual(_:)")) {
                    self.assertReferenced(.varParameter("object"))
                }
            }
        }
    }

    func testRetainsForeignProtocolParametersInSubclass() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass109")) {
                self.assertReferenced(.functionMethodInstance("copy(with:)")) {
                    self.assertReferenced(.varParameter("zone"))
                }
            }
            assertReferenced(.class("FixtureClass109Subclass")) {
                self.assertReferenced(.functionMethodInstance("copy(with:)")) {
                    self.assertReferenced(.varParameter("zone"))
                }
            }
        }
    }

    func testRetainsForeignProtocolParameters() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass103")) {
                self.assertReferenced(.functionConstructor("init(from:)")) {
                    self.assertReferenced(.varParameter("decoder"))
                }
            }
            assertReferenced(.class("FixtureClass103")) {
                self.assertReferenced(.functionMethodInstance("encode(to:)")) {
                    self.assertReferenced(.varParameter("encoder"))
                }
            }
        }
    }

    func testRetainUnusedProtocolFuncParams() {
        analyze(
            retainPublic: true,
            retainUnusedProtocolFuncParams: true
        ) {
            assertReferenced(.protocol("FixtureProtocol107")) {
                self.assertReferenced(.functionMethodInstance("myFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.extensionProtocol("FixtureProtocol107")) {
                self.assertReferenced(.functionMethodInstance("myFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("FixtureClass107Class1")) {
                self.assertReferenced(.functionMethodInstance("myFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("FixtureClass107Class2")) {
                self.assertReferenced(.functionMethodInstance("myFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
        }
    }

    func testRetainsUnusedParametersWithoutDefault() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass1302")) {
                self.assertReferenced(.functionMethodInstance("myFunc(withoutDefault:withDefault:)")) {
                    self.assertNotReferenced(.varParameter("withoutDefault"))
                    self.assertNotReferenced(.varParameter("withDefault"))
                }
            }
        }

        analyze(retainPublic: true, retainUnusedParametersWithoutDefault: true) {
            assertReferenced(.class("FixtureClass1302")) {
                self.assertReferenced(.functionMethodInstance("myFunc(withoutDefault:withDefault:)")) {
                    self.assertReferenced(.varParameter("withoutDefault"))
                    self.assertNotReferenced(.varParameter("withDefault"))
                }
            }
        }
    }

    func testRetainsWitnessParametersOfConditionalProtocolRequirement() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureConditionalRequirement01Empty")) {
                self.assertReferenced(.functionConstructor("init(seed:)")) {
                    self.assertReferenced(.varParameter("seed"))
                }
                self.assertReferenced(.functionMethodInstance("evaluate(_:forHost:)")) {
                    self.assertReferenced(.varParameter("trust"))
                    self.assertReferenced(.varParameter("host"))
                }
            }
            assertReferenced(.class("FixtureConditionalRequirement02Empty")) {
                self.assertReferenced(.functionMethodInstance("nested(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.class("FixtureConditionalRequirement03Empty")) {
                self.assertReferenced(.functionMethodInstance("wrapped(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
        }
    }

    func testRetainsProtocolParameters() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol104")) {
                // Used in a conformance.
                self.assertReferenced(.functionMethodInstance("func1(param1:param2:)")) {
                    self.assertReferenced(.varParameter("param1"))
                }

                // Not used in any conformance.
                self.assertReferenced(.functionMethodInstance("func1(param1:param2:)")) {
                    self.assertNotReferenced(.varParameter("param2"))
                }

                // Not used in any conformance.
                self.assertReferenced(.functionMethodInstance("func2(param:)")) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Used in the extension.
                self.assertReferenced(.functionMethodInstance("func3(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }

                // Unused in extension, but used in conformance.
                // func4(param: String)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 11)) {
                    self.assertReferenced(.varParameter("param"))
                }

                // Unused.
                // func4(param: Int)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 13)) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // Used in a conformance.
                self.assertReferenced(.functionMethodStatic("func5(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }

                // Used in a override.
                self.assertReferenced(.functionMethodInstance("func6(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }

            assertReferenced(.extensionProtocol("FixtureProtocol104")) {
                // The param is used.
                self.assertReferenced(.functionMethodInstance("func3(param:)")) {
                    self.assertUsedParameter("param")
                }

                // Used in a conformance by another class.
                // func4(param: String)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 27)) {
                    self.assertReferenced(.varParameter("param"))
                }

                // Unused.
                // func4(param: Int)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 28)) {
                    self.assertNotReferenced(.varParameter("param"))
                }
            }

            assertReferenced(.class("FixtureClass104Class1")) {
                // Used in a conformance by another class.
                self.assertReferenced(.functionMethodInstance("func1(param1:param2:)")) {
                    self.assertReferenced(.varParameter("param1"))
                }

                // Not used in any conformance.
                self.assertReferenced(.functionMethodInstance("func1(param1:param2:)")) {
                    self.assertNotReferenced(.varParameter("param2"))
                }

                // Not used in any conformance.
                self.assertReferenced(.functionMethodInstance("func2(param:)")) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // The param is used.
                self.assertReferenced(.functionMethodStatic("func5(param:)")) {
                    self.assertUsedParameter("param")
                }

                // Used in a override.
                self.assertReferenced(.functionMethodInstance("func6(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }

                // The param is explicitly ignored.
                self.assertReferenced(.functionMethodInstance("func7(_:)")) {
                    self.assertUsedParameter("_")
                }
            }

            assertReferenced(.class("FixtureClass104Class2")) {
                // The param is used.
                self.assertReferenced(.functionMethodInstance("func1(param1:param2:)")) {
                    self.assertUsedParameter("param1")
                }

                // Not used in any conformance.
                self.assertReferenced(.functionMethodInstance("func1(param1:param2:)")) {
                    self.assertNotReferenced(.varParameter("param2"))
                }

                // Not used in any conformance.
                self.assertReferenced(.functionMethodInstance("func2(param:)")) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // The param is used.
                // func4(param: String)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 50)) {
                    self.assertUsedParameter("param")
                }

                // Unused.
                // func4(param: Int)
                self.assertReferenced(.functionMethodInstance("func4(param:)", line: 54)) {
                    self.assertNotReferenced(.varParameter("param"))
                }

                // The param is used.
                self.assertReferenced(.functionMethodStatic("func5(param:)")) {
                    self.assertUsedParameter("param")
                }

                // Used in a override.
                self.assertReferenced(.functionMethodInstance("func6(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }

                // The param is explicitly ignored.
                self.assertReferenced(.functionMethodInstance("func7(_:)")) {
                    self.assertUsedParameter("_")
                }
            }

            assertReferenced(.class("FixtureClass104Class3")) {
                // The param is used.
                self.assertReferenced(.functionMethodInstance("func6(param:)")) {
                    self.assertUsedParameter("param")
                }
            }
        }
    }

    func testRetainsOpenClassParameters() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass112")) {
                self.assertReferenced(.functionMethodInstance("doSomething(with:)")) {
                    self.assertReferenced(.varParameter("value"))
                }
            }
        }
    }

    func testIgnoreUnusedParamInUnusedFunction() {
        analyze {
            assertNotReferenced(.class("FixtureClass105"))
        }
    }

    func testRetainsFunctionParametersOnProtocolMembersImplementedByExternalType() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol125")) {
                self.assertReferenced(.functionMethodInstance("object(forKey:)")) {
                    self.assertReferenced(.varParameter("key"))
                }
            }
        }
    }

    func testRetainsFunctionParametersOnUnimplementedProtocolMembers() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol126")) {
                self.assertReferenced(.functionMethodInstance("unimplementedFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
            assertReferenced(.extensionProtocol("FixtureProtocol126")) {
                self.assertReferenced(.functionMethodInstance("unimplementedFunc(param:)")) {
                    self.assertReferenced(.varParameter("param"))
                }
            }
        }
    }

    func testCustomConstructorWithLiteral() {
        analyze(retainPublic: true) {
            assertReferenced(.extensionStruct("Array")) {
                self.assertReferenced(.functionConstructor("init(title:)"))
            }
        }
    }

    func testRetainsInitializerCalledOnTypeAlias() {
        // Resolved by https://github.com/swiftlang/swift/commit/178d6c315dcce9d1110bb23ad905dffaf28c2c3b // gitleaks:allow
        guard Self.swiftVersion.version.isVersion(greaterThan: "6.2.4") else {
            return
        }

        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass219")) {
                self.assertReferenced(.functionConstructor("init(foo:)"))
            }
        }
    }

    func testDoesNotRetainSPIMembers() {
        analyze(retainPublic: true, noRetainSPI: ["STP"]) {
            assertReferenced(.class("FixtureClass220")) {
                self.assertReferenced(.functionMethodInstance("publicFunc()"))
                self.assertNotReferenced(.functionMethodInstance("stpSpiFunc()"))
                self.assertReferenced(.functionMethodInstance("otherSpiFunc()"))
            }
            assertNotReferenced(.struct("FixtureStruct220"))
            assertReferenced(.struct("FixtureStruct221"))
        }
    }
}
