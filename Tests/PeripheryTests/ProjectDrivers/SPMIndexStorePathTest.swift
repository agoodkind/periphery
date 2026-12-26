import Configuration
import Foundation
import Logger
@testable import ProjectDrivers
import Shared
import SystemPackage
import TestShared
import XCTest

final class SPMIndexStorePathTest: XCTestCase {
    private final class StubShell: Shell, @unchecked Sendable {
        let output: String
        private(set) var commands: [[String]] = []

        init(output: String) {
            self.output = output
        }

        func exec(_ args: [String]) throws -> String {
            commands.append(args)
            return output
        }
    }

    private var root: URL!

    override func setUpWithError() throws {
        root = try makeTemporaryDirectory("periphery-spm")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func makeDirectory(_ relativePath: String) throws -> FilePath {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return FilePath(url.path)
    }

    private func makePackage(binPath: FilePath, output: String? = nil) -> (SPM.Package, StubShell) {
        let shell = StubShell(output: output ?? "\(binPath)\n")
        let package = SPM.Package(configuration: Configuration(), shell: shell, logger: Logger(quiet: true, verbose: false, colorMode: .never))
        return (package, shell)
    }

    func testBuildPassesAdditionalArgumentsAsLiteralArguments() throws {
        let (package, shell) = makePackage(binPath: "/unused")
        let arguments = ["-Xswiftc", "-DFLAG $(touch x)", "--scratch-path", "/tmp/it's here"]

        try package.build(additionalArguments: arguments)

        XCTAssertEqual(shell.commands.last, ["swift", "build", "--build-tests"] + arguments)
    }

    func testBinPathPassesLocationArgumentsAsLiteralArguments() throws {
        let (package, shell) = makePackage(binPath: "/tmp/bin")

        _ = try package.binPath(additionalArguments: ["--scratch-path", "/tmp/a b $(x)", "-v"])

        XCTAssertEqual(shell.commands.last, ["swift", "build", "--show-bin-path", "--scratch-path", "/tmp/a b $(x)"])
    }

    func testSwiftBuildBackendStore() throws {
        let bin = try makeDirectory(".build/out/Products/Debug")
        _ = try makeDirectory(".build/out/v5/units")
        let (package, _) = makePackage(binPath: bin)

        let resolved = try package.indexStorePath(additionalArguments: [])
        XCTAssertEqual(resolved, bin.removingLastComponent().removingLastComponent())
    }

    /// The swiftbuild store is shared by every configuration and written by debug builds only: a release scan must not
    /// read the debug index silently.
    func testSwiftBuildBackendReleaseRefusesSharedDebugStore() throws {
        let bin = try makeDirectory(".build/out/Products/Release")
        _ = try makeDirectory(".build/out/v5/units")
        let (package, _) = makePackage(binPath: bin)

        for arguments in [["-c", "release"], ["--configuration=release"], ["-c", "debug", "--configuration", "Release"]] {
            XCTAssertThrowsError(try package.indexStorePath(additionalArguments: arguments)) { error in
                guard case let PeripheryError.spmConfigurationNotIndexed(configuration, tried) = error else {
                    return XCTFail("Unexpected error for \(arguments): \(error)")
                }

                XCTAssertEqual(configuration, "release")
                XCTAssertEqual(tried, [bin.appending("index/store").string])
                XCTAssertTrue(error.localizedDescription.contains("--every-variant --variant-configurations release"))
                XCTAssertTrue(error.localizedDescription.contains("--index-store-path"))
            }
        }
    }

    func testDriverPlan_releaseSkipBuild_refusesSharedDebugStore() throws {
        let bin = try makeDirectory(".build/out/Products/Release")
        _ = try makeDirectory(".build/out/v5/units")
        let manifest = root.appendingPathComponent("package.json")
        try Data("{}".utf8).write(to: manifest)
        let configuration = Configuration()
        configuration.skipBuild = true
        configuration.buildArguments = ["-c", "release"]
        configuration.jsonPackageManifestPath = FilePath(manifest.path)
        let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        let package = SPM.Package(configuration: configuration, shell: StubShell(output: "\(bin)\n"), logger: logger)
        let driver = SPMProjectDriver(pkg: package, configuration: configuration, logger: logger)

        XCTAssertThrowsError(try driver.plan(logger: logger.contextualized(with: "test"))) { error in
            guard case PeripheryError.spmConfigurationNotIndexed(configuration: "release", tried: _) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testNativeBackendReleaseStoreBuiltWithIndexStore() throws {
        let bin = try makeDirectory(".build/arm64-apple-macosx/release")
        _ = try makeDirectory(".build/arm64-apple-macosx/release/index/store/v5/units")
        let (package, _) = makePackage(binPath: bin)

        let resolved = try package.indexStorePath(additionalArguments: ["--build-system", "native", "-c", "release", "--enable-index-store"])
        XCTAssertEqual(resolved, bin.appending("index/store"))
    }

    func testNativeBackendReleaseWithoutStoreNamesConfiguration() throws {
        let bin = try makeDirectory(".build/arm64-apple-macosx/release")
        let (package, _) = makePackage(binPath: bin)

        XCTAssertThrowsError(try package.indexStorePath(additionalArguments: ["--build-system", "native", "-c", "release"])) { error in
            guard case PeripheryError.spmConfigurationNotIndexed(configuration: "release", tried: _) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testBuildConfigurationIgnoresForwardedArguments() {
        XCTAssertEqual(SPM.Package.buildConfiguration(in: []), "debug")
        XCTAssertEqual(SPM.Package.buildConfiguration(in: ["-c", "release"]), "release")
        XCTAssertEqual(SPM.Package.buildConfiguration(in: ["-c=release"]), "release")
        XCTAssertEqual(SPM.Package.buildConfiguration(in: ["--configuration", "release", "-c", "debug"]), "debug")
        XCTAssertEqual(SPM.Package.buildConfiguration(in: ["-Xswiftc", "-c", "-Xlinker", "--configuration=release"]), "debug")
        XCTAssertEqual(SPM.Package.buildConfiguration(in: ["-c"]), "debug")
    }

    func testNativeBackendStore() throws {
        let bin = try makeDirectory(".build/arm64-apple-macosx/debug")
        _ = try makeDirectory(".build/arm64-apple-macosx/debug/index/store/v5/units")
        let (package, _) = makePackage(binPath: bin)

        let resolved = try package.indexStorePath(additionalArguments: ["--build-system", "native"])
        XCTAssertEqual(resolved, bin.appending("index/store"))
    }

    func testStoreNotFoundThrowsWithTriedPaths() throws {
        let bin = try makeDirectory(".build/out/Products/Debug")
        // A store directory without a 'v5' subdirectory is not a store.
        _ = try makeDirectory(".build/out/Products/Debug/index/store")
        let (package, _) = makePackage(binPath: bin)

        XCTAssertThrowsError(try package.indexStorePath(additionalArguments: [])) { error in
            guard case let PeripheryError.spmIndexStoreNotFound(tried) = error else {
                return XCTFail("Unexpected error: \(error)")
            }

            XCTAssertEqual(tried.count, 2)
            XCTAssertTrue(tried[0].hasSuffix(".build/out/Products/Debug/index/store"))
            XCTAssertTrue(tried[1].hasSuffix(".build/out"))
            XCTAssertTrue(error.localizedDescription.contains("--index-store-path"))
        }
    }

    func testBinPathUsesLastLineOfOutput() throws {
        let bin = try makeDirectory(".build/out/Products/Debug")
        let (package, _) = makePackage(binPath: bin, output: "warning: something\n\(bin)\n\n")

        XCTAssertEqual(try package.binPath(additionalArguments: []), bin)
    }

    func testBinPathEmptyOutputThrows() throws {
        let (package, _) = makePackage(binPath: FilePath("/unused"), output: "\n")
        XCTAssertThrowsError(try package.binPath(additionalArguments: []))
    }

    func testOnlyLocationArgumentsAreForwarded() throws {
        let bin = try makeDirectory(".build/out/Products/Debug")
        let (package, shell) = makePackage(binPath: bin)

        _ = try package.binPath(additionalArguments: [
            "--build-tests", "-v", "-c", "release", "--skip-build",
            "--scratch-path", "/tmp/scratch", "--build-system=native",
            "--triple", "arm64-apple-macosx", "-Xswiftc", "-warnings-as-errors",
            "--toolchain=/tmp/tc", "--configuration",
        ])

        XCTAssertEqual(shell.commands, [[
            "swift", "build", "--show-bin-path",
            "-c", "release",
            "--scratch-path", "/tmp/scratch",
            "--build-system=native",
            "--triple", "arm64-apple-macosx",
            "-Xswiftc", "-warnings-as-errors",
            "--toolchain=/tmp/tc",
        ]])
    }

    func testBinPathForwardsSwiftSDKPackagePathAndSanitizer() throws {
        let bin = try makeDirectory(".build/out/Products/Debug")
        let (package, shell) = makePackage(binPath: bin)

        _ = try package.binPath(additionalArguments: [
            "--swift-sdk", "wasm32-unknown-wasi", "--package-path=/tmp/pkg", "--sanitize", "address", "-v",
        ])

        XCTAssertEqual(shell.commands, [[
            "swift", "build", "--show-bin-path",
            "--swift-sdk", "wasm32-unknown-wasi", "--package-path=/tmp/pkg", "--sanitize", "address",
        ]])
    }

    func testCleanForwardsScratchAndPackagePaths() throws {
        let (package, shell) = makePackage(binPath: "/unused")

        try package.clean(additionalArguments: [
            "--scratch-path", "/tmp/scratch", "-c", "release", "--package-path=/tmp/pkg", "--build-path", "/tmp/build",
        ])

        XCTAssertEqual(shell.commands, [[
            "swift", "package", "clean",
            "--scratch-path", "/tmp/scratch", "--package-path=/tmp/pkg", "--build-path", "/tmp/build",
        ]])
    }
}
