import Foundation

/// Stands for the `DeveloperToolsSupport` type that Xcode generates the symbols of a color with, so that the package
/// builds on every platform. The tests of the generated symbols leave this target out of the index, as the SDK is.
public struct ColorResource {
    public let name: String
    public let bundle: Bundle

    public init(name: String, bundle: Bundle) {
        self.name = name
        self.bundle = bundle
    }
}
