import Extensions
import Foundation
import Yams

/// Checks a `version: 2` document against `ConfigurationV2`: unknown keys, values of the wrong type and invalid enum
/// values are all collected, each with the place of its key or value; the entries left decode into the model.
enum ConfigurationV2Validation {
    struct Problem: Equatable {
        let mark: Mark?
        let message: String

        func formatted(file: String) -> String {
            guard let mark else { return "\(file): \(message)" }

            return "\(file):\(mark.line):\(mark.column): \(message)"
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.mark?.line == rhs.mark?.line && lhs.mark?.column == rhs.mark?.column && lhs.message == rhs.message
        }
    }

    /// The model of the valid entries of the document, nil when the document itself cannot be decoded, and the
    /// problems of the other entries.
    static func validate(_ root: Node) -> (model: ConfigurationV2?, problems: [Problem]) {
        let unknown = unknownKeys(in: root)
        var problems = unknown.map { Problem(mark: $0.mark, message: $0.message) }
        // The decoder ignores unknown keys, except in `rules` whose keys are decoded: they are dropped first.
        var node = unknown.reduce(root) { removing($1.path[...], from: $0) ?? $0 }

        while true {
            do {
                return try (YAMLDecoder().decode(ConfigurationV2.self, from: node), problems)
            } catch let error as DecodingError {
                let codingPath = error.fullCodingPath
                let steps = codingPath.map(Step.init)
                let valueNode = self.node(at: steps, in: root)
                problems.append(Problem(mark: valueNode?.mark, message: "\(dotted(steps)): \(reason(of: error, node: valueNode))"))

                // The entry holding the value is dropped, so that the next decoding reports the next problem.
                let entry = codingPath.prefix { $0.intValue == nil }.map(\.stringValue)
                guard !entry.isEmpty, let pruned = removing(entry[...], from: node) else { return (nil, problems) }

                node = pruned
            } catch {
                problems.append(Problem(mark: nil, message: "\(error)"))
                return (nil, problems)
            }
        }
    }

    /// Where the value at a dotted path of the document is, e.g. `retain.public` or `overrides.0.paths`, a number
    /// being the index of a list entry.
    static func mark(ofPath path: String, in root: Node) -> Mark? {
        node(at: path.split(separator: ".").map { Int($0).map(Step.index) ?? .key(String($0)) }, in: root)?.mark
    }

    // MARK: - Private

    private enum Step {
        case key(String)
        case index(Int)

        init(_ key: CodingKey) {
            self = key.intValue.map { .index($0) } ?? .key(key.stringValue)
        }
    }

    private struct UnknownKey {
        let path: [String]
        let mark: Mark?
        let message: String
    }

    private static let topLevelKeys = ["version", "extends", "overrides"] + ConfigurationKeyMapping.topLevelKeys + ConfigurationV2.Section.allCases.map(\.rawValue)

    private static func unknownKeys(in root: Node) -> [UnknownKey] {
        guard case let .mapping(mapping) = root else { return [] }

        return mapping.flatMap { key, value -> [UnknownKey] in
            let name = name(of: key)

            if let section = ConfigurationV2.Section(rawValue: name) {
                return unknownKeys(in: value, of: section)
            }
            if name == "overrides" {
                return unknownKeysOfOverrides(in: value)
            }
            if topLevelKeys.contains(name) {
                return []
            }

            let suggestion = topLevelSuggestion(for: name).map { " (did you mean '\($0)'?)" } ?? ""
            return [UnknownKey(path: [name], mark: key.mark, message: "unknown key '\(name)'\(suggestion)")]
        }
    }

    private static func unknownKeys(in node: Node, of section: ConfigurationV2.Section) -> [UnknownKey] {
        // A section that is not a mapping is reported by the decoder.
        guard case let .mapping(mapping) = node else { return [] }

        let known = section.modelKeys

        return mapping.flatMap { key, value -> [UnknownKey] in
            let name = name(of: key)
            let path = [section.rawValue, name]

            guard known.contains(name) else {
                // Rule ids are written with dashes, the other keys with underscores.
                let normalized = section == .rules ? name.lowercased().replacingOccurrences(of: "_", with: "-") : name.lowercased().replacingOccurrences(of: "-", with: "_")
                let suggestion = closest(to: normalized, among: known).map { " (did you mean '\(section.rawValue).\($0)'?)" } ?? ""
                return [UnknownKey(path: path, mark: key.mark, message: "unknown key '\(path.joined(separator: "."))'\(suggestion)")]
            }

            if section == .exclude, name == ExcludeSectionV2.CodingKeys.report.stringValue {
                return unknownKeysOfReportExclusions(in: value)
            }
            return []
        }
    }

    /// The keys of the `{path, kinds}` entries of `exclude.report` other than these two. They are not dropped: the
    /// decoder ignores them.
    private static func unknownKeysOfReportExclusions(in node: Node) -> [UnknownKey] {
        guard case let .sequence(entries) = node else { return [] }

        return entries.enumerated().flatMap { index, entry -> [UnknownKey] in
            guard case let .mapping(mapping) = entry else { return [] }

            return mapping.compactMap { key, _ in
                let name = name(of: key)
                guard name != "path", name != "kinds" else { return nil }

                return UnknownKey(path: [], mark: key.mark, message: "unknown key '\(name)' in 'exclude.report[\(index)]', expected 'path' and 'kinds'")
            }
        }
    }

