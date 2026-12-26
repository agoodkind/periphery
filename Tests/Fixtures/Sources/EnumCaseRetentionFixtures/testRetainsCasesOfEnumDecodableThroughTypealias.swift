import Foundation

typealias FixtureCodableAlias = Codable

enum FixtureMultilineCodableEnum:
    Equatable,
    Codable
{
    case first
    case second
}

enum FixtureCodableInExtensionEnum {
    case first
    case second
}

extension FixtureCodableInExtensionEnum: Codable {}

enum FixtureCodableAliasEnum: FixtureCodableAlias {
    case first
    case second
}

public func fixtureCodableThroughTypealiasUsageRoot() throws {
    _ = try JSONDecoder().decode(FixtureMultilineCodableEnum.self, from: Data())
    _ = try JSONDecoder().decode(FixtureCodableInExtensionEnum.self, from: Data())
    _ = try JSONDecoder().decode(FixtureCodableAliasEnum.self, from: Data())
}
