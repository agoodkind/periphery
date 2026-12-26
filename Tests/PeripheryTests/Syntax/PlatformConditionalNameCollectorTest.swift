import SourceGraph
import SwiftParser
import SwiftSyntax
@testable import SyntaxAnalysis
import XCTest

final class PlatformConditionalNameCollectorTest: XCTestCase {
    private let macOS = PlatformBuildConfiguration(triple: "arm64-apple-macosx14.0")!
    private let iOSSimulator = PlatformBuildConfiguration(triple: "arm64-apple-ios18.0-simulator")!

    private func collect(_ source: String, _ configurations: [PlatformBuildConfiguration]) -> Set<String> {
        PlatformConditionalNameCollector.collect(from: Parser.parse(source: source), configurations: configurations)
    }

    func testParsesKnownTriples() throws {
        let catalyst = try XCTUnwrap(PlatformBuildConfiguration(triple: "x86_64-apple-ios17.0-macabi"))
        XCTAssertTrue(try catalyst.isActiveTargetOS(name: "iOS"))
        XCTAssertFalse(try catalyst.isActiveTargetOS(name: "macOS"))
        XCTAssertTrue(try catalyst.isActiveTargetEnvironment(name: "macCatalyst"))
        XCTAssertTrue(try catalyst.isActiveTargetArchitecture(name: "x86_64"))

        XCTAssertTrue(try macOS.isActiveTargetOS(name: "OSX"))
        XCTAssertFalse(try macOS.isActiveTargetEnvironment(name: "simulator"))
        XCTAssertTrue(try iOSSimulator.isActiveTargetEnvironment(name: "simulator"))

        let linux = try XCTUnwrap(PlatformBuildConfiguration(triple: "aarch64-unknown-linux-gnu"))
        XCTAssertTrue(try linux.isActiveTargetOS(name: "Linux"))
        XCTAssertTrue(try linux.isActiveTargetArchitecture(name: "arm64"))

        let visionOS = try XCTUnwrap(PlatformBuildConfiguration(triple: "arm64-apple-xros2.0-simulator"))
        XCTAssertTrue(try visionOS.isActiveTargetOS(name: "visionOS"))
    }

    func testRejectsTriplesWhoseConditionsAreUncertain() {
        for triple in [
            "",
            "arm64e-apple-ios18.0",
            "arm64_32-apple-watchos10.0",
            "aarch64-unknown-linux-android",
            "x86_64-unknown-windows-msvc",
            "arm64-apple-ios18.0-unknown",
            "wasm32-unknown-wasi",
        ] {
            XCTAssertNil(PlatformBuildConfiguration(triple: triple), triple)
        }
    }

    func testThrowsForQueriesATripleCannotAnswer() {
        XCTAssertThrowsError(try macOS.isCustomConditionSet(name: "DEBUG"))
        XCTAssertThrowsError(try macOS.isActiveTargetOS(name: "Fuchsia"))
        XCTAssertThrowsError(try macOS.isActiveTargetArchitecture(name: "mips"))
        XCTAssertThrowsError(try macOS.isActiveTargetEnvironment(name: "macabi"))
    }

    func testCollectsOnlyClausesNoConfigurationCompiled() {
        let source = """
        #if os(iOS)
        iOSOnly()
        #elseif os(macOS) && !targetEnvironment(simulator)
        macOSOnly()
        #elseif (os(tvOS) || os(watchOS))
        tvOrWatchOnly()
        #else
        fallbackOnly()
        #endif
        """

        XCTAssertEqual(collect(source, [macOS]), ["iOSOnly", "tvOrWatchOnly", "fallbackOnly"])
        XCTAssertEqual(collect(source, [iOSSimulator]), ["macOSOnly", "tvOrWatchOnly", "fallbackOnly"])
        XCTAssertEqual(collect(source, [macOS, iOSSimulator]), ["tvOrWatchOnly", "fallbackOnly"])
    }

    func testCollectsEveryClauseWithoutConfiguration() {
        let source = """
        #if os(macOS)
        macOSOnly()
        #else
        otherOnly()
        #endif
        """

        XCTAssertEqual(collect(source, []), ["macOSOnly", "otherOnly"])
    }

