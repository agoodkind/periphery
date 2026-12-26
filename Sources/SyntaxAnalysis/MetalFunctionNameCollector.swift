import Foundation
import SourceGraph
import SwiftSyntax

/// Collects the Swift expressions that name a Metal function: the `name:` argument of `makeFunction(name:)` and its
/// variants, and of `MTLFunctionStitchingFunctionNode(name:)`, and the value assigned to a `name` property.
///
/// Only an assignment to `MTLFunctionDescriptor.name` names a Metal function, which the indexer confirms from the
/// index store at the position of the `name` token.
///
/// SwiftUI looks a shader up by name through `ShaderLibrary`: a dynamic member (`ShaderLibrary.default.ripple`,
/// `ShaderLibrary.bundle(.module).ripple`, `ShaderLibrary.ripple`), its `[dynamicMember:]` subscript, and the `name:`
/// argument of `ShaderFunction(library:name:)` name a Metal function too. A lookup on any other expression, such as
/// a variable, a property, a parameter or a call returning a `ShaderLibrary`, names one only when the index store
/// records a reference to the `ShaderLibrary` dynamic member subscript at its member, or at its `[`.
///
/// It also collects the calls that create a Metal library from something other than the `.metal` files of the
/// project: `makeLibrary(source:)`, `makeLibrary(URL:)`, `makeLibrary(filepath:)`, `makeLibrary(data:)`,
/// `makeLibrary(stitchedDescriptor:)`, and anything involving an `MTLBinaryArchive`.
public final class MetalFunctionNameCollector: SyntaxVisitor {
    public struct Candidate: Hashable {
        public let reference: MetalFunctionNameReference
        /// The position the index store must confirm: the `name` token of an assignment, or the member or the `[` of a
        /// lookup whose base is not syntactically a `ShaderLibrary`; `nil` when the syntax alone is enough.
        public let propertyLocation: Location?
    }

    public struct Result {
        public let candidates: [Candidate]
        public let runtimeLibrarySites: [MetalRuntimeLibrarySite]
    }

    private static let runtimeLibraryLabels: Set = ["source", "URL", "filepath", "data", "stitchedDescriptor"]
    private static let binaryArchiveNames: Set = ["MTLBinaryArchive", "makeBinaryArchive"]

    private static let callNames: Set = ["makeFunction", "MTLFunctionStitchingFunctionNode"]
    private static let shaderLibraryMembers: Set = ["default", "bundle", "init", "self", "Type"]

    public private(set) var candidates: [Candidate] = []

    public private(set) var runtimeLibrarySites: [MetalRuntimeLibrarySite] = []

    private let sourceLocationBuilder: SourceLocationBuilder

    init(sourceLocationBuilder: SourceLocationBuilder) {
        self.sourceLocationBuilder = sourceLocationBuilder
        super.init(viewMode: .sourceAccurate)
    }

    public static func collect(
        from syntax: SourceFileSyntax,
        file: SourceFile,
        locationConverter: SourceLocationConverter
    ) -> Result {
        let builder = SourceLocationBuilder(file: file, locationConverter: locationConverter)
        let collector = MetalFunctionNameCollector(sourceLocationBuilder: builder)
        collector.walk(syntax)
        return Result(candidates: collector.candidates, runtimeLibrarySites: collector.runtimeLibrarySites)
    }

    override public func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let calleeName: String? = if let memberAccess = node.calledExpression.as(MemberAccessExprSyntax.self) {
            memberAccess.declName.baseName.text
        } else if let reference = node.calledExpression.as(DeclReferenceExprSyntax.self) {
            reference.baseName.text
        } else {
            nil
        }

        if let calleeName, Self.callNames.contains(calleeName),
           let argument = node.arguments.first, argument.label?.text == "name"
        {
            candidates.append(Candidate(reference: reference(to: argument.expression), propertyLocation: nil))
        }

        if calleeName == "ShaderFunction",
           let argument = node.arguments.first(where: { $0.label?.text == "name" })
        {
            candidates.append(Candidate(reference: reference(to: argument.expression), propertyLocation: nil))
        }

        if let calleeName {
            collectRuntimeLibrary(calleeName: calleeName, call: node)
        }

