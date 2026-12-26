import Foundation

enum FixtureTrailingIgnoreEnum {
    case used
    case trailingIgnored // periphery:ignore
    case trailingControl
    case multiIgnoredA, multiIgnoredB // periphery:ignore
    case multiControl
}

public class FixtureTrailingIgnoreEnumRetainer {
    public func retain() {
        _ = FixtureTrailingIgnoreEnum.used
    }
}
