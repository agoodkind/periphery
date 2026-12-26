import Shared

/// A default of the 4.0 preview applied to a setting the user did not give.
public enum PreviewDefault: Equatable, Sendable, CustomStringConvertible {
    /// `every_variant: true`, with `variant_configurations` left empty so that only Debug is built.
    case everyVariant
    case exitCodes(ExitCodes)
    case baselineFormat(BaselineFormat)

    /// The configuration key the default sets.
    public var key: String {
        switch self {
        case .everyVariant: "every_variant"
        case .exitCodes: "exit_codes"
        case .baselineFormat: "baseline_format"
        }
    }

    public var description: String {
        switch self {
        case .everyVariant: "\(key): true"
        case let .exitCodes(mode): "\(key): \(mode.rawValue)"
        case let .baselineFormat(format): "\(key): \(format.rawValue)"
        }
    }
}

/// The defaults the 4.0 preview gives to the settings the user leaves out, and the options it refuses.
public enum PreviewDefaults {
    /// The defaults the preview fills for this configuration, empty without `preview`. A setting the user gave, in the
    /// configuration file or on the command line, keeps its value whatever it is. `every_variant` is filled for the
    /// Xcode projects and the Swift packages only.
    public static func defaults(for configuration: Configuration, projectKind: ProjectKind) -> [PreviewDefault] {
        guard configuration.preview == .v4 else { return [] }

        var defaults: [PreviewDefault] = []
        if !configuration.$everyVariant.isGiven, projectKind.buildsVariants {
            defaults.append(.everyVariant)
        }
        if !configuration.$exitCodes.isGiven {
            defaults.append(.exitCodes(.v2))
        }
        if !configuration.$baselineFormat.isGiven {
            defaults.append(.baselineFormat(.v3))
        }
        return defaults
    }

    /// Applies `defaults(for:projectKind:)`, the settings keeping `isGiven` false, and returns what it applied.
    @discardableResult
    public static func apply(to configuration: Configuration, projectKind: ProjectKind) -> [PreviewDefault] {
        let defaults = defaults(for: configuration, projectKind: projectKind)
        for value in defaults {
            switch value {
            case .everyVariant: configuration.everyVariant = true
            case let .exitCodes(mode): configuration.exitCodes = mode
            case let .baselineFormat(format): configuration.baselineFormat = format
            }
        }
        return defaults
    }

    /// Whether the scan turns platform-conditional retention off: under the preview, for an Xcode project whose
    /// `every_variant` is in effect, every platform being built, unless the user gave
    /// `disable_platform_conditional_retention`.
    public static func turnsOffPlatformConditionalRetention(_ configuration: Configuration, projectKind: ProjectKind) -> Bool {
        guard configuration.preview == .v4, case .xcode = projectKind, configuration.everyVariant else { return false }

        return !configuration.$disablePlatformConditionalRetention.isGiven
    }

    /// The options removed in 4.0 that the user gave, which the preview refuses: `--no-color` (the hidden flag, passed
    /// by the caller) and `external_encodable_protocols`. Empty without `preview`.
    public static func removedOptionsInUse(_ configuration: Configuration, noColor: Bool) -> [String] {
        guard configuration.preview == .v4 else { return [] }

        var options: [String] = []
        if noColor {
            options.append("--no-color")
        }
        if configuration.$externalEncodableProtocols.isGiven {
            options.append(configuration.$externalEncodableProtocols.key)
        }
        return options
    }

    /// The kind of project a scan of this configuration finds, as the scan identifies it: `project` for Xcode,
    /// `generic_project_config` for another build system, `bazel` for Bazel, a Swift package otherwise.
    public static func projectKind(of configuration: Configuration) -> ProjectKind {
        if let path = configuration.project {
            return .xcode(projectPath: path)
        }
        if let path = configuration.genericProjectConfig {
            return .generic(genericProjectConfig: path)
        }
        if configuration.bazel {
            return .bazel
        }
        return .spm
    }
}

public extension PreviewDefaults {
    /// Turns platform-conditional retention off when `turnsOffPlatformConditionalRetention(_:projectKind:)` says so,
    /// the setting keeping `isGiven` false: once the project kind is known, before the scan.
    static func applyPlatformConditionalRetention(to configuration: Configuration, projectKind: ProjectKind) {
        guard turnsOffPlatformConditionalRetention(configuration, projectKind: projectKind) else { return }

        configuration.disablePlatformConditionalRetention = true
    }

    /// The warning for `disable_platform_conditional_retention: false` given on an Xcode project under the preview,
    /// nil otherwise.
    static func platformRetentionWarning(for configuration: Configuration, projectKind: ProjectKind) -> String? {
        guard configuration.preview == .v4, case .xcode = projectKind,
              configuration.$disablePlatformConditionalRetention.isGiven,
              !configuration.disablePlatformConditionalRetention else { return nil }

        return "'disable_platform_conditional_retention: false' keeps name-based platform retention, which 4.0 removes for Xcode projects; scan with 'every_variant' instead."
    }

    /// The exit status contract of a configuration whose defaults are not applied yet, such as one whose file has
    /// problems: `exit_codes` if given, v2 under the preview, its default otherwise.
    static func exitCodes(of configuration: Configuration) -> ExitCodes {
        if !configuration.$exitCodes.isGiven, configuration.preview == .v4 {
            return .v2
        }
        return configuration.exitCodes
    }

    /// Throws a usage error naming the options removed in 4.0 that the preview refuses.
    static func rejectRemovedOptions(of configuration: Configuration, noColor: Bool) throws {
        let options = removedOptionsInUse(configuration, noColor: noColor)
        guard !options.isEmpty else { return }

        throw PeripheryError.usageError(removedOptionsMessage(options))
    }

    static func removedOptionsMessage(_ options: [String]) -> String {
        let names = options.map { "'\($0)'" }.joined(separator: " and ")
        return "\(names) \(options.count == 1 ? "is" : "are") removed in 4.0, which the 4.0 preview refuses: remove \(options.count == 1 ? "it" : "them") or turn the preview off."
    }

    /// The line announcing the preview, nil without it.
    static func notice(for configuration: Configuration, applied: [PreviewDefault]) -> String? {
        guard configuration.preview == .v4 else { return nil }

        let defaults = applied.isEmpty ? "no default applied" : applied.map(\.description).joined(separator: ", ")
        return "4.0 preview: \(defaults); settings you give win."
    }

    /// Whether `every_variant` is in effect because the preview filled it, not because the user gave it.
    static func everyVariantComesFromThePreview(_ configuration: Configuration) -> Bool {
        configuration.preview == .v4 && configuration.everyVariant && !configuration.$everyVariant.isGiven
    }
}

private extension ProjectKind {
    var buildsVariants: Bool {
        switch self {
        case .xcode, .spm: true
        case .bazel, .generic: false
        }
    }
}
