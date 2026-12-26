import Shared

/// The rules periphery checks, under the ids shared by the configuration v2 (`rules`) and the output v2. The ids are
/// frozen: a released id is never renamed or reused.
public enum RuleIdentifier: String, CaseIterable, Sendable {
    case unused
    case unusedImport = "unused-import"
    case unusedParameter = "unused-parameter"
    case unusedLocalizedString = "unused-localized-string"
    case unusedAssetColor = "unused-asset-color"
    case unusedAssetImage = "unused-asset-image"
    case unusedMetalFunction = "unused-metal-function"
    case missingMetalFunction = "missing-metal-function"
    case assignOnlyProperty = "assign-only-property"
    case unassignedOptional = "unassigned-optional"
    case redundantProtocol = "redundant-protocol"
    case redundantPublic = "redundant-public"
    case redundantOpen = "redundant-open"
    case missingFinal = "missing-final"
    case redundantAccessLevel = "redundant-access-level"
    case emptyExtension = "empty-extension"
    case superfluousIgnore = "superfluous-ignore"
    case testOnly = "test-only"

    /// Whether the rule is checked when neither the configuration nor the command line mentions it.
    public var isEnabledByDefault: Bool {
        switch self {
        case .unused, .unusedImport, .unusedParameter, .unusedLocalizedString, .assignOnlyProperty, .redundantProtocol,
             .redundantPublic, .superfluousIgnore:
            true
        case .unusedAssetColor, .unusedAssetImage, .unusedMetalFunction, .missingMetalFunction, .unassignedOptional,
             .redundantOpen, .missingFinal, .redundantAccessLevel, .emptyExtension, .testOnly:
            false
        }
    }

    /// The v1 key that turns the rule on or off, nil for a rule that is always checked. Some rules share their key and
    /// are turned on or off together, see `rulesSharingV1Key`.
    public var v1Key: String? {
        v1Setting.map { Configuration()[keyPath: $0].key }
    }

    /// Whether `true` for `v1Key` turns the rule off rather than on, e.g. `disable_unused_import_analysis`.
    public var v1KeyTurnsRuleOff: Bool {
        switch self {
        case .unusedImport, .unusedLocalizedString, .assignOnlyProperty, .redundantPublic:
            true
        case .unused, .unusedParameter, .unusedAssetColor, .unusedAssetImage, .unusedMetalFunction, .missingMetalFunction,
             .unassignedOptional, .redundantProtocol, .redundantOpen, .missingFinal, .redundantAccessLevel, .emptyExtension,
             .superfluousIgnore, .testOnly:
            false
        }
    }

    /// The other rules that `v1Key` turns on or off.
    public var rulesSharingV1Key: [Self] {
        guard let key = v1Key else { return [] }

        return Self.allCases.filter { $0 != self && $0.v1Key == key }
    }

    /// What the rule reports, in one line.
    public var summary: String {
        switch self {
        case .unused: "Declarations that are never referenced"
        case .unusedImport: "Imports of modules that nothing in the file uses"
        case .unusedParameter: "Function parameters that the body never uses"
        case .unusedLocalizedString: "String Catalog keys that no source looks up"
        case .unusedAssetColor: "Asset catalog colors that are never referenced"
        case .unusedAssetImage: "Asset catalog images that are never referenced"
        case .unusedMetalFunction: "Metal functions that no Swift string literal names"
        case .missingMetalFunction: "String literals naming a Metal function that no Metal file declares"
        case .assignOnlyProperty: "Properties that are assigned, but never read"
        case .unassignedOptional: "Optional properties that are never assigned and always nil"
        case .redundantProtocol: "Protocols that are never used as an existential type"
        case .redundantPublic: "Public declarations that are not used outside of their module"
        case .redundantOpen: "Open declarations that are never subclassed or overridden outside of their module"
        case .missingFinal: "Classes and members that could be final"
        case .redundantAccessLevel: "Access levels that are already the default in their context"
        case .emptyExtension: "Extensions that declare nothing"
        case .superfluousIgnore: "Ignore comments on declarations that are referenced"
        case .testOnly: "Declarations of the app that only test code uses"
        }
    }

