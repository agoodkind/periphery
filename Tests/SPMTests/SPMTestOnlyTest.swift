import Configuration
@testable import PeripheryKit
import SourceGraph
import SystemPackage
@testable import TestShared
import XCTest

/// `report_test_only` on a package whose executable target `App` is tested by `AppTests`.
final class SPMTestOnlyTest: SPMSourceGraphTestCase {
    override static func setUp() {
        super.setUp()
        build(projectPath: FixturesProjectPath.appending("TestOnlyProject"))
    }

    private static let projectPath = FixturesProjectPath.appending("TestOnlyProject")

    /// - Parameter lookups: Reads the String Catalogs of `Strings`, as owned by `App` and `AppTests`, and the Metal
    ///   functions of `Shaders`, which lie outside the targets so that the package builds on every platform.
    /// - Parameter assetColors: Analyzes the asset colors of `Sources/App/GeneratedAssetSymbols.swift`.
    private func scan(
        reportTestOnly: Bool,
        explain: [String] = [],
        platformConditionalRetention: Bool = false,
        lookups: Bool = false,
        synthesizedUses: Bool = false,
        assetColors: Bool = false
    ) {
        let configuration = Configuration()
        configuration.apply(\.$reportTestOnly, reportTestOnly)
        configuration.apply(\.$detectUnusedAssetCatalogColors, assetColors)
        configuration.apply(\.$disablePlatformConditionalRetention, !platformConditionalRetention)
        configuration.apply(\.$retainSynthesizedUses, synthesizedUses)
        configuration.explain = explain
        if lookups {
            configuration.apply(\.$detectUnusedMetalFunctions, true)
            configuration.projectRoot = Self.projectPath
        }
        let xcStringsModules: [FilePath: Set<String>] = lookups ? [
            Self.projectPath.appending("Strings/Probe.xcstrings"): ["App"],
            Self.projectPath.appending("Strings/ProbeTests.xcstrings"): ["AppTests"],
        ] : [:]
        // The type the generated asset symbols extend comes from the SDK, outside the index, so the extensions are not
        // folded into it.
        let sourceFiles = assetColors
            ? Self.plan.sourceFiles.keys.map(\.path).filter { !$0.string.contains("/Sources/AssetSupport/") }
            : nil
        index(sourceFiles: sourceFiles, xcStringsModules: xcStringsModules, configuration: configuration)
    }

    /// The results located in the String Catalogs and the Metal file of the fixture, as kind and name.
    private var lookupResults: [String] {
        Self.results.filter { result in
            ["Strings/Probe.xcstrings", "Strings/ProbeTests.xcstrings", "Shaders/Probe.metal"].contains {
                result.declaration.location.file.path.string.hasSuffix($0)
            }
        }.map { "\($0.annotation.name) \($0.declaration.name)" }.sorted()
    }

    private func lookupDeclaration(named name: String, inFileEndingWith suffix: String) throws -> Declaration {
        try XCTUnwrap(indexedDeclaration(named: name, inFileEndingWith: suffix))
    }

    private var testOnlyResults: [ScanResult] {
        Self.results.filter { result in
            if case .testOnly = result.annotation {
                return true
            }
            return false
        }
    }

    /// The test-only results as `Parent.name`, or `name` for a top-level declaration.
    private func qualifiedNames(of results: [ScanResult]) -> [String] {
        results.map { result in
            [result.declaration.parent?.name, result.declaration.name].compactMap(\.self).joined(separator: ".")
        }.sorted()
    }

    private var testOnlyNames: [String] {
        Self.results.compactMap { result in
            if case .testOnly = result.annotation {
                return result.declaration.name
            }
            return nil
        }.sorted()
    }

    /// The results other than `testOnly`, as kind, name and location.
    private var otherResults: [String] {
        Self.results.compactMap { result in
            if case .testOnly = result.annotation {
                return nil
            }
            return "\(result.annotation.name) \(result.declaration.name) \(result.declaration.location)"
        }.sorted()
    }

    /// The results located in the file whose path ends with the given suffix, as kind and `Parent.name` or `name`.
    private func results(inFileEndingWith suffix: String) -> [String] {
        Self.results.filter { $0.declaration.location.file.path.string.hasSuffix(suffix) }.map { result in
            let name = [result.declaration.parent?.name, result.declaration.name].compactMap(\.self).joined(separator: ".")
            return "\(result.annotation.name) \(name)"
        }.sorted()
    }

