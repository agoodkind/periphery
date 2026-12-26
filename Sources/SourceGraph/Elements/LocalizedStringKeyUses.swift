import Foundation

/// What some Swift files use of the String Catalog keys: literal keys, literals passed as `Dictionary` keys or `Set`
/// elements, and the literal prefixes of keys built at runtime, by module for a `bundle: .module` lookup.
public struct LocalizedStringKeyUses {
    public internal(set) var keys: Set<String> = []
    public internal(set) var hashableKeyedKeys: Set<String> = []
    public internal(set) var runtimePrefixesByModule: [String: Set<String>] = [:]
    public internal(set) var runtimePrefixes: Set<String> = []

    public init() {}
}
