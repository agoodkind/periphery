import Configuration
import Foundation
import Logger
@testable import PeripheryKit
import SourceGraph
import SystemPackage
import XCTest

final class ResultIdTest: XCTestCase {
    private let logger = Logger(quiet: true, verbose: false, colorMode: .never)

    private func declaration(usr: String, kind: Declaration.Kind = .class, root: String = "/srv/a/project", line: Int = 2) -> Declaration {
        let file = SourceFile(path: FilePath(root).appending("Sources/Lib/Tagged.swift"), modules: ["Lib"])
        return Declaration(name: "Tagged", kind: kind, usrs: [usr], location: Location(file: file, line: line, column: 7))
    }

    func testBase32_isLowercaseRFC4648WithoutPadding() {
        let vectors = ["": "", "f": "my", "fo": "mzxq", "foo": "mzxw6", "foob": "mzxw6yq", "fooba": "mzxw6ytb", "foobar": "mzxw6ytboi"]
        for (input, expected) in vectors {
            XCTAssertEqual(ResultId.base32(Array(input.utf8)), expected, input)
        }
    }

    func testId_isPinned() {
        // The first 160 bits of SHA-256("unused\0s:3Lib6TaggedC"), in base32: the same on every machine and release.
        let result = ScanResult(declaration: declaration(usr: "s:3Lib6TaggedC"), annotation: .unused)
        XCTAssertEqual(result.id, "p2_twvkac4kjk7kyqjvbhcxddptmaq56d5r")
    }

    func testId_isTheSameInTwoCheckoutsAtDifferentPaths() throws {
        func ids(root: String) throws -> [String] {
            let rootPath = FilePath(root)
            let file = rootPath.appending("Sources/Lib/Tagged.swift")
            let importUsr = SyntheticUsr.moduleImport("Combine", in: file, projectRoot: rootPath)
            let unusedImport = Declaration(name: "Combine", kind: .module, usrs: [importUsr], location: Location(file: SourceFile(path: file, modules: ["Lib"]), line: 1, column: 1))
            let results = [
                ScanResult(declaration: declaration(usr: "s:3Lib6TaggedC", root: root), annotation: .unused),
                ScanResult(declaration: unusedImport, annotation: .unused),
            ]

            let ids = results.map(\.id)
            for format in [OutputFormat.sarif, .codeclimate, .gitlabCodeQuality] {
                let formatter = format.formatter.init(configuration: Configuration(), logger: logger)
                formatter.currentFilePath = rootPath
                let output = try XCTUnwrap(formatter.format(results, colored: false))
                let published = output.matches(of: #/"id" : "(p2_[a-z2-7]+)"/#).map { String($0.output.1) }
                XCTAssertEqual(published, ids, "\(format) publishes the id of each result")
            }
            return ids
        }

        XCTAssertEqual(try ids(root: "/srv/a/project"), try ids(root: "/tmp/elsewhere/checkout"))
    }

    func testId_survivesAMoveOfANonPrivateDeclarationWithinItsFile() {
        let before = ScanResult(declaration: declaration(usr: "s:3Lib6TaggedC", line: 2), annotation: .unused)
        let after = ScanResult(declaration: declaration(usr: "s:3Lib6TaggedC", line: 40), annotation: .unused)

        XCTAssertEqual(before.id, after.id)
    }

    func testId_differsBetweenTheRulesOfOneDeclaration() {
        let tagged = declaration(usr: "s:3Lib6TaggedC")
        let annotations: [ScanResult.Annotation] = [
            .unused, .redundantPublicAccessibility(modules: ["Lib"]), .redundantOpenAccessibility(modules: ["Lib"]), .missingFinal,
            .superfluousIgnoreCommand, .testOnly, .redundantProtocol(references: [], inherited: []),
        ]
        let ids = annotations.map { ScanResult(declaration: tagged, annotation: $0).id }

        XCTAssertEqual(Set(ids).count, annotations.count, ids.joined(separator: "\n"))
        for id in ids {
            XCTAssertTrue(id.wholeMatch(of: #/p2_[a-z2-7]{32}/#) != nil, id)
        }
    }

    func testFingerprint_isUnchangedByTheId() throws {
        // SHA-256 of "unused\ns:3Lib6TaggedC", the fingerprint of earlier releases, which CI services match issues with.
        let formatter = CodeClimateFormatter(configuration: Configuration(), logger: logger)
        let result = ScanResult(declaration: declaration(usr: "s:3Lib6TaggedC"), annotation: .unused)

        XCTAssertEqual(formatter.fingerprint(of: result), "d7e1a91c30fac6917621a004097b432bd6b202f8d72273c3d2169b2e9dc2e9f4")
    }
}
