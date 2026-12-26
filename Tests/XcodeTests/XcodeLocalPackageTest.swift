#if os(macOS)
    import Configuration
    import Foundation
    import Logger
    @testable import ProjectDrivers
    import Shared
    import SystemPackage
    @testable import TestShared
    @testable import XcodeSupport
    import XCTest

    /// The local Swift packages of a project, `App/App.xcodeproj`, which depends on the local package `Packages/Kit` and
    /// on a remote package, inside the workspace `W.xcworkspace`.
    final class XcodeLocalPackageTest: XCTestCase {
        private let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        private var root: FilePath!

        override func setUpWithError() throws {
            try super.setUpWithError()
            let fileManager = FileManager.default
            root = FilePath(fileManager.temporaryDirectory.path).appending("XcodeLocalPackageTest-\(UUID().uuidString)")
            let project = root.appending("App/App.xcodeproj")
            try fileManager.createDirectory(atPath: project.string, withIntermediateDirectories: true)
            try Self.projectFile.write(toFile: project.appending("project.pbxproj").string, atomically: true, encoding: .utf8)

            let workspace = root.appending("W.xcworkspace")
            try fileManager.createDirectory(atPath: workspace.string, withIntermediateDirectories: true)
            try """
            <?xml version="1.0" encoding="UTF-8"?>
            <Workspace version = "1.0">
               <FileRef location = "group:App/App.xcodeproj"></FileRef>
            </Workspace>
            """.write(toFile: workspace.appending("contents.xcworkspacedata").string, atomically: true, encoding: .utf8)
        }

        override func tearDownWithError() throws {
            try FileManager.default.removeItem(atPath: root.string)
            root = nil
            try super.tearDownWithError()
        }

        func testProject_readsItsLocalPackages_relativeToItsDirectory() throws {
            let shell = ShellImpl(logger: logger)
            let xcodebuild = Xcodebuild(shell: shell, logger: logger, cacheDirectory: TestCacheDirectory.path)
            var loadedProjectPaths: Set<FilePath> = []
            let project = try XcodeProject(path: root.appending("App/App.xcodeproj"), loadedProjectPaths: &loadedProjectPaths, xcodebuild: xcodebuild, shell: shell, logger: logger)
            let workspace = try XcodeWorkspace(path: root.appending("W.xcworkspace"), xcodebuild: xcodebuild, configuration: Configuration(), logger: logger, shell: shell)

            XCTAssertEqual(project.localPackagePaths, [root.appending("Packages/Kit")])
            XCTAssertEqual(workspace.localPackagePaths, [root.appending("Packages/Kit")])
        }

        func testLocalPackageStores_readOnlyTheModulesTheXcodeIndexLacks_ofStoresNotReadWhole() {
            let built = LocalPackageTests(path: "/p/Kit", indexStorePath: "/p/Kit/.build/store", testModules: ["KitTests"], libraryModules: ["Kit", "Tool"])
            let unbuilt = LocalPackageTests(path: "/p/Core", indexStorePath: nil, testModules: ["CoreTests"], libraryModules: ["Core"])
            let readWhole = LocalPackageTests(path: "/p/Util", indexStorePath: "/derived/store", testModules: ["UtilTests"], libraryModules: ["Util"])

            let stores = XcodeProjectDriver.localPackageStores([built, unbuilt, readWhole], indexedModules: ["Kit", "Core", "Util"], besides: ["/derived/store"])

            XCTAssertEqual(stores, ["/p/Kit/.build/store": ["KitTests", "Tool"]])
        }

        private static let projectFile = """
        // !$*UTF8*$!
        {
            archiveVersion = 1;
            classes = {
            };
            objectVersion = 77;
            objects = {
                0A0000000000000000000001 = {
                    isa = PBXProject;
                    buildConfigurationList = 0A0000000000000000000002;
                    compatibilityVersion = "Xcode 14.0";
                    mainGroup = 0A0000000000000000000003;
                    packageReferences = (
                        0A0000000000000000000004,
                        0A0000000000000000000005,
                    );
                    projectDirPath = "";
                    projectRoot = "";
                    targets = (
                    );
                };
                0A0000000000000000000002 = {
                    isa = XCConfigurationList;
                    buildConfigurations = (
                    );
                };
                0A0000000000000000000003 = {
                    isa = PBXGroup;
                    children = (
                    );
                    sourceTree = "<group>";
                };
                0A0000000000000000000004 = {
                    isa = XCLocalSwiftPackageReference;
                    relativePath = ../Packages/Kit;
                };
                0A0000000000000000000005 = {
                    isa = XCRemoteSwiftPackageReference;
                    repositoryURL = "https://example.com/remote.git";
                    requirement = {
                        kind = upToNextMajorVersion;
                        minimumVersion = 1.0.0;
                    };
                };
            };
            rootObject = 0A0000000000000000000001;
        }
        """
    }
#endif