    private var probeResults: [String] {
        results(inFileEndingWith: "Sources/App/Probe.swift")
    }

    private var diagnosticsResults: [String] {
        results(inFileEndingWith: "Sources/App/Diagnostics.swift")
    }

    private func diagnosticsProperty(named name: String) throws -> Declaration {
        try XCTUnwrap(indexedDeclaration(named: name, inFileEndingWith: "Sources/App/Diagnostics.swift"))
    }

    private func probeDeclaration(named name: String) throws -> Declaration {
        try XCTUnwrap(indexedDeclaration(named: name, inFileEndingWith: "Sources/App/Probe.swift"))
    }

    /// The results located in test files, as kind, name and location.
    private var testFileResults: [String] {
        Self.results.filter(\.declaration.location.file.isTestFile).map { result in
            "\(result.annotation.name) \(result.declaration.name) \(result.declaration.location)"
        }.sorted()
    }

    func testDeclarationsUsedOnlyByTests_areTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertEqual(testOnlyNames, ["ChainEntry", "LegacyExporter", "PairingCatalog", "PlatformProbe", "SnapshotOnlyView", "describeForTests()", "resetForPlatform()", "seedValue", "usedOnlyByTests()"])
        assertReferenced(.struct("SnapshotOnlyView"))
    }

    func testDeclarationsOfTheTestTarget_keepTheResultsTheyHadWithoutTheOption() throws {
        scan(reportTestOnly: false)
        let resultsWithout = testFileResults

        scan(reportTestOnly: true)

        XCTAssertEqual(testFileResults, resultsWithout)
        XCTAssertFalse(testFileResults.contains { $0.hasPrefix("testOnly ") })
        assertReferenced(.enum("TestFixtures"))
        let helper = try XCTUnwrap(indexedDeclaration(named: "prepareForTest()"))
        XCTAssertTrue(helper.declaration.location.file.isTestFile)
        XCTAssertTrue(helper.isUsed)
    }

    func testDeclarationsUsedByTheApp_areNotTestOnly() {
        scan(reportTestOnly: true)

        let testOnly = Set(testOnlyNames)
        for name in ["AppScreen", "show()", "SharedFormatter", "format()", "Settings", "usedByApp()", "render()"] {
            XCTAssertFalse(testOnly.contains(name), name)
        }
    }

    func testDeclarationCalledInAnUncompiledBranchOfTheApp_isNotTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertFalse(testOnlyNames.contains("flushOnRelease()"))
        XCTAssertFalse(testOnlyNames.contains("CrashReporter"))
    }

    func testInitializerCalledThroughItsTypeInAnUncompiledBranchOfTheApp_isNotTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertFalse(testOnlyNames.contains("init(endpoint:transport:)"))
        XCTAssertFalse(testOnlyEntries.keys.contains { $0.name == "init(endpoint:transport:)" })
        XCTAssertFalse(testOnlyNames.contains("EventsClient"))
    }

    func testDeclarationReadInAnUncompiledBranchOfAStaticInitializerClosure_isNotTestOnly() {
        scan(reportTestOnly: true)

        for name in ["secondary", "PaletteSource", "colors", "Palette", "cachedColors", "Theme"] {
            XCTAssertFalse(testOnlyNames.contains(name), name)
        }
    }

    func testDeclarationWhoseNameIsWrittenOnlyInACompiledClauseOfTheApp_isTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertEqual(
            qualifiedNames(of: testOnlyResults).filter { $0.hasSuffix("seedValue") },
            ["SnapshotSeed.seedValue"]
        )
    }

    func testDeclarationReadInACompiledClauseOfTheApp_isNotTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertFalse(testOnlyEntries.keys.contains { $0.name == "DebugSeed" || $0.parent?.name == "DebugSeed" })
    }

    func testDeclarationWhoseNameIsWrittenInAnUncompiledClauseOfTheApp_isNotTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertFalse(testOnlyEntries.keys.contains { ["SnapshotReleaseSeed", "releaseValue"].contains($0.name) })
    }

    func testDeclarationReadInAnUncompiledBlockNestedInACompiledClauseOfTheApp_isNotTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertFalse(testOnlyEntries.keys.contains { ["NestedSeed", "nestedValue"].contains($0.name) })
    }

    func testChainOfTestOnlyDeclarations_isReportedOnItsEntryOnly() {
        scan(reportTestOnly: true)

        let reported = Set(testOnlyNames)
        XCTAssertTrue(reported.contains("ChainEntry"))
        for name in ["start()", "ChainMiddle", "step()", "ChainLeaf", "finish()"] {
            XCTAssertFalse(reported.contains(name), name)
        }
        let leaf = testOnlyEntries.first { $0.key.name == "ChainLeaf" }
        XCTAssertEqual(leaf?.value.name, "ChainEntry")
    }

    func testTypesReachedOnlyThroughTheMemberwiseInitializerOfATestOnlyType_areLinksOfItsChain() {
        scan(reportTestOnly: true)

        let reported = Set(testOnlyNames)
        XCTAssertTrue(reported.contains("PairingCatalog"))
        for name in ["all", "ColorPairing", "tokens", "ContrastLevel", "minimum", "Backdrop", "shades"] {
            XCTAssertFalse(reported.contains(name), name)
        }
        let level = testOnlyEntries.first { $0.key.name == "ContrastLevel" }
        XCTAssertEqual(level?.value.name, "PairingCatalog")
    }

    func testMembersReachedOnlyThroughTheMemberwiseInitializerOfAnUnusedType_areNotTestOnly() {
        scan(reportTestOnly: true)

        XCTAssertFalse(testOnlyEntries.keys.contains { ["UnusedRecord", "stamp", "RecordStamp"].contains($0.name) })
    }

    func testWitnessOfATestOnlyRequirement_isReportedOnTheRequirement() {
        scan(reportTestOnly: true)

        XCTAssertEqual(
            qualifiedNames(of: testOnlyResults).filter { $0.hasSuffix("describeForTests()") },
            ["Describing.describeForTests()"]
        )
        let witness = testOnlyEntries.first { $0.key.name == "describeForTests()" && $0.key.parent?.name == "Report" }
        XCTAssertEqual(witness?.value.parent?.name, "Describing")
    }

    func testExcludedEntry_hidesItsChain() throws {
        scan(reportTestOnly: true)
        let configuration = Configuration()
        configuration.apply(\.$reportExclude, [.pattern("**/ExcludedEntry.swift")])

        let filtered = try OutputDeclarationFilter(configuration: configuration, logger: Self.logger).filter(testOnlyResults, with: nil)

        let names = Set(qualifiedNames(of: filtered))
        for name in ["LegacyExporter", "LegacyExporter.export()", "LegacyEncoder", "LegacyEncoder.encode()"] {
            XCTAssertFalse(names.contains(name), name)
        }
        XCTAssertTrue(names.contains("ChainEntry"))
    }

    func testExplanationOfAChainLink_namesItsReportedEntry() {
        scan(reportTestOnly: true, explain: ["ChainLeaf", "ChainEntry"])

        let leaf = explanation(of: "ChainLeaf")
        XCTAssertTrue(leaf.contains("is test-only, reported on the entry of its chain, ChainEntry (struct at "), leaf)
        XCTAssertTrue(leaf.contains("only code in test files uses it, through the reference chain:"), leaf)
        XCTAssertTrue(leaf.contains("ChainMiddle.step() (function at "), leaf)

        let entry = explanation(of: "ChainEntry")
        XCTAssertTrue(entry.contains("ChainEntry (struct at "), entry)
        XCTAssertTrue(entry.contains(") is test-only: only code in test files uses it, through the reference chain:"), entry)
    }

    func testDeclarationNamedOnlyInAPlatformConditionalOfATestFile_isTestOnly() {
        scan(reportTestOnly: true, platformConditionalRetention: true)

        XCTAssertEqual(probeResults, ["testOnly DeviceGate.resetForPlatform()", "testOnly PlatformProbe"])
    }

    func testDeclarationNamedOnlyInAPlatformConditionalOfATestFile_explainsItsRetentionForTests() {
        scan(reportTestOnly: true, explain: ["PlatformProbe"], platformConditionalRetention: true)

        let probe = explanation(of: "PlatformProbe")
        XCTAssertFalse(probe.contains("reason not recorded"), probe)
        XCTAssertTrue(probe.contains(") is test-only: only code in test files uses it, through the reference chain:"), probe)
        XCTAssertTrue(probe.contains("PlatformConditionalRetainer, its name is written in a platform conditional `#if` block of "), probe)
        XCTAssertTrue(probe.contains("Tests/AppTests/AppTests.swift, only in test files, so the app does not use it through this retention"), probe)
    }

    func testDeclarationNamedInAPlatformConditionalOfTheAppToo_isNotTestOnly() throws {
        scan(reportTestOnly: true, platformConditionalRetention: true)

        XCTAssertFalse(probeResults.contains { $0.contains("SharedProbe") }, "\(probeResults)")
        let probe = try probeDeclaration(named: "SharedProbe")
        XCTAssertTrue(isRetained(probe))
        XCTAssertFalse(retainedForTestsOnly.contains(probe))
    }

    func testDeclarationNamedOnlyInAPlatformConditionalOfATestFile_withoutTheOption_isRetained() throws {
        scan(reportTestOnly: false, platformConditionalRetention: true)

        XCTAssertEqual(probeResults, [])
        XCTAssertTrue(retainedForTestsOnly.isEmpty)
        XCTAssertTrue(try isRetained(probeDeclaration(named: "PlatformProbe")))
        XCTAssertTrue(try isRetained(probeDeclaration(named: "resetForPlatform()")))
    }

    func testLocalizedStringKeyUsedOnlyByTests_isTestOnly() throws {
        scan(reportTestOnly: true, lookups: true)

        XCTAssertEqual(lookupResults.filter { $0.contains(".key") }, ["testOnly probe.test.key"])
        let key = try lookupDeclaration(named: "probe.test.key", inFileEndingWith: "Strings/Probe.xcstrings")
        XCTAssertTrue(retainedForTestsOnly.contains(key))
    }

    func testLocalizedStringKeyUsedByTheAppToo_isNotTestOnly() throws {
        scan(reportTestOnly: true, lookups: true)

        for name in ["probe.app.key", "probe.shared.key"] {
            let key = try lookupDeclaration(named: name, inFileEndingWith: "Strings/Probe.xcstrings")
            XCTAssertTrue(isRetained(key), name)
            XCTAssertFalse(retainedForTestsOnly.contains(key), name)
        }
    }

    func testLocalizedStringKeyOfACatalogueOfTheTestTarget_isNotTestOnly() throws {
        scan(reportTestOnly: true, lookups: true)

        XCTAssertFalse(lookupResults.contains { $0.hasSuffix("probe.fixture.key") }, "\(lookupResults)")
        let key = try lookupDeclaration(named: "probe.fixture.key", inFileEndingWith: "Strings/ProbeTests.xcstrings")
        XCTAssertTrue(key.location.file.isTestFile)
        XCTAssertTrue(isRetained(key))
    }

    func testMetalFunctionNamedOnlyByTests_isTestOnly() throws {
        scan(reportTestOnly: true, lookups: true)

        XCTAssertEqual(lookupResults.filter { $0.contains("Kernel") }, ["testOnly testKernel"])
        let function = try lookupDeclaration(named: "testKernel", inFileEndingWith: "Shaders/Probe.metal")
        XCTAssertEqual(function.location.line, 12)
        XCTAssertTrue(retainedForTestsOnly.contains(function))
        for name in ["appKernel", "sharedKernel"] {
            let function = try lookupDeclaration(named: name, inFileEndingWith: "Shaders/Probe.metal")
            XCTAssertTrue(isRetained(function), name)
            XCTAssertFalse(retainedForTestsOnly.contains(function), name)
        }
    }

    func testMetalFunctionNamedOnlyByTests_explainsItsRetentionForTests() {
        scan(reportTestOnly: true, explain: ["testKernel"], lookups: true)

        let function = explanation(of: "testKernel")
        XCTAssertTrue(function.contains(") is test-only: only code in test files uses it"), function)
        XCTAssertTrue(function.contains("MetalFunctionRetainer, named only by code in test files, so the app does not use it through this retention"), function)
    }

    func testLiteralsOfTests_withoutTheOption_retainAsBefore() throws {
        scan(reportTestOnly: false, lookups: true)

        XCTAssertEqual(lookupResults, [])
        XCTAssertTrue(retainedForTestsOnly.isEmpty)
        XCTAssertTrue(try isRetained(lookupDeclaration(named: "probe.test.key", inFileEndingWith: "Strings/Probe.xcstrings")))
        XCTAssertTrue(try isRetained(lookupDeclaration(named: "testKernel", inFileEndingWith: "Shaders/Probe.metal")))
    }

    private var generatedAssetResults: [String] {
        results(inFileEndingWith: "Sources/App/GeneratedAssetSymbols.swift")
    }

    func testAssetLoadedByNameOnlyByTests_isTestOnly() throws {
        scan(reportTestOnly: true, assetColors: true)

        XCTAssertEqual(generatedAssetResults, ["testOnly ColorResource.probeTest"])
        let resource = try XCTUnwrap(indexedDeclaration(named: "probeTest", inFileEndingWith: "Sources/App/GeneratedAssetSymbols.swift"))
        XCTAssertEqual(testOnlyEntries[resource], resource)
    }

    func testAssetLoadedByNameByTheAppToo_isNotTestOnly() throws {
        scan(reportTestOnly: true, assetColors: true)

        for name in ["probeApp", "probeShared"] {
            let resource = try XCTUnwrap(indexedDeclaration(named: name, inFileEndingWith: "Sources/App/GeneratedAssetSymbols.swift"))
            XCTAssertTrue(try XCTUnwrap(indexedDeclaration(named: name)).isUsed, name)
            XCTAssertNil(testOnlyEntries[resource], name)
        }
    }

    func testAssetLoadedByNameOnlyByTests_withoutTheOption_isUsed() throws {
        scan(reportTestOnly: false, assetColors: true)

        XCTAssertEqual(generatedAssetResults, [])
        XCTAssertTrue(try XCTUnwrap(indexedDeclaration(named: "probeTest")).isUsed)
    }

    func testStoredPropertiesDescribedOnlyByTests_areTestOnly() throws {
        scan(reportTestOnly: true, synthesizedUses: true)

        XCTAssertEqual(diagnosticsResults, ["testOnly CacheStats.hits", "testOnly LaunchMetrics.attempts", "testOnly LaunchMetrics.duration"])
        XCTAssertTrue(try retainedForTestsOnly.contains(diagnosticsProperty(named: "duration")))
        XCTAssertTrue(try retainedForTestsOnly.contains(diagnosticsProperty(named: "hits")))
    }

    func testStoredPropertiesDescribedByTheAppToo_areNotTestOnly() throws {
        scan(reportTestOnly: true, synthesizedUses: true)

        XCTAssertFalse(diagnosticsResults.contains { $0.contains("SessionSummary") }, "\(diagnosticsResults)")
        let screens = try diagnosticsProperty(named: "screens")
        XCTAssertTrue(isRetained(screens))
        XCTAssertFalse(retainedForTestsOnly.contains(screens))
    }

    func testStoredPropertiesDescribedOnlyByTests_explainTheirRetentionForTests() {
        scan(reportTestOnly: true, explain: ["LaunchMetrics.duration"], synthesizedUses: true)

        let duration = explanation(of: "LaunchMetrics.duration")
        XCTAssertTrue(duration.contains(") is test-only: only code in test files uses it"), duration)
        XCTAssertTrue(
            duration.contains("retained for the tests only: SynthesizedUseRetainer, retain_synthesized_uses, described through reflection only in test files, so the app does not use it through this retention"),
            duration
        )
    }

    func testStoredPropertiesDescribedOnlyByTests_withoutTheOption_areRetained() throws {
        scan(reportTestOnly: false, synthesizedUses: true)

        XCTAssertEqual(diagnosticsResults, [])
        XCTAssertTrue(retainedForTestsOnly.isEmpty)
        for name in ["duration", "attempts", "hits", "screens"] {
            XCTAssertTrue(try isRetained(diagnosticsProperty(named: name)), name)
        }
    }

    func testWithoutTheOption_nothingIsTestOnlyAndTheOtherResultsAreUnchanged() {
        scan(reportTestOnly: false)
        let resultsWithout = otherResults

        XCTAssertTrue(testOnlyNames.isEmpty)
        XCTAssertTrue(markedTestOnlyDeclarations.isEmpty)
        assertReferenced(.struct("SnapshotOnlyView"))

        scan(reportTestOnly: true)

        XCTAssertEqual(otherResults, resultsWithout)
    }
}
