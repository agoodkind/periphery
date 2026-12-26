import Extensions
import Foundation
import Shared
import SystemPackage
import Yams

public extension Configuration {
    func asYaml() throws -> String {
        var config: [String: Any?] = [:]

        for setting in settings where setting.hasNonDefaultValue {
            config[setting.key] = setting.wrappedValue
        }

        return try Yams.dump(object: config)
    }

    internal static let maximumConfigurationFileSize = 1024 * 1024
    /// Bounds the values an aliased YAML document expands to, which the file size limit does not.
    internal static let maximumConfigurationValueCount = 100_000

    func save(to path: FilePath = defaultConfigurationFile) throws {
        let data = try Data((Self.schemaComment + "\n" + asYaml()).utf8)
        try data.write(to: URL(fileURLWithPath: path.string))
    }

    /// Loads the configuration file. A file with `version: 2` loads through `ConfigurationV2`, where any problem is an
    /// error, all thrown together by `PeripheryError.invalidConfigurationFile`. In a file of the format 1, a value that
    /// is not valid for its setting, and a key that is not a setting, are reported to `warn` and ignored; an unreadable
    /// file, a document that is not a mapping or an unsupported `version` is an error.
    func load(from path: FilePath?, warn: (String) -> Void) throws {
        loadedFormat1File = nil
        guard let path = try configurationPath(withUserProvided: path) else { return }

        // An empty document is an empty configuration, of no format.
        guard let document = try Self.readDocument(at: path) else { return }

        let root = document.root
        let yaml = document.mapping

        if try Self.version(of: yaml, path: path) == 2 {
            try loadV2(root: root, path: path)
            return
        }
        loadedFormat1File = path

        // An explicit `version: 1` is the format of the file, not a setting.
        let entries = yaml
            .filter { $0.key.base as? String != "version" }
            .map { (key: "\($0.key.base)", value: $0.value, isString: $0.key.base is String) }
            .sorted { $0.key < $1.key }


        // The modules `retain_public` lists, which `retain_public_modules`, read after it, must not replace.
        var modulesListedByRetainPublic: [String]?

        for (key, value, isString) in entries {
            if isString, key == $retainPublic.key, value is [Any] {
                if let message = $retainPublicModules.assign(value, reportedKey: key) {
                    warn("\(path.string): \(message)")
                } else {
                    modulesListedByRetainPublic = retainPublicModules
                }
            } else if isString, let setting = settings.first(where: { key == $0.key }) {
                if let message = setting.assign(value) {
                    warn("\(path.string): \(message)")
                }

                if key == $retainPublicModules.key, let listed = modulesListedByRetainPublic {
                    retainPublicModules = listed + retainPublicModules.filter { !listed.contains($0) }
                    warn("\(path.string): '\($retainPublic.key)' and '\(key)' both list modules, both lists are used; write them under '\(key)' only")
                }
            } else if isString, let suggestion = closestSettingKey(to: key) {
                warn("\(path.string): invalid key '\(key)' (did you mean '\(suggestion)'?)")
            } else {
                warn("\(path.string): invalid key '\(key)'")
            }
        }
    }

    /// The document of a configuration file, as a node and as a mapping, nil when it is empty. A file larger than the
    /// limit, not UTF-8, not YAML, expanding to too many values or that is not a mapping is an error.
    internal static func readDocument(at path: FilePath) throws -> (root: Node, mapping: [AnyHashable: Any])? {
        let data = try Data(contentsOf: path.url)
        guard data.count <= maximumConfigurationFileSize else {
            throw PeripheryError.usageError("\(path.string): the configuration file is \(data.count) bytes, larger than the \(maximumConfigurationFileSize) bytes limit")
        }
        guard let encodedYAML = String(data: data, encoding: .utf8) else {
            throw PeripheryError.usageError("\(path.string): the configuration file is not valid UTF-8")
        }
        guard let root = try Yams.compose(yaml: encodedYAML) else { return nil }
        guard !exceedsMaximumValueCount(root) else {
            throw PeripheryError.usageError("\(path.string): the configuration holds more than \(maximumConfigurationValueCount) values once its YAML aliases are expanded")
        }

        let document = root.any
        guard let mapping = document as? [AnyHashable: Any] else {
            throw PeripheryError.usageError("\(path.string): the configuration must be a mapping of keys to values, got \(SettingValueError.describe(document))")
        }

        return (root, mapping)
    }

    /// The configuration file to read: the given one, which must exist, or else the first existing default file.
    func configurationPath(withUserProvided path: FilePath?) throws -> FilePath? {
        if let path {
            if !path.exists {
                throw PeripheryError.pathDoesNotExist(path: path.lexicallyNormalized().string)
            }

            return path
        }

        return Self.configurationFileNames.map { FilePath($0) }.first { $0.exists }
    }

    /// The setting key that a misspelt key most likely stands for, if any is close enough.
    private func closestSettingKey(to key: String) -> String? {
        let normalized = key.lowercased().replacingOccurrences(of: "-", with: "_")
        let candidates = settings.map(\.key).sorted()

        if let exact = candidates.first(where: { $0 == normalized }) {
            return exact
        }

        let maxDistance = min(3, max(1, key.count / 4))
        let ranked = candidates.map { (key: $0, distance: normalized.editDistance(to: $0)) }

        return ranked.filter { $0.distance <= maxDistance }.min { $0.distance < $1.distance }?.key
    }

    /// Whether the document holds more values than the limit once its aliases are expanded. It counts the values
    /// without constructing them, and stops past the limit, so nested aliases cannot exhaust the memory.
    private static func exceedsMaximumValueCount(_ root: Node) -> Bool {
        var count = 0
        var pending = [root]

        while let node = pending.popLast() {
            count += 1
            guard count <= maximumConfigurationValueCount else { return true }

            switch node {
            case .scalar, .alias:
                break
            case let .mapping(mapping):
                for (key, value) in mapping {
                    pending.append(key)
                    pending.append(value)
                }
            case let .sequence(sequence):
                pending.append(contentsOf: sequence)
            }
        }

        return false
    }
}

// MARK: - Yaml Encoding

extension OutputFormat: Yams.ScalarRepresentable {
    public func represented() -> Node.Scalar {
        rawValue.represented()
    }
}

extension FilePath: Yams.ScalarRepresentable {
    public func represented() -> Node.Scalar {
        string.represented()
    }
}

extension ColorOption: Yams.ScalarRepresentable {
    public func represented() -> Node.Scalar {
        rawValue.represented()
    }
}

extension ExitCodes: Yams.ScalarRepresentable {
    public func represented() -> Node.Scalar {
        rawValue.represented()
    }
}

extension PreviewVersion: Yams.ScalarRepresentable {
    public func represented() -> Node.Scalar {
        rawValue.represented()
    }
}

extension BaselineFormat: Yams.ScalarRepresentable {
    public func represented() -> Node.Scalar {
        rawValue.represented()
    }
}

public extension Configuration {
    /// Whether the error comes from a configuration file that is not valid YAML.
    static func isMalformedFileError(_ error: Error) -> Bool {
        error is YamlError
    }
}
