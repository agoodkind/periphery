import Foundation
import Shared
import SystemPackage
import Yams

extension Configuration {
    /// The formats of the configuration file: 1 when the file has no `version`.
    public static let supportedVersions = [1, 2]

    /// The format of a configuration file, from its `version` key: 1 without one.
    static func version(of document: [AnyHashable: Any], path: FilePath) throws -> Int {
        guard let value = document["version"] else { return 1 }
        guard let version = value as? Int, !(value is Bool), supportedVersions.contains(version) else {
            throw PeripheryError.usageError("\(path.string): 'version' must be 1 or 2, got \(SettingValueError.describe(value))")
        }

        return version
    }

    /// Loads a document that declares `version: 2`, after the files it extends, into the settings, through
    /// `ConfigurationKeyMapping`. The extended files are read depth first in the order of `extends`, each file
    /// replacing the values it sets (a whole list included) of the files read before it; `overrides` are then added
    /// (see `ConfigurationV2Overrides`). Relative paths and globs start from the directory of the file that declares
    /// them. An unknown key, a value of the wrong type, an invalid enum value, a value a setting rejects, an extended
    /// file that is missing or not of the format 2 and an `extends` cycle are errors, all thrown together, each with
    /// the file, line and column it concerns. The valid values are applied even then, so that `report.exit_codes`
    /// gives the status.
    func loadV2(root: Node, path: FilePath) throws {
        let files = V2File.collect(root: root, name: V2FileName(path))
        let currentDirectory = Self.resolvingSymbolicLinks(FilePath.current)
        var overrides = ConfigurationV2Overrides()
        var problems: [String] = []

        for file in files {
            var fileProblems = file.problems

            if var model = file.model {
                if Self.resolvingSymbolicLinks(file.name.directory) != currentDirectory {
                    model = model.resolvingRelativePaths(from: file.name.directory)
                }

                let located = locatedProblems(applying: model) + overrides.add(model.overrides ?? [])
                fileProblems += located.map { problem in
                    ConfigurationV2Validation.Problem(mark: problem.path.flatMap { ConfigurationV2Validation.mark(ofPath: $0, in: file.root) }, message: problem.message)
                }
            }

            let ordered = fileProblems.enumerated().sorted { lhs, rhs in
                (lhs.element.mark?.line ?? .max, lhs.element.mark?.column ?? .max, lhs.offset) <
                    (rhs.element.mark?.line ?? .max, rhs.element.mark?.column ?? .max, rhs.offset)
            }
            problems += ordered.map { $0.element.formatted(file: file.name.shown.string) }
        }

        overrides.apply(to: self)

        guard problems.isEmpty else {
            throw PeripheryError.invalidConfigurationFile(problems: problems)
        }
    }

    /// Assigns the values of a format 2 file to the settings, through `ConfigurationKeyMapping`, so that they end as if
    /// the equivalent format 1 file had been loaded. A value left out keeps the current one. Returns the problems found,
    /// each naming the format 2 key it concerns.
    func apply(_ model: ConfigurationV2) -> [String] {
        locatedProblems(applying: model).map(\.message)
    }

    // MARK: - Private

    /// The path with its symbolic links resolved, so that a directory compares equal to the current directory however
    /// it is spelt (`/var` and `/private/var` on macOS).
    private static func resolvingSymbolicLinks(_ path: FilePath) -> String {
        URL(fileURLWithPath: path.string).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// `apply(_:)`, each problem with the dotted path of the value it concerns.
    private func locatedProblems(applying model: ConfigurationV2) -> [(path: String?, message: String)] {
        var problems: [(path: String?, message: String)] = []

        if let version = model.version, version != 2 {
            problems.append(("version", "'version' is \(version), expected 2"))
        }

        for (key, destination) in ConfigurationKeyMapping.entries {
            let assignment: (value: Any, reportedKey: String)?

            switch destination {
            case let .value(path, inverted):
                assignment = model.v1Value(at: path).map { value in
                    (inverted ? Self.negated(value, at: path) : value, path.description)
                }
            case let .listMember(path, member):
                assignment = model.v1Value(at: path).map { value in
                    (Self.strings(value, at: path).contains(member), path.description)
                }
            case let .rules(rules):
                let given = rules.compactMap { rule in model.rules?[rule].map { (rule: rule, isOn: $0 == .on) } }
                let values = Set(given.map { $0.isOn != $0.rule.v1KeyTurnsRuleOff })
                let paths = given.map { "'rules.\($0.rule.rawValue)'" }

                if values.count > 1 {
                    problems.append((given.first.map { "rules.\($0.rule.rawValue)" }, "\(paths.joined(separator: " and ")) must have the same value, they are not configurable separately yet"))
                    assignment = nil
                } else {
                    assignment = values.first.map { ($0, paths.joined(separator: ", ")) }
                }
            case let .topLevel(name):
                assignment = model.v1Value(ofTopLevelKey: name).map { ($0, name) }
            case .notPorted:
                assignment = nil
            }

            if let assignment, let message = setting(withKey: key).assign(assignment.value, reportedKey: assignment.reportedKey) {
                let path: String? = if case let .topLevel(name) = destination {
                    name
                } else {
                    destination.slots.first?.path.description
                }
                problems.append((path, message))
            }
        }

        for rule in RuleIdentifier.allCases where rule.v1Key == nil && model.rules?[rule] == .off {
            problems.append(("rules.\(rule.rawValue)", "'rules.\(rule.rawValue)' cannot be turned off, the rule is always checked"))
        }

        return problems
    }

    private func setting(withKey key: String) -> any AbstractSetting {
        guard let setting = settings.first(where: { $0.key == key }) else {
            preconditionFailure("ConfigurationKeyMapping names '\(key)', which is not a setting")
        }

        return setting
    }

    private static func negated(_ value: Any, at path: ConfigurationKeyMapping.Path) -> Bool {
        guard let bool = value as? Bool else {
            preconditionFailure("\(path) is inverted but its value is not a boolean")
        }

        return !bool
    }

    private static func strings(_ value: Any, at path: ConfigurationKeyMapping.Path) -> [String] {
        guard let strings = value as? [String] else {
            preconditionFailure("\(path) holds list members but its value is not a list of strings")
        }

        return strings
    }
}