    // MARK: - Internal

    var v1Setting: KeyPath<Configuration, Setting<Bool>>? {
        switch self {
        case .unused, .unusedParameter, .redundantProtocol: nil
        case .unusedImport: \.$disableUnusedImportAnalysis
        case .unusedLocalizedString: \.$disableUnusedLocalizedStringAnalysis
        case .unusedAssetColor: \.$detectUnusedAssetCatalogColors
        case .unusedAssetImage: \.$detectUnusedAssetCatalogImages
        case .unusedMetalFunction, .missingMetalFunction: \.$detectUnusedMetalFunctions
        case .assignOnlyProperty: \.$retainAssignOnlyProperties
        case .unassignedOptional: \.$enableUnassignedOptionalAnalysis
        case .redundantPublic: \.$disableRedundantPublicAnalysis
        case .redundantOpen, .missingFinal: \.$enableOpenFinalAnalysis
        case .redundantAccessLevel: \.$enableRedundantAccessLevelAnalysis
        case .emptyExtension: \.$enableEmptyExtensionAnalysis
        case .superfluousIgnore: \.$superfluousIgnoreComments
        case .testOnly: \.$reportTestOnly
        }
    }
}

public extension Configuration {
    /// Whether the rule is checked with this configuration.
    func isEnabled(_ rule: RuleIdentifier) -> Bool {
        guard let setting = rule.v1Setting else { return true }

        return self[keyPath: setting].wrappedValue != rule.v1KeyTurnsRuleOff
    }

    /// Applies `--enable-rule` and `--disable-rule` through the v1 keys of the rules, over the values of the
    /// configuration file. Rules that share a key must be given together, in the same direction.
    func applyRuleOptions(enabling enabled: [String], disabling disabled: [String]) throws {
        let enabledRules = try Self.rules(named: enabled, option: "--enable-rule")
        let disabledRules = try Self.rules(named: disabled, option: "--disable-rule")

        if let rule = enabledRules.first(where: disabledRules.contains) {
            throw PeripheryError.usageError("The rule '\(rule.rawValue)' is given to both '--enable-rule' and '--disable-rule'.")
        }
        if let rule = disabledRules.first(where: { $0.v1Setting == nil }) {
            throw PeripheryError.usageError("The rule '\(rule.rawValue)' is always checked and cannot be disabled; exclude its results with 'report_exclude' instead.")
        }
        for (rules, option) in [(enabledRules, "--enable-rule"), (disabledRules, "--disable-rule")] {
            for rule in rules {
                let missing = rule.rulesSharingV1Key.filter { !rules.contains($0) }
                guard !missing.isEmpty, let key = rule.v1Key else { continue }

                let group = ([rule] + missing).map(\.rawValue)
                let options = group.map { "\(option) \($0)" }.joined(separator: " ")
                throw PeripheryError.usageError("The rules \(group.map { "'\($0)'" }.joined(separator: " and ")) share the key '\(key)' and are turned on or off together: pass '\(options)'.")
            }
        }

        for rule in enabledRules {
            setEnabled(rule, true)
        }
        for rule in disabledRules {
            setEnabled(rule, false)
        }
    }

    // MARK: - Private

    private static func rules(named names: [String], option: String) throws -> [RuleIdentifier] {
        try names.map { name in
            guard let rule = RuleIdentifier(rawValue: name) else {
                let valid = RuleIdentifier.allCases.map(\.rawValue).joined(separator: ", ")
                throw PeripheryError.usageError("Unknown rule '\(name)' for '\(option)'. Valid rules: \(valid).")
            }

            return rule
        }
    }

    private func setEnabled(_ rule: RuleIdentifier, _ enabled: Bool) {
        guard let setting = rule.v1Setting else { return }

        self[keyPath: setting].wrappedValue = enabled != rule.v1KeyTurnsRuleOff
    }
}