        return .visitChildren
    }

    override public func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        guard let base = node.base, node.declName.argumentNames == nil,
              !Self.isAssignmentTarget(node)
        else { return .visitChildren }

        let name = node.declName.baseName.text
        guard !Self.shaderLibraryMembers.contains(name) else { return .visitChildren }

        let location = sourceLocationBuilder.location(at: node.declName.baseName.positionAfterSkippingLeadingTrivia)
        let reference = MetalFunctionNameReference(name: name, location: location)
        // A library held by a variable, a property, a parameter or a call result is only known from the index.
        let lookupLocation = Self.isShaderLibrary(base) ? nil : location
        candidates.append(Candidate(reference: reference, propertyLocation: lookupLocation))
        return .visitChildren
    }

    override public func visit(_ node: SubscriptCallExprSyntax) -> SyntaxVisitorContinueKind {
        guard let argument = node.arguments.first, argument.label?.text == "dynamicMember",
              node.arguments.count == 1
        else { return .visitChildren }

        let lookupLocation = Self.isShaderLibrary(node.calledExpression)
            ? nil
            : sourceLocationBuilder.location(at: node.leftSquare.positionAfterSkippingLeadingTrivia)
        candidates.append(Candidate(reference: reference(to: argument.expression), propertyLocation: lookupLocation))
        return .visitChildren
    }

    override public func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
        if node.name.text == "MTLBinaryArchive" {
            addRuntimeLibrarySite(call: "MTLBinaryArchive", at: node.positionAfterSkippingLeadingTrivia)
        }

        return .visitChildren
    }

    override public func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        let elements = Array(node.elements)

        for (index, element) in elements.enumerated() where element.is(AssignmentExprSyntax.self) {
            guard index > 0, index + 1 < elements.count else { continue }

            collectAssignment(to: elements[index - 1], value: elements[index + 1])
        }

        return .visitChildren
    }

    override public func visit(_ node: InfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        if node.operator.is(AssignmentExprSyntax.self) {
            collectAssignment(to: node.leftOperand, value: node.rightOperand)
        }

        return .visitChildren
    }

    // MARK: - Private

    /// Whether the expression is a SwiftUI shader library: `ShaderLibrary`, `ShaderLibrary.default`,
    /// `ShaderLibrary.bundle(_:)` or `ShaderLibrary(url:)`.
    private static func isShaderLibrary(_ expression: ExprSyntax) -> Bool {
        if let reference = expression.as(DeclReferenceExprSyntax.self) {
            return reference.baseName.text == "ShaderLibrary"
        }
        if let memberAccess = expression.as(MemberAccessExprSyntax.self), let base = memberAccess.base {
            return memberAccess.declName.baseName.text == "default" && isShaderLibrary(base)
        }
        if let call = expression.as(FunctionCallExprSyntax.self) {
            if let memberAccess = call.calledExpression.as(MemberAccessExprSyntax.self), let base = memberAccess.base {
                return ["bundle", "init"].contains(memberAccess.declName.baseName.text) && isShaderLibrary(base)
            }
            return isShaderLibrary(call.calledExpression)
        }
        return false
    }

    /// Whether the member is assigned to: a `ShaderLibrary` lookup is read-only, and an assigned `name` member is
    /// confirmed as a `MTLFunctionDescriptor.name` at the same position.
    private static func isAssignmentTarget(_ node: MemberAccessExprSyntax) -> Bool {
        if let infix = node.parent?.as(InfixOperatorExprSyntax.self) {
            return infix.leftOperand.id == node.id && infix.operator.is(AssignmentExprSyntax.self)
        }
        guard let list = node.parent?.as(ExprListSyntax.self) else { return false }

        let elements = Array(list)
        guard let index = elements.firstIndex(where: { $0.id == node.id }), index + 1 < elements.count else { return false }

        return elements[index + 1].is(AssignmentExprSyntax.self)
    }

    private func collectRuntimeLibrary(calleeName: String, call node: FunctionCallExprSyntax) {
        let position = node.positionAfterSkippingLeadingTrivia

        if calleeName == "makeLibrary", let label = node.arguments.first?.label?.text,
           Self.runtimeLibraryLabels.contains(label)
        {
            addRuntimeLibrarySite(call: "makeLibrary(\(label):)", at: position)
        } else if Self.binaryArchiveNames.contains(calleeName) {
            addRuntimeLibrarySite(call: calleeName, at: position)
        }
    }

    private func addRuntimeLibrarySite(call: String, at position: AbsolutePosition) {
        runtimeLibrarySites.append(MetalRuntimeLibrarySite(call: call, location: sourceLocationBuilder.location(at: position)))
    }

    private func collectAssignment(to target: ExprSyntax, value: ExprSyntax) {
        guard let memberAccess = target.as(MemberAccessExprSyntax.self),
              memberAccess.base != nil,
              memberAccess.declName.baseName.text == "name"
        else { return }

        let propertyLocation = sourceLocationBuilder.location(at: memberAccess.declName.baseName.positionAfterSkippingLeadingTrivia)
        candidates.append(Candidate(reference: reference(to: value), propertyLocation: propertyLocation))
    }

    private func reference(to expression: ExprSyntax) -> MetalFunctionNameReference {
        let location = sourceLocationBuilder.location(at: expression.positionAfterSkippingLeadingTrivia)
        let name = expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue
        return MetalFunctionNameReference(name: name, location: location)
    }
}
