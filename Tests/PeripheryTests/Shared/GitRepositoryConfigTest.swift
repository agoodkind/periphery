import Foundation
import Shared
import SystemPackage
import TestShared
import XCTest

/// A scanned repository's own configuration cannot make periphery run a command through git.
final class GitRepositoryConfigTest: XCTestCase {
    private var root: FilePath!

    override func setUpWithError() throws {
        root = try FilePath(makeTemporaryDirectory("periphery-git-repository-config").path)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: root.string)
    }

    @discardableResult
    private func git(_ arguments: String...) throws -> String {
        try Git.run(arguments, in: root)
    }

    func testFsmonitorCommandOfTheRepository_isNotRun() throws {
        let marker = root.appending("fsmonitor-ran")
        let hook = root.appending("fsmonitor-hook")
        try "#!/bin/sh\ntouch '\(marker.string)'\n".write(toFile: hook.string, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.string)
        try git("init", "-q")
        try git("config", "user.name", "Test")
        try git("config", "user.email", "test@example.com")
        try git("config", "commit.gpgsign", "false")
        try "tracked\n".write(toFile: root.appending("tracked").string, atomically: true, encoding: .utf8)
        try git("add", "tracked")
        try git("commit", "-q", "-m", "first")
        try git("config", "core.fsmonitor", hook.string)

        try git("status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames")
        _ = try Git.changedFiles(since: "HEAD", in: root)

        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.string))
    }
}
