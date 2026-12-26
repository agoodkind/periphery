import Configuration

extension ScanResult {
    /// The rule that reports the result. Every annotation maps to one rule, with no default case: a new annotation
    /// does not compile until it has a rule. Unused declarations are told apart by their kind.
    var rule: RuleIdentifier {
        switch annotation {
        case .unused:
            switch declaration.kind {
            case .module: .unusedImport
            case .varParameter: .unusedParameter
            case .localizedString: .unusedLocalizedString
            case .metalFunction: .unusedMetalFunction
            default: .unused
            }
        case .assignOnlyProperty: .assignOnlyProperty
        case .unassignedOptionalProperty: .unassignedOptional
        case .redundantProtocol: .redundantProtocol
        case .redundantPublicAccessibility: .redundantPublic
        case .redundantOpenAccessibility: .redundantOpen
        case .missingFinal: .missingFinal
        case .redundantAccessLevel: .redundantAccessLevel
        case .emptyExtension: .emptyExtension
        case .superfluousIgnoreCommand: .superfluousIgnore
        case let .unusedAssetCatalogSymbol(symbol):
            switch symbol.kind {
            case .color: .unusedAssetColor
            case .image: .unusedAssetImage
            }
        case .missingMetalFunction: .missingMetalFunction
        case .testOnly: .testOnly
        }
    }
}
