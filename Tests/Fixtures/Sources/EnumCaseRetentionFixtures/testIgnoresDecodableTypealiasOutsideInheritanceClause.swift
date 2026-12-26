import Foundation

enum FixtureCodableConstrainedEnum<T: Codable> {
    case first(T)
    case second
}

enum FixtureCodableWhereClauseEnum<T> where T: Codable {
    case first(T)
    case second
}

public func fixtureCodableConstrainedUsageRoot() {
    _ = FixtureCodableConstrainedEnum<Int>.self
    _ = FixtureCodableWhereClauseEnum<Int>.self
}
