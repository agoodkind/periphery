import Extensions
import Foundation
import Shared
import SystemPackage

/// A verification build that failed after imports were removed: its log tail, the files the compiler reported errors
/// in, and how to narrow the fix.
public struct FailedRebuild: Error, CustomStringConvertible {
    public let cmd: [String]
    public let logTail: String
    /// The files with errors, relative to the root, in the order of the log.
    public let files: [String]

    public init(cmd: [String], logTail: String, relativeTo root: FilePath) {
        self.cmd = cmd
        self.logTail = logTail.withoutANSIEscapes
        files = Self.filesWithErrors(in: self.logTail, relativeTo: root)
    }

    public var description: String {
        var lines = ["The build verifying the fixes failed: '\(cmd.shellQuoted)':", logTail]
        if !files.isEmpty {
            lines.append("Files with errors:")
            lines += files.map { "  \($0)" }
        }
        lines.append(Self.advice)
        return lines.joined(separator: "\n")
    }

    static let advice = "To narrow the fix, keep the imports of the modules involved with retain_unused_imported_modules in the configuration, or fix fewer files with '--include <glob>'."

    /// The files of the lines `path:line:column: error:` that compilers print.
    static func filesWithErrors(in log: String, relativeTo root: FilePath) -> [String] {
        var files: [String] = []
        for line in log.split(separator: "\n") {
            guard let marker = line.range(of: ": error:") else { continue }

            let location = line[..<marker.lowerBound].split(separator: ":", omittingEmptySubsequences: false)
            guard location.count >= 3, location.suffix(2).allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { continue }

            let path = location.dropLast(2).joined(separator: ":")
            let file = path.hasPrefix("/") ? RealPath.relative(FilePath(path), to: root).string : path
            if !files.contains(file) {
                files.append(file)
            }
        }
        return files
    }
}
