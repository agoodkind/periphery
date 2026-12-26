import Shared
import SystemPackage
import Yams

/// A configuration file as shown in messages, and its absolute location.
struct V2FileName {
    let shown: FilePath
    let absolute: FilePath

    var directory: FilePath {
        absolute.removingLastComponent()
    }

    init(_ shown: FilePath) {
        self.shown = shown
        absolute = (shown.isAbsolute ? shown : FilePath.current.pushing(shown)).lexicallyNormalized()
    }
}

/// A `version: 2` file read by `Configuration.loadV2`, with the problems found before its values are applied.
struct V2File {
    let name: V2FileName
    let root: Node
    let model: ConfigurationV2?
    let problems: [ConfigurationV2Validation.Problem]

    /// The file and the files it extends, in the order their values apply: depth first in the order of `extends`, each
    /// file after the files it extends. A file reached twice through two branches is read once, the first time. A
    /// missing extended file, a file of the format 1 and a cycle are problems of the `extends` entry that names them.
    static func collect(root: Node, name: V2FileName) -> [Self] {
        var files: [Self] = []
        collect(root: root, name: name, chain: [], into: &files)
        return files
    }

    // MARK: - Private

    /// `chain` holds the files that extend the file, the first one being the file loaded.
    private static func collect(root: Node, name: V2FileName, chain: [V2FileName], into files: inout [Self]) {
        let validation = ConfigurationV2Validation.validate(root)
        let extending = chain + [name]
        var problems = validation.problems

        for (index, base) in (validation.model?.extends?.paths ?? []).enumerated() {
            let extended = V2FileName(name.shown.removingLastComponent().pushing(FilePath(base)).lexicallyNormalized())

            do {
                if let start = extending.firstIndex(where: { $0.absolute == extended.absolute }) {
                    let cycle = (extending[start...] + [extended]).map(\.shown.string).joined(separator: " -> ")
                    throw PeripheryError.usageError("'extends' forms a cycle: \(cycle)")
                }
                guard !files.contains(where: { $0.name.absolute == extended.absolute }) else { continue }
                guard extended.absolute.exists else {
                    throw PeripheryError.usageError("'extends' names '\(base)', which does not exist (\(extended.shown.string))")
                }

                let document = try Configuration.readDocument(at: extended.shown)
                guard let document, try Configuration.version(of: document.mapping, path: extended.shown) == 2 else {
                    throw PeripheryError.usageError("'extends' names '\(base)', a file of the format 1: an extended file must declare 'version: 2'")
                }

                collect(root: document.root, name: extended, chain: extending, into: &files)
            } catch {
                let mark = ConfigurationV2Validation.mark(ofPath: isList(extendsIn: root) ? "extends.\(index)" : "extends", in: root)
                problems.append(ConfigurationV2Validation.Problem(mark: mark, message: message(of: error, extending: base)))
            }
        }

        files.append(Self(name: name, root: root, model: validation.model, problems: problems))
    }

    private static func isList(extendsIn root: Node) -> Bool {
        guard case .sequence = root.mapping?["extends"] else { return false }

        return true
    }

    private static func message(of error: Error, extending base: String) -> String {
        if case let PeripheryError.usageError(message) = error {
            return message
        }

        return "'extends' names '\(base)', which cannot be read: \(error)"
    }
}
