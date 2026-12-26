#if os(macOS)
    import Extensions
    import Foundation
    import Logger
    import Shared
    import SystemPackage
    @testable import TestShared
    @testable import XcodeSupport
    import XCTest

    /// The synchronized group fixture project copied to a directory, then loaded through its real path and through a
    /// symbolic link to it. The real path of a temporary directory starts with `/private` on macOS.
    final class XcodeSymlinkPathTest: XCTestCase {
        private let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        private var root: FilePath!

        override func setUpWithError() throws {
            try super.setUpWithError()
            let fileManager = FileManager.default
            let directory = FilePath(fileManager.temporaryDirectory.path).appending("XcodeSymlinkPathTest-\(UUID().uuidString)")
            try fileManager.createDirectory(atPath: directory.string, withIntermediateDirectories: true)
            root = FilePath(RealPath.resolve(directory.string))
            try fileManager.copyItem(atPath: SyncedGroupProjectRoot.string, toPath: root.appending("Real").string)
            try fileManager.createSymbolicLink(atPath: root.appending("Link").string, withDestinationPath: root.appending("Real").string)
        }

        override func tearDownWithError() throws {
            try FileManager.default.removeItem(atPath: root.string)
            root = nil
            try super.tearDownWithError()
        }

        /// The files are spelt as Xcode spells them in its index store (`/var/...` for `/private/var/...`), and compare
        /// equal to the directory through either spelling.
        func testProjectFiles_areTheSameThroughTheRealPathAndThroughALink() throws {
            let expected = [
                "Synced/Included.xib",
                "Synced/Info.plist",
                "Synced/Nested/NestedIncluded.storyboard",
                "Synced/Referenced.xib",
                "Synced/SyncedFile.swift",
            ]

            for directory in [root.appending("Real"), root.appending("Link")] {
                let files = try projectFiles(of: "App", in: directory)

                XCTAssertEqual(files.filter { !$0.exists }, [], directory.string)
                XCTAssertEqual(files.map { RealPath.relative($0, to: directory).string }.sorted(), expected, directory.string)
            }
        }

        // MARK: - Private

        /// The Swift sources, Interface Builder files and Info.plist files of the target.
        private func projectFiles(of name: String, in directory: FilePath) throws -> [FilePath] {
            let shell = ShellImpl(logger: logger)
            let xcodebuild = Xcodebuild(shell: shell, logger: logger, cacheDirectory: TestCacheDirectory.path)
            var loadedProjectPaths: Set<FilePath> = []
            let project = try XcodeProject(
                path: directory.appending("SyncedGroupProject.xcodeproj"),
                loadedProjectPaths: &loadedProjectPaths,
                xcodebuild: xcodebuild,
                shell: shell,
                logger: logger
            )
            let target = try XCTUnwrap(project.targets.first { $0.name == name })
            try target.identifyFiles()

            return Array(target.swiftSourceFiles) + Array(target.files(kind: .interfaceBuilder)) + Array(target.files(kind: .infoPlist))
        }
    }
#endif
