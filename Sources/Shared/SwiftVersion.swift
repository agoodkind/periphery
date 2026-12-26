import Extensions
import Foundation

public struct SwiftVersion {
    static let minimumVersion = "6.1.2"
    static let nextMajorMinimumVersion = "6.2"

    public let version: VersionString
    public let fullVersion: String

    public init(shell: Shell) throws {
        fullVersion = try shell.exec(["swift", "-version"]).trimmed
        version = try SwiftVersionParser.parse(fullVersion)
    }

    /// The note shown when the toolchain is older than the minimum of the next major version, nil otherwise.
    public var nextMajorMinimumNote: String? {
        guard version.isVersion(lessThan: Self.nextMajorMinimumVersion) else { return nil }

        return "Swift \(Self.nextMajorMinimumVersion) will be the minimum toolchain from periphery 4.0; this toolchain is Swift \(version). periphery 3.x stays available for older toolchains."
    }

    public func validateVersion() throws {
        if version.isVersion(lessThan: Self.minimumVersion) {
            throw PeripheryError.swiftVersionUnsupportedError(
                version: fullVersion,
                minimumVersion: Self.minimumVersion
            )
        }
    }
}
