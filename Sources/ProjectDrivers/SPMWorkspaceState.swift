import Foundation
import Shared
import SystemPackage

/// The state SwiftPM writes at the root of a scratch path when it resolves the dependencies of a build, and Xcode in
/// `SourcePackages`: it names every dependency of the graph, those of the dependencies included. Its format is internal
/// to SwiftPM, so what cannot be read is a problem to warn about, never a failure of the scan.
struct SPMWorkspaceState {
    static let fileName = "workspace-state.json"

    /// The dependencies given by `.package(path:)`, directly or by another package. A `localSourceControl` dependency,
    /// a repository given by a path with a version, is not one: SwiftPM clones it in the scratch path.
    private(set) var localPackages: Set<FilePath> = []
    /// Why some local packages, or all of them, are not known.
    private(set) var problems: [String] = []

    /// The kinds of the other packages, which SwiftPM and Xcode fetch rather than read in place.
    private static let otherKinds: Set<String> = ["root", "localSourceControl", "remoteSourceControl", "registry"]

    /// Reads the state in the scratch path. A dependency that is not understood is left aside with a problem naming it,
    /// and the others are kept; a file that is missing or cannot be read gives a problem and no package.
    init(scratchPath: FilePath) {
        let file = scratchPath.appending(Self.fileName)
        guard file.exists else {
            problems.append("there is no '\(Self.fileName)' in the SwiftPM scratch path '\(scratchPath)'")
            return
        }

        let contents: SPMWorkspaceStateContents
        do {
            contents = try JSONDecoder().decode(SPMWorkspaceStateContents.self, from: Data(contentsOf: file.url))
        } catch {
            let reason = (error as? DecodingError)?.readableReason() ?? error.localizedDescription
            problems.append("cannot read '\(file)': \(reason)")
            return
        }

        for dependency in contents.object.dependencies {
            let kind = dependency.packageRef.kind
            let name = dependency.packageRef.identity ?? "unnamed"
            if kind == "fileSystem" {
                if let path = dependency.state?.path.map({ FilePath($0) }), path.isAbsolute {
                    localPackages.insert(path)
                } else {
                    problems.append("the dependency '\(name)' has no absolute path in '\(file)'")
                }
            } else if !Self.otherKinds.contains(kind) {
                problems.append("the dependency '\(name)' has the unknown kind '\(kind)' in '\(file)'")
            }
        }
    }
}

/// The part of the state file that names the dependencies.
private struct SPMWorkspaceStateContents: Decodable {
    struct Object: Decodable {
        let dependencies: [SPMWorkspaceStateDependency]
    }

    let object: Object
}

private struct SPMWorkspaceStateDependency: Decodable {
    struct PackageReference: Decodable {
        let identity: String?
        let kind: String
    }

    struct State: Decodable {
        let path: String?
    }

    let packageRef: PackageReference
    let state: State?
}