    /// The keys of the entries of `overrides`, and of their `retain`, that the model does not read. They are not
    /// dropped: the decoder ignores them. The rule ids are checked when the entry is applied.
    private static func unknownKeysOfOverrides(in node: Node) -> [UnknownKey] {
        guard case let .sequence(entries) = node else { return [] }

        return entries.enumerated().flatMap { index, entry -> [UnknownKey] in
            guard case let .mapping(mapping) = entry else { return [] }

            return mapping.flatMap { key, value -> [UnknownKey] in
                let name = name(of: key)
                let entryPath = "overrides[\(index)]"

                if name == OverrideV2.CodingKeys.retain.stringValue, case let .mapping(retain) = value {
                    let known = OverrideRetainV2.CodingKeys.allCases.map(\.stringValue)
                    return retain.compactMap { retainKey, _ in
                        let retainName = self.name(of: retainKey)
                        guard !known.contains(retainName) else { return nil }

                        return UnknownKey(path: [], mark: retainKey.mark, message: "unknown key '\(entryPath).retain.\(retainName)', expected \(quotedList(known))")
                    }
                }

                let known = OverrideV2.CodingKeys.allCases.map(\.stringValue)
                guard !known.contains(name) else { return [] }

                return [UnknownKey(path: [], mark: key.mark, message: "unknown key '\(entryPath).\(name)', expected \(quotedList(known))")]
            }
        }
    }

    private static func quotedList(_ names: [String]) -> String {
        let quoted = names.map { "'\($0)'" }
        return quoted.dropLast().joined(separator: ", ") + (quoted.count > 1 ? " or " : "") + (quoted.last ?? "")
    }

    /// The format 2 path of a format 1 key given at the top level, else the closest section name.
    private static func topLevelSuggestion(for name: String) -> String? {
        let normalized = name.lowercased().replacingOccurrences(of: "-", with: "_")

        if let path = ConfigurationKeyMapping.destination(ofV1Key: normalized)?.slots.first?.path {
            return path.description
        }
        return closest(to: normalized, among: topLevelKeys)
    }

    private static func closest(to key: String, among candidates: [String]) -> String? {
        // A transposition costs two edits: a key of six letters or more allows it.
        let maxDistance = min(3, max(1, (key.count + 2) / 4))

        return candidates
            .map { (candidate: $0, distance: key.editDistance(to: $0)) }
            .filter { $0.distance <= maxDistance }
            .min { ($0.distance, $0.candidate) < ($1.distance, $1.candidate) }?
            .candidate
    }

    private static func reason(of error: DecodingError, node: Node?) -> String {
        switch error {
        case let .typeMismatch(type, context):
            guard let expected = describeExpected(type) else { return context.debugDescription }

            return "expected \(expected), got \(describe(node))"
        case let .keyNotFound(key, _):
            return "missing '\(key.stringValue)'"
        case let .valueNotFound(type, _):
            return "expected \(describeExpected(type) ?? "a value"), got nothing"
        case let .dataCorrupted(context):
            return context.debugDescription
        @unknown default:
            return "\(error)"
        }
    }

    private static func describeExpected(_ type: Any.Type) -> String? {
        if type == Bool.self {
            return "a boolean"
        }
        if type == Int.self {
            return "an integer"
        }
        if type == String.self {
            return "a string"
        }

        let name = String(describing: type)
        if name.hasPrefix("Array") || name.hasPrefix("[") || name.contains("Unkeyed") || name.contains("Sequence") {
            return "a list"
        }
        if name.hasPrefix("Dictionary") || name.contains("Keyed") || name.contains("Mapping") {
            return "a mapping"
        }
        return nil
    }

    private static func describe(_ node: Node?) -> String {
        switch node {
        case let .scalar(scalar):
            "'\(scalar.string)'"
        case .mapping:
            "a mapping"
        case .sequence:
            "a list"
        case .alias, nil:
            "another value"
        }
    }

    private static func dotted(_ steps: [Step]) -> String {
        steps.reduce(into: "") { result, step in
            switch step {
            case let .key(key):
                result += result.isEmpty ? "'\(key)" : ".\(key)"
            case let .index(index):
                result += "[\(index)]"
            }
        } + "'"
    }

    private static func node(at steps: [Step], in root: Node) -> Node? {
        var node = root

        for step in steps {
            switch (node, step) {
            case let (.mapping(mapping), .key(key)):
                guard let child = mapping.first(where: { name(of: $0.key) == key })?.value else { return node }

                node = child
            case let (.sequence(sequence), .index(index)):
                guard sequence.indices.contains(index) else { return node }

                node = sequence[index]
            default:
                return node
            }
        }

        return node
    }

    /// The node without the entry at the path, nil when there is no such entry.
    private static func removing(_ path: ArraySlice<String>, from node: Node) -> Node? {
        guard let key = path.first, case let .mapping(mapping) = node else { return nil }

        var found = false
        var pairs: [(Node, Node)] = []

        for (entryKey, value) in mapping {
            guard name(of: entryKey) == key else {
                pairs.append((entryKey, value))
                continue
            }

            found = true

            if path.count > 1 {
                guard let pruned = removing(path.dropFirst(), from: value) else { return nil }

                pairs.append((entryKey, pruned))
            }
        }

        return found ? .mapping(Node.Mapping(pairs, mapping.tag, mapping.style, mapping.mark)) : nil
    }

    private static func name(of key: Node) -> String {
        key.string ?? "\(key)"
    }
}

private extension DecodingError {
    /// The path of the value at fault, the missing key included.
    var fullCodingPath: [CodingKey] {
        switch self {
        case let .keyNotFound(key, context):
            context.codingPath + [key]
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            context.codingPath
        @unknown default:
            []
        }
    }
}
