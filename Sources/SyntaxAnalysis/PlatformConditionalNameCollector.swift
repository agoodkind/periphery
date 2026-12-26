import Foundation
import SourceGraph
import SwiftIfConfig
import SwiftSyntax

/// Collects the identifiers written inside `#if` blocks conditioned on the target platform
/// (`os()`, `targetEnvironment()`, `arch()`, `canImport()`).
///
/// The index store only contains the code of the compilation condition that was built, so references
/// made from the inactive branches of these blocks are invisible to the indexer. Syntax trees contain
/// every branch, which allows us to know which names are possibly referenced from another platform.
///
/// When the build configurations of the indexed units are known, the clauses that one of them compiled are skipped:
/// their references are already in the index store. A block is only narrowed this way when every condition is made
/// of `os()`, `arch()` and `targetEnvironment()` checks joined by `!`, `&&` and `||`, when it is not nested in another
/// `#if` block, and when every configuration evaluates it without a diagnostic. Otherwise the whole block is collected.
public final class PlatformConditionalNameCollector: SyntaxVisitor {
    private static let platformConditions: Set<String> = ["os", "targetEnvironment", "arch", "canImport"]

    private static let evaluableConditions: Set<String> = ["os", "arch", "targetEnvironment"]

    public private(set) var names: Set<String> = []

    private let configurations: [PlatformBuildConfiguration]
    private let hasIndexedReference: ((TokenSyntax) -> Bool)?

    /// - Parameter configurations: the configurations the file was compiled for. When empty, every clause of every
    ///   platform conditional block is collected.
    /// - Parameter hasIndexedReference: whether the index store records an explicit reference at a token. When set,
    ///   every `#if` block is considered, whatever its condition (`DEBUG`, custom flags), and the clauses with such a
    ///   token are known to be compiled.
    private init(
        configurations: [PlatformBuildConfiguration] = [],
        hasIndexedReference: ((TokenSyntax) -> Bool)? = nil
    ) {
        self.configurations = configurations
        self.hasIndexedReference = hasIndexedReference
        super.init(viewMode: .sourceAccurate)
    }

    public static func collect(
        from syntax: SourceFileSyntax,
        configurations: [PlatformBuildConfiguration] = []
    ) -> Set<String> {
        let collector = PlatformConditionalNameCollector(configurations: configurations)
        collector.walk(syntax)
        return collector.names
    }

    /// The names written in the clauses of any `#if` block, whatever its condition, that the index store does not show
    /// as compiled.
    ///
    /// A clause is compiled when an explicit reference is recorded at one of its identifiers, outside of its nested
    /// blocks: its references are already in the graph, and its nested blocks are judged on their own. Any other clause
    /// is collected whole, nested blocks included.
    ///
    /// - Parameter referenceLocations: the locations of the explicit references the index store records in the file.
    public static func collectEveryCondition(
        from syntax: SourceFileSyntax,
        file: SourceFile,
        locationConverter: SourceLocationConverter,
        referenceLocations: Set<Location>
    ) -> Set<String> {
        let builder = SourceLocationBuilder(file: file, locationConverter: locationConverter)
        let collector = PlatformConditionalNameCollector(hasIndexedReference: { token in
            referenceLocations.contains(builder.location(at: token.positionAfterSkippingLeadingTrivia))
        })
        collector.walk(syntax)
        return collector.names
    }

    override public func visit(_ node: IfConfigDeclSyntax) -> SyntaxVisitorContinueKind {
        if let hasIndexedReference {
            for clause in node.clauses {
                if let elements = clause.elements, Self.contains(hasIndexedReference, in: Syntax(elements)) {
                    walk(elements)
                } else {
                    collectNames(in: clause)
                }
            }
            return .skipChildren
        }

        guard node.clauses.contains(where: { isPlatformCondition($0.condition) }) else {
            return .visitChildren
        }

        if let uncompiledClauses = uncompiledClauses(of: node) {
            uncompiledClauses.forEach(collectNames(in:))
            // Blocks nested in a compiled clause are visited, and collected whole as they are nested.
            return .visitChildren
        }

        // The `#else` clause has no condition of its own, so the whole block is collected.
        node.clauses.forEach(collectNames(in:))
        return .skipChildren
    }

    // MARK: - Private

    /// Whether an identifier of the node satisfies the predicate, outside of the `#if` blocks nested in the node.
    private static func contains(_ predicate: (TokenSyntax) -> Bool, in node: Syntax) -> Bool {
        if node.is(IfConfigDeclSyntax.self) {
            return false
        }

        if let token = node.as(TokenSyntax.self) {
            guard case .identifier = token.tokenKind else { return false }

            return predicate(token)
        }

        return node.children(viewMode: .sourceAccurate).contains { contains(predicate, in: $0) }
    }

