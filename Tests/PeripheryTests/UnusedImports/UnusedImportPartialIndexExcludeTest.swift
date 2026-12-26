import Configuration
import SystemPackage
@testable import TestShared

/// An import of a module some files of which `index_exclude` leaves out: a reference to a declaration of a file left
/// out goes unseen, so the import is not reported as unused.
final class UnusedImportPartialIndexExcludeTest: SPMSourceGraphTestCase {
    private static let indexedFiles = [
        "Sources/UnusedImportFixtures/A/ConformanceBase.swift",
        "Sources/UnusedImportFixtures/C/PartialExclusionUse.swift",
    ].map { FixturesProjectPath.appending($0) }

    override static func setUp() {
        super.setUp()

        build(projectPath: FixturesProjectPath)
    }

    func testImportOfAPartlyIndexExcludedModule_isNotReported() {
        index(sourceFiles: Self.indexedFiles, indexExcludedModules: ["UnusedImportFixtureA"])

        assertReferenced(.module("UnusedImportFixtureA"))
    }

    func testImportOfAFullyIndexedModuleWithoutTheReferencedFile_isReported() {
        index(sourceFiles: Self.indexedFiles)

        assertNotReferenced(.module("UnusedImportFixtureA"))
    }
}