    func testCollectsEveryClauseWhenAConditionCannotBeEvaluated() {
        for condition in [
            "FOO || os(macOS)",
            "os(macOS) || FOO",
            "canImport(AppKit)",
            "os(macOS) && swift(>=5.9)",
            "os(macOS) || compiler(>=6.0)",
            "os(macOS) || hasFeature(Embedded)",
            "os(Fuchsia) || os(macOS)",
            "os(macOS) || _endian(little)",
            "os(macOS) || targetEnvironment(macabi)",
        ] {
            let source = """
            #if \(condition)
            firstClause()
            #else
            secondClause()
            #endif
            """

            XCTAssertEqual(collect(source, [macOS]), ["firstClause", "secondClause"], condition)
        }
    }

    func testCollectsEveryClauseWhenAnElseifConditionCannotBeEvaluated() {
        let source = """
        #if os(macOS)
        macOSOnly()
        #elseif FOO
        flagOnly()
        #endif
        """

        XCTAssertEqual(collect(source, [macOS]), ["macOSOnly", "flagOnly"])
    }

    func testCollectsNestedBlocksWhole() {
        let source = """
        #if DEBUG
        #if os(macOS)
        debugMacOSOnly()
        #endif
        #endif

        #if os(macOS)
        macOSOnly()
        #if arch(arm64)
        armOnly()
        #else
        intelOnly()
        #endif
        #else
        otherOnly()
        #endif
        """

        XCTAssertEqual(collect(source, [macOS]), ["debugMacOSOnly", "armOnly", "intelOnly", "otherOnly"])
    }

    func testCollectsPostfixPlatformConditionalsOfOtherPlatforms() {
        let source = """
        let view = makeView()
            #if os(iOS)
            .iOSModifier()
            #elseif os(macOS)
            .macOSModifier()
            #endif
        """

        XCTAssertEqual(collect(source, [macOS]), ["iOSModifier"])
    }

    // MARK: - Every condition

    /// - Parameter references: the lines and UTF-8 columns of the references the index store records.
    private func collectEveryCondition(_ source: String, references: [(line: Int, column: Int)]) -> Set<String> {
        let syntax = Parser.parse(source: source)
        let file = SourceFile(path: "/Source.swift", modules: [])

        return PlatformConditionalNameCollector.collectEveryCondition(
            from: syntax,
            file: file,
            locationConverter: SourceLocationConverter(fileName: "/Source.swift", tree: syntax),
            referenceLocations: Set(references.map { Location(file: file, line: $0.line, column: $0.column) })
        )
    }

    private let nestedSource = """
    outside()
    #if DEBUG
    debugOnly()
    #if FLAG
    flagOnly()
    #else
    noFlagOnly()
    #endif
    #else
    releaseOnly()
    #endif
    """

    func testEveryCondition_collectsClausesWithoutIndexedReferenceWhole() {
        // The flags of nested conditions are parsed as references too.
        let names: Set = ["debugOnly", "FLAG", "flagOnly", "noFlagOnly", "releaseOnly"]

        XCTAssertEqual(collectEveryCondition(nestedSource, references: []), names)
        XCTAssertEqual(collectEveryCondition(nestedSource, references: [(1, 1)]), names)
    }

    func testEveryCondition_skipsCompiledClausesAndJudgesTheirNestedBlocks() {
        XCTAssertEqual(
            collectEveryCondition(nestedSource, references: [(3, 1)]),
            ["flagOnly", "noFlagOnly", "releaseOnly"]
        )
        XCTAssertEqual(
            collectEveryCondition(nestedSource, references: [(3, 1), (7, 1)]),
            ["flagOnly", "releaseOnly"]
        )
    }

    func testEveryCondition_matchesUTF8ColumnsAfterNonASCIICharacters() {
        let source = """
        #if DEBUG
        _ = "é🙂" + debugOnly
        #else
        releaseOnly()
        #endif
        """

        // `é` takes 2 bytes and the emoji 4.
        XCTAssertEqual(collectEveryCondition(source, references: [(2, 16)]), ["releaseOnly"])
    }
}
