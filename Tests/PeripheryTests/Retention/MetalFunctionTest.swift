#if os(macOS)
    @testable import PeripheryKit
    import SourceGraph
    import SystemPackage
    @testable import TestShared
    import XCTest

    final class MetalFunctionTest: FixtureSourceGraphTestCase {
        private let fixtureRoot = FixturesProjectPath.appending("Sources/MetalFunctionFixtures")

        func testDetectsUnusedMetalFunctions() {
            let results = analyze(detectUnusedMetalFunctions: true, projectRoot: fixtureRoot) {
                assertReferenced(.metalFunction("fixtureUsedKernel"))
                assertReferenced(.metalFunction("fixtureSpecializedVertex"))
                assertReferenced(.metalFunction("fixtureDescriptorVisible"))
                assertNotReferenced(.metalFunction("fixtureUnusedFragment"))
                assertNotReferenced(.metalFunction("fixtureUnusedVisible"))
                assertNotReferenced(.metalFunction("fixtureUnusedStitchable"))
                assertNotReferenced(.metalFunction("fixtureDynamicKernel"))
                assertNotIndexed(.metalFunction("fixtureHelper"))
                assertNotIndexed(.metalFunction("fixtureCommentedKernel"))
                assertNotIndexed(.metalFunction("fixtureConditionalKernel"))
            }

            XCTAssertEqual(unusedMetalFunctions(results), [
                "fixtureDynamicKernel", "fixtureUnusedFragment", "fixtureUnusedStitchable", "fixtureUnusedVisible",
            ])

            // A function of a conditional block is known: naming it is not reported.
            let missing = results.filter {
                if case .missingMetalFunction = $0.annotation {
                    true
                } else {
                    false
                }
            }
            XCTAssertEqual(missing.map(\.declaration.name), ["fixtureMissingFunction"])
            XCTAssertEqual(missing.first?.declaration.location.file.path, testFixturePath)
            XCTAssertEqual(missing.first?.declaration.location.line, 7)
            XCTAssertEqual(missing.first?.declaration.usrs, ["metal-missing:testDetectsUnusedMetalFunctions.swift:fixtureMissingFunction"])
        }

        func testRetainsStitchableFunctionsWithRetainPublic() {
            let results = analyze(retainPublic: true, detectUnusedMetalFunctions: true, projectRoot: fixtureRoot) {
                assertReferenced(.metalFunction("fixtureUsedKernel"))
                assertReferenced(.metalFunction("fixtureUnusedStitchable"))
                assertReferenced(.metalFunction("fixtureUnusedVisible"))
                assertReferenced(.metalFunction("fixtureDescriptorVisible"))
                assertNotReferenced(.metalFunction("fixtureUnusedFragment"))
                assertNotReferenced(.metalFunction("fixtureSpecializedVertex"))
            }

            XCTAssertEqual(unusedMetalFunctions(results), [
                "fixtureDynamicKernel", "fixtureSpecializedVertex", "fixtureUnusedFragment",
            ])
        }

        func testRetainsMetalFunctionCalledThroughShaderLibraryMember() {
            let results = analyze(detectUnusedMetalFunctions: true, projectRoot: fixtureRoot) {
                assertReferenced(.metalFunction("fixtureUnusedStitchable"))
                assertReferenced(.metalFunction("fixtureUnusedVisible"))
                assertReferenced(.metalFunction("fixtureUnusedFragment"))
                assertReferenced(.metalFunction("fixtureSpecializedVertex"))
                assertNotReferenced(.metalFunction("fixtureUsedKernel"))
            }

            XCTAssertEqual(unusedMetalFunctions(results), [
                "fixtureDescriptorVisible", "fixtureDynamicKernel", "fixtureUsedKernel",
            ])
        }

        func testRetainsMetalFunctionCalledThroughShaderLibraryValue() {
            let results = analyze(detectUnusedMetalFunctions: true, projectRoot: fixtureRoot) {
                assertReferenced(.metalFunction("fixtureUnusedStitchable"))
                assertReferenced(.metalFunction("fixtureUnusedVisible"))
                assertReferenced(.metalFunction("fixtureUnusedFragment"))
                assertReferenced(.metalFunction("fixtureSpecializedVertex"))
                assertReferenced(.metalFunction("fixtureDescriptorVisible"))
                assertNotReferenced(.metalFunction("fixtureUsedKernel"))
                assertNotReferenced(.metalFunction("fixtureDynamicKernel"))
            }

            XCTAssertEqual(unusedMetalFunctions(results), ["fixtureDynamicKernel", "fixtureUsedKernel"])
        }

        func testRetainsEveryFunctionForANonLiteralName() {
            let results = analyze(retainPublic: true, detectUnusedMetalFunctions: true, projectRoot: fixtureRoot) {
                assertReferenced(.metalFunction("fixtureUnusedFragment"))
                assertReferenced(.metalFunction("fixtureDynamicKernel"))
            }

            XCTAssertEqual(unusedMetalFunctions(results), [])
            XCTAssertFalse(results.contains {
                if case .missingMetalFunction = $0.annotation {
                    true
                } else {
                    false
                }
            })
        }

        func testDoesNotReportMissingFunctionsWhenALibraryIsCompiledAtRunTime() {
            let results = analyze(retainPublic: true, detectUnusedMetalFunctions: true, projectRoot: fixtureRoot) {
                assertNotReferenced(.metalFunction("fixtureUsedKernel"))
                assertNotReferenced(.metalFunction("fixtureUnusedFragment"))
            }

            XCTAssertFalse(results.contains {
                if case .missingMetalFunction = $0.annotation {
                    true
                } else {
                    false
                }
            })
            XCTAssertTrue(unusedMetalFunctions(results).contains("fixtureUsedKernel"))
            XCTAssertTrue(unusedMetalFunctions(results).contains("fixtureUnusedFragment"))
        }

        func testDetectsNothingWithoutTheOption() {
            let results = analyze(retainPublic: true, projectRoot: fixtureRoot) {
                assertNotIndexed(.metalFunction("fixtureUnusedFragment"))
            }

            XCTAssertFalse(results.contains { $0.declaration.kind == .metalFunction })
        }

        // MARK: - Private

        private func unusedMetalFunctions(_ results: [ScanResult]) -> [String] {
            results
                .filter { $0.declaration.kind == .metalFunction && {
                    if case .unused = $0 {
                        true
                    } else {
                        false
                    }
                }($0.annotation) }
                .map(\.declaration.name)
                .sorted()
        }
    }
#endif
