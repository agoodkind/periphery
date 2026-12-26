import Configuration
import Foundation
import Shared

final class DefaultConstructorReferenceBuilder: GraphOnlyMutator {
    private let graph: SourceGraph

    init(graph: SourceGraph) {
        self.graph = graph
    }

    func mutate() {
        referenceDefaultConstructors()
        referenceSoleClassConstructors()
        referenceDestructors()
    }

    // MARK: - Private

    private func referenceDefaultConstructors() {
        let defaultConstructors = graph.declarations(ofKind: .functionConstructor).filter {
            // Some initializers are referenced internally, e.g by JSONEncoder/Decoder so we need
            // to assume they are referenced.
            $0.name == "init()" || $0.isImplicit
        }

        for constructor in defaultConstructors {
            if let parent = constructor.parent {
                for usr in constructor.usrs {
                    let reference = Reference(
                        name: constructor.name,
                        kind: .normal,
                        declarationKind: .functionConstructor,
                        usr: usr,
                        location: parent.location
                    )
                    reference.parent = parent
                    graph.add(reference, from: parent)
                }
            }
        }
    }

    /// Removing the only initializer of a class would leave it without any initializer, which
    /// fails to compile if it has stored properties without default values. Implicit initializers,
    /// such as the ones a macro like SwiftData's `@Model` adds, do not count: they are not a
    /// replacement for the explicit initializer. A class whose own stored properties all have
    /// default values compiles without it, and so does a convenience initializer, which never
    /// initializes the stored properties itself.
    private func referenceSoleClassConstructors() {
        for classDecl in graph.declarations(ofKind: .class) where hasStoredPropertyWithoutDefaultValue(classDecl) {
            let constructors = classDecl.declarations.filter { $0.kind == .functionConstructor && !$0.isImplicit }
            guard constructors.count == 1,
                  let constructor = constructors.first,
                  !constructor.modifiers.contains("convenience")
            else { continue }

            for usr in constructor.usrs {
                let reference = Reference(
                    name: constructor.name,
                    kind: .normal,
                    declarationKind: .functionConstructor,
                    usr: usr,
                    location: classDecl.location
                )
                reference.parent = classDecl
                graph.add(reference, from: classDecl)
            }
        }
    }

    private static let computedAccessorKinds: Set<Declaration.Kind> = [
        .functionAccessorGetter,
        .functionAccessorSetter,
        .functionAccessorRead,
        .functionAccessorModify,
        .functionAccessorAddress,
        .functionAccessorMutableaddress,
    ]

    /// Optional variables default to nil. Constants and property wrappers are kept conservatively:
    /// `let value: T? = nil` and a wrapper without a default initializer still need an initializer.
    private func hasStoredPropertyWithoutDefaultValue(_ classDecl: Declaration) -> Bool {
        classDecl.declarations.contains { property in
            guard property.kind == .varInstance,
                  !property.isImplicit,
                  !property.modifiers.contains("lazy"),
                  !property.hasNonNilInitialValue
            else { return false }

            let isComputed = property.declarations.contains {
                Self.computedAccessorKinds.contains($0.kind) && !$0.isImplicit
            }
            guard !isComputed else { return false }

            return property.isConstant || !property.isOptionalType || !property.attributes.isEmpty
        }
    }

    private func referenceDestructors() {
        for destructor in graph.declarations(ofKind: .functionDestructor) {
            if let parent = destructor.parent {
                for usr in destructor.usrs {
                    let reference = Reference(
                        name: destructor.name,
                        kind: .normal,
                        declarationKind: .functionDestructor,
                        usr: usr,
                        location: parent.location
                    )
                    reference.parent = parent
                    graph.add(reference, from: parent)
                }
            }
        }
    }
}
