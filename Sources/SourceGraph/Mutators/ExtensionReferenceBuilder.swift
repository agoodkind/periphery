import Configuration
import Foundation
import Shared

/// Folds all references and declarations that exist within an extension into the
/// class/struct that is being extended and removes the extension declaration.
final class ExtensionReferenceBuilder: GraphOnlyMutator {
    private let graph: SourceGraph

    init(graph: SourceGraph) {
        self.graph = graph
    }

    func mutate() throws {
        try Declaration.Kind.extensionKinds.forEach { try foldExtension(kind: $0) }
    }

    // MARK: - Private

    private func foldExtension(kind: Declaration.Kind) throws {
        for extensionDeclaration in graph.declarations(ofKind: kind) {
            guard let extendedTypeReference = try graph.extendedDeclarationReference(forExtension: extensionDeclaration) else { continue }
            guard let extendedDeclaration = graph.declaration(withUsr: extendedTypeReference.usr) else {
                // This is an extension on an external type and cannot be folded.
                graph.markRetained(extensionDeclaration, reason: RetentionReason(Self.self, "extension of an external type"))
                continue
            }

            // Don't fold protocol extensions as they must be treated differently.
            guard kind != .extensionProtocol else { continue }

            moveWhereClauseReferencesToMembers(extensionDeclaration: extensionDeclaration)

            extendedDeclaration.declarations.formUnion(extensionDeclaration.declarations)
            extendedDeclaration.references.formUnion(extensionDeclaration.references)
            extendedDeclaration.related.formUnion(extensionDeclaration.related)

            extensionDeclaration.declarations.forEach { $0.parent = extendedDeclaration }
            extensionDeclaration.references.forEach { $0.parent = extendedDeclaration }
            extensionDeclaration.related.forEach { $0.parent = extendedDeclaration }

            graph.markExtension(extensionDeclaration, extending: extendedDeclaration)
            graph.remove(extensionDeclaration)
        }
    }

    /// Folding the extension would make the extended type reference everything named in its where clause, e.g.
    /// `extension Box where Content == SomeType`, so the type would be retained even when none of the extension's
    /// members are used. Move those references onto the members, so they are retained only through a used member.
    /// A conditional conformance (`extension Box: P where Content: Q`) can be used without naming any member, so its
    /// where clause stays on the extended type, as do the references of an extension without members.
    private func moveWhereClauseReferencesToMembers(extensionDeclaration: Declaration) {
        let members = extensionDeclaration.declarations
        guard !members.isEmpty else { return }

        let declaresConformance = extensionDeclaration.references.union(extensionDeclaration.related)
            .contains { $0.role == .conformedType }
        guard !declaresConformance else { return }

        let whereClauseReferences = extensionDeclaration.references
            .filter { $0.kind == .normal && $0.role == .genericRequirementType }
            .sorted()

        for reference in whereClauseReferences {
            graph.remove(reference)

            for member in members.sorted() {
                let memberReference = Reference(
                    name: reference.name,
                    kind: reference.kind,
                    declarationKind: reference.declarationKind,
                    usr: reference.usr,
                    location: reference.location
                )
                memberReference.role = reference.role
                memberReference.parent = member
                graph.add(memberReference, from: member)
            }
        }
    }
}
