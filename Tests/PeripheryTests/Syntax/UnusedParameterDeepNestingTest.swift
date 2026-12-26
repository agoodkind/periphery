import Foundation
@testable import Shared
@testable import SourceGraph
import SwiftParser
import SwiftSyntax
@testable import SyntaxAnalysis
import XCTest

/// Files are analyzed in a `JobPool`, whose threads need a stack large enough for deeply nested code: an overflow
/// crashes the whole process.
final class UnusedParameterDeepNestingTest: XCTestCase {
    private static let depth = 1000

    func testLongCallChain() {
        let chain = String(repeating: ".next()", count: Self.depth)

        assertUnusedParameters(inBody: "_ = used\(chain)")
    }

    func testLongElseIfChain() {
        let branches = (1 ... Self.depth).map { " else if used == \($0) {}" }.joined()

        assertUnusedParameters(inBody: "if used == 0 {}\(branches)")
    }

    // MARK: - Private

    private func assertUnusedParameters(inBody body: String, file: StaticString = #file, line: UInt = #line) {
        let source = "func deep(used: Int, unused: Int) { \(body) }"
        let jobs = Array(repeating: source, count: 32)

        let unusedNames = JobPool(jobs: jobs).flatMap { [Self.unusedParameterNames(in: $0)] }

        XCTAssertEqual(unusedNames, Array(repeating: Set(["unused"]), count: jobs.count), file: file, line: line)
    }

    private static func unusedParameterNames(in source: String) -> Set<String> {
        let syntax = Parser.parse(source: source)
        let functions = UnusedParameterParser.parse(
            file: SourceFile(path: "Deep.swift", modules: ["Deep"]),
            syntax: syntax,
            locationConverter: SourceLocationConverter(fileName: "Deep.swift", tree: syntax),
            parseProtocols: false
        )
        let analyzer = UnusedParameterAnalyzer()

        return Set(functions.flatMap { analyzer.analyze(function: $0) }.map(\.name.text))
    }
}