    private func collectNames(in clause: IfConfigClauseSyntax) {
        guard let elements = clause.elements else { return }

        for token in elements.tokens(viewMode: .sourceAccurate) {
            if case .identifier = token.tokenKind, isReference(token) {
                names.insert(token.identifier?.name ?? token.text)
            }
        }
    }

    /// Returns the clauses that none of the configurations compiled, or `nil` when they cannot be known with
    /// certainty.
    private func uncompiledClauses(of node: IfConfigDeclSyntax) -> [IfConfigClauseSyntax]? {
        guard !configurations.isEmpty,
              !isNestedInIfConfig(node),
              node.clauses.allSatisfy({ $0.condition.map(isEvaluable) ?? true })
        else { return nil }

        var compiledClauses: Set<SyntaxIdentifier> = []

        for configuration in configurations {
            let (clause, diagnostics) = node.activeClause(in: configuration)
            guard diagnostics.isEmpty else { return nil }

            if let clause {
                compiledClauses.insert(clause.id)
            }
        }

        return node.clauses.filter { !compiledClauses.contains($0.id) }
    }

    private func isNestedInIfConfig(_ node: IfConfigDeclSyntax) -> Bool {
        var parent = node.parent

        while let current = parent {
            if current.is(IfConfigClauseSyntax.self) {
                return true
            }
            parent = current.parent
        }

        return false
    }

    /// Returns `true` when the condition only combines `os()`, `arch()` and `targetEnvironment()` checks with `!`,
    /// `&&`, `||` and parentheses.
    private func isEvaluable(_ condition: ExprSyntax) -> Bool {
        if let tuple = condition.as(TupleExprSyntax.self) {
            guard tuple.elements.count == 1, let element = tuple.elements.first, element.label == nil else {
                return false
            }

            return isEvaluable(element.expression)
        }

        if let prefix = condition.as(PrefixOperatorExprSyntax.self) {
            return prefix.operator.text == "!" && isEvaluable(prefix.expression)
        }

        if let sequence = condition.as(SequenceExprSyntax.self) {
            return sequence.elements.enumerated().allSatisfy { index, element in
                if index.isMultiple(of: 2) {
                    return isEvaluable(element)
                }

                guard let binaryOperator = element.as(BinaryOperatorExprSyntax.self) else { return false }

                return ["&&", "||"].contains(binaryOperator.operator.text)
            }
        }

        if let call = condition.as(FunctionCallExprSyntax.self) {
            guard let callee = call.calledExpression.as(DeclReferenceExprSyntax.self),
                  callee.argumentNames == nil,
                  Self.evaluableConditions.contains(callee.baseName.text),
                  call.trailingClosure == nil,
                  call.additionalTrailingClosures.isEmpty,
                  call.arguments.count == 1,
                  let argument = call.arguments.first,
                  argument.label == nil,
                  let name = argument.expression.as(DeclReferenceExprSyntax.self)
            else { return false }

            return name.argumentNames == nil
        }

        return false
    }

    /// Returns `true` when the token is the name in a `DeclReferenceExprSyntax`, `IdentifierTypeSyntax`,
    /// `MemberTypeSyntax`, `MacroExpansionExprSyntax` or `MacroExpansionDeclSyntax`.
    /// Declaration names, parameter names, argument labels and the type extended by an `extension` do not refer to a
    /// declaration: writing them in a conditional block must not retain it.
    private func isReference(_ token: TokenSyntax) -> Bool {
        guard let parent = token.parent else { return false }

        if let extensionDeclaration = parent.parent?.as(ExtensionDeclSyntax.self),
           extensionDeclaration.extendedType.id == parent.id
        {
            return false
        }

        return parent.is(DeclReferenceExprSyntax.self)
            || parent.is(IdentifierTypeSyntax.self)
            || parent.is(MemberTypeSyntax.self)
            || parent.is(MacroExpansionExprSyntax.self)
            || parent.is(MacroExpansionDeclSyntax.self)
    }

    private func isPlatformCondition(_ condition: ExprSyntax?) -> Bool {
        guard let condition else { return false }

        return condition.tokens(viewMode: .sourceAccurate).contains {
            if case .identifier = $0.tokenKind {
                Self.platformConditions.contains($0.text)
            } else {
                false
            }
        }
    }
}
