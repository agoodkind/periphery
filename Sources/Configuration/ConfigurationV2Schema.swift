public extension Configuration {
    /// Where the JSON Schema of the configuration format 2 is published.
    static let v2SchemaURL = "https://raw.githubusercontent.com/agoodkind/periphery/main/schemas/config-v2.json"

    /// The JSON Schema (draft-07) of the configuration format 2, `schemas/config-v2.json`: one object per section in
    /// the order of `ConfigurationV2.Section`, one property per key of the model. The type and description of a key
    /// come from the format 1 key that `ConfigurationKeyMapping` maps to it.
    func jsonSchemaV2() -> String {
        let sections = ConfigurationV2.Section.allCases.map { section in
            (section.rawValue, schema(of: section))
        }

        let document: JSONValue = .object([
            ("$schema", .string("http://json-schema.org/draft-07/schema#")),
            ("$id", .string(Self.v2SchemaURL)),
            ("title", .string("periphery configuration, format 2")),
            ("description", .string("(4.0 preview) Configuration file of periphery that declares 'version: 2', with the options grouped by section. A file without 'version' uses the format 1 of periphery.schema.json, which stays supported.")),
            ("type", .string("object")),
            ("required", .array([.string("version")])),
            ("additionalProperties", .bool(false)),
            ("properties", .object([
                ("version", .object([("description", .string("Format of the configuration file.")), ("const", .int(2))])),
            ] + topLevelProperties() + [
                ("extends", Self.extendsSchema),
                ("overrides", Self.overridesSchema),
            ] + sections)),
            ("definitions", .object([
                ("reportExcludeEntry", Self.reportExcludeEntrySchema),
                ("ruleState", .object([("type", .string("string")), ("enum", .array([.string("on"), .string("off")]))])),
            ])),
        ])

        return document.serialized() + "\n"
    }

    // MARK: - Private

    private static let sectionDescriptions: [ConfigurationV2.Section: String] = [
        .project: "The project to scan.",
        .build: "How the project is built and indexed.",
        .exclude: "Files and targets left out of the index or of the results.",
        .rules: "Rules to check, by id: on or off ('periphery list-rules').",
        .retain: "Declarations kept although they look unused.",
        .analysis: "Options of the analysis that are not a rule.",
        .report: "The results and how they are written.",
        .baseline: "The baseline of accepted results.",
        .variants: "(4.0 preview) The builds scanned together, one per variant.",
    ]

    /// Keys whose format 1 description does not fit, because the value is inverted or gathers several keys.
    private static let v2Descriptions: [String: String] = [
        "retain.public": "Retain all public declarations, recommended for framework and library projects.",
        "retain.objc": "Objective-C declarations to retain: 'off', 'annotated' (@objc / @objcMembers), 'accessible' (also NSObject subclasses), or a list of them.",
        "retain.properties_of": "Protocols whose conforming types keep all their properties.",
        "retain.platform_conditional": "Retain declarations unavailable on a platform or referenced from platform conditional compilation blocks.",
        "report.update_check": "Check for a new version.",
    ]

    /// The keys of the top level beside `version`, typed and described from their format 1 key.
    private func topLevelProperties() -> [(String, JSONValue)] {
        ConfigurationKeyMapping.topLevelKeys.compactMap { key in
            guard let setting = settings.first(where: { $0.key == key }) else { return nil }

            let description = (Self.settingDescriptions[key] ?? "") + " Format 1: '\(key)'."
            return (key, .object([("description", .string(description))] + Self.v2TypeMembers(of: setting.kind)))
        }
    }

    private func schema(of section: ConfigurationV2.Section) -> JSONValue {
        let properties = section.modelKeys.map { key in
            (key, section == .rules ? Self.ruleSchema(key) : schema(ofKey: key, in: section))
        }

        return .object([
            ("description", .string(Self.sectionDescriptions[section] ?? section.rawValue)),
            ("type", .string("object")),
            ("additionalProperties", .bool(false)),
            ("properties", .object(properties)),
        ])
    }

    private static let extendsSchema: JSONValue = {
        let path: JSONValue = .object([("type", .string("string"))])
        return .object([
            ("description", .string("Files of the format 2 whose values this file starts from, relative to this file: one path or a list, a later file winning over an earlier one, this file over all of them.")),
            ("oneOf", .array([path, .object([("type", .string("array")), ("items", path)])])),
        ])
    }()

    private static let overridesSchema: JSONValue = {
        let rules = ConfigurationV2Overrides.overridableRules.keys.map(\.rawValue).sorted()
        let entry: JSONValue = .object([
            ("type", .string("object")),
            ("additionalProperties", .bool(false)),
            ("properties", .object([
                ("modules", .object([("description", .string("Module names the entry applies to.")), ("type", .string("array")), ("items", .object([("type", .string("string"))]))])),
                ("paths", .object([("description", .string("Source file globs the entry applies to, relative to this file.")), ("type", .string("array")), ("items", .object([("type", .string("string"))]))])),
                ("retain", .object([
                    ("type", .string("object")),
                    ("additionalProperties", .bool(false)),
                    ("properties", .object([
                        ("public", .object([("description", .string("Retain the public declarations of 'modules' (true only).")), ("const", .bool(true))])),
                        ("all", .object([("description", .string("Retain every declaration of the files of 'paths' (true only).")), ("const", .bool(true))])),
                    ])),
                ])),
                ("rules", .object([
                    ("description", .string("Rules turned off for the files of 'paths'.")),
                    ("type", .string("object")),
                    ("additionalProperties", .bool(false)),
                    ("properties", .object(rules.map { ($0, .object([("const", .string("off"))])) })),
                ])),
            ])),
            ("anyOf", .array([.object([("required", .array([.string("modules")]))]), .object([("required", .array([.string("paths")]))])])),
        ])
        return .object([
            ("description", .string("(4.0 preview) Settings for some modules or files: 'retain.public: true' for 'modules', 'retain.all: true' or rules turned off for 'paths'.")),
            ("type", .string("array")),
            ("items", entry),
        ])
    }()

    private static func ruleSchema(_ id: String) -> JSONValue {
        let rule = RuleIdentifier(rawValue: id)
        var description = rule?.summary ?? id
        description += rule?.isEnabledByDefault == true ? ". On by default." : ". Off by default."
        if rule?.v1Key == nil {
            description += " Always checked: it cannot be turned off."
        }

        return .object([("description", .string(description)), ("$ref", .string("#/definitions/ruleState"))])
    }

    private func schema(ofKey key: String, in section: ConfigurationV2.Section) -> JSONValue {
        let path = ConfigurationKeyMapping.Path(section, key)
        let sources = ConfigurationKeyMapping.entries.filter { entry in entry.destination.slots.contains { $0.path == path } }
        let v1Keys = sources.map(\.v1Key)
        let v1Description = v1Keys.first.flatMap { Self.settingDescriptions[$0] } ?? ""
        let description = (Self.v2Descriptions[path.description] ?? v1Description) + " Format 1: " + v1Keys.map { "'\($0)'" }.joined(separator: ", ") + "."
        var members: [(String, JSONValue)] = [("description", .string(description))]

        switch sources.first?.destination {
        case let .value(_, inverted) where inverted:
            members.append(("type", .string("boolean")))
        case .listMember:
            let cases = sources.compactMap { entry -> String? in
                guard case let .listMember(_, member) = entry.destination else { return nil }

                return member
            }
            let items: JSONValue = .object([("type", .string("string")), ("enum", .array(cases.map { .string($0) }))])
            if key == "objc" {
                members.append(("oneOf", .array([
                    .object([("type", .string("string")), ("enum", .array([.string("off")] + cases.map { .string($0) }))]),
                    .object([("type", .string("array")), ("items", items)]),
                ])))
            } else {
                members += [("type", .string("array")), ("items", items)]
            }
        default:
            if let setting = v1Keys.first.flatMap({ v1Key in settings.first { $0.key == v1Key } }) {
                members += Self.v2TypeMembers(of: setting.kind)
                if let defaultValue = setting.defaultJSONValue {
                    members.append(("default", defaultValue))
                }
            }
        }

        return .object(members)
    }

    /// The type of a format 1 kind in the format 2, where a list is always written as a list.
    private static func v2TypeMembers(of kind: SettingValueKind) -> [(String, JSONValue)] {
        let stringType: JSONValue = .object([("type", .string("string"))])

        switch kind {
        case .bool, .boolOrStringList:
            return [("type", .string("boolean"))]
        case .int:
            return [("type", .string("integer"))]
        case .string, .path:
            return [("type", .string("string"))]
        case .stringList, .pathList:
            return [("type", .string("array")), ("items", stringType)]
        case let .enumeration(cases):
            return [("type", .string("string")), ("enum", .array(cases.map { .string($0) }))]
        case let .intEnumeration(cases):
            return [("type", .string("integer")), ("enum", .array(cases.map { .int($0) }))]
        case .reportExclude:
            return [("type", .string("array")), ("items", .object([("$ref", .string("#/definitions/reportExcludeEntry"))]))]
        }
    }
}
