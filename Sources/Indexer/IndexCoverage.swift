import Configuration
import Foundation
import Logger
import Shared
import SystemPackage

/// Compares the source files of the scanned targets with the files the index store(s) provided units for.
struct IndexCoverage {
    struct Gap: Equatable {
        let target: String
        let files: [FilePath]
    }

    let plan: IndexPlan
    let logger: ContextualLogger
    let configuration: Configuration

    /// Warns about the targets with files missing from the index, and returns them.
    @discardableResult
    func verify() throws -> [Gap] {
        let storeList = plan.indexStorePaths.map(\.string).sorted().joined(separator: ", ")
        let gaps = try gaps()

        if configuration.strictIndexCoverage {
            let shortfalls = Self.shortfalls(expected: expectedFiles(), units: indexedUnits(), targets: plan.coverageTargets)
            if !shortfalls.isEmpty {
                throw PeripheryError.incompleteIndexCoverage(message: Self.incompleteCoverageMessage(shortfalls, storeList: storeList))
            }
        }

        for gap in gaps {
            logger.warn("\(gap.files.count) source file(s) in target \(gap.target) have no index data; results for them are not reliable (index store: \(storeList))")

            for file in gap.files {
                logger.debug("No index data: \(file.string)")
            }
        }

        return gaps
    }

    /// Targets with only some of their files indexed, or with none when some units of the store cannot be read (their
    /// files may be the target's). Throws when none of the expected files is indexed.
    func gaps() throws -> [Gap] {
        let indexed = Set(plan.sourceFiles.keys.map { Self.comparable($0.path) })
        let expected = expectedFiles()
        let allExpected = Set(expected.values.joined())
        let comparableExpected = Dictionary(uniqueKeysWithValues: allExpected.map { ($0, Self.comparable($0)) })

        if !allExpected.isEmpty, indexed.isDisjoint(with: comparableExpected.values) {
            throw PeripheryError.noIndexedSourceFiles(
                fileCount: allExpected.count,
                indexStorePaths: plan.indexStorePaths.map(\.string).sorted()
            )
        }

        // A target without any indexed file was most likely not built (e.g. outside the scanned scheme), unless units
        // were lost to read errors.
        let unitsWereLost = !plan.unreadableUnits.isEmpty
        return expected.sorted { $0.key < $1.key }.compactMap { target, files in
            let missing = files.filter { !indexed.contains(comparableExpected[$0] ?? Self.comparable($0)) }
            guard !missing.isEmpty, unitsWereLost || missing.count < files.count else { return nil }

            return Gap(target: target, files: missing.sorted { $0.string < $1.string })
        }
    }

    /// The form a file is compared in with the units of the index: its real path, so that a file the project spells
    /// `/tmp/...` matches the unit the index store records for `/private/tmp/...`, and the reverse. The paths shown keep
    /// their spelling.
    static func comparable(_ path: FilePath) -> FilePath {
        FilePath(RealPath.resolve(path.lexicallyNormalized().string))
    }

    /// The source files of each scanned target, normalized, without those left out with `index_exclude`.
    func expectedFiles() -> [String: Set<FilePath>] {
        plan.expectedSourceFiles
            .mapValues { Set($0.map { $0.lexicallyNormalized() }.filter { !configuration.isIndexExcluded($0) }) }
            .filter { !$0.value.isEmpty }
    }
}
