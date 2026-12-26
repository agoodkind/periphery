import Foundation
import SwiftSyntax

extension LocalizedStringSyntaxVisitor {
    /// The catalogue key of a string literal. An interpolated literal maps to the format key Foundation derives
    /// from it: each interpolation becomes a format specifier (`%lld` for an integer literal, `%lf` for a
    /// floating-point literal, the `specifier:` argument when given, `%@` otherwise) and a literal `%` is escaped
    /// as `%%`. Since the type of an interpolated value is unknown, catalogue keys are matched against interpolated
    /// keys with each specifier treated as a wildcard.
    ///
    /// AppIntents names the parameters in the key and escapes nothing: `Summary("Open \(\.$file)")` is extracted as
    /// `Open ${file}`.
    static func localizationKey(of literal: StringLiteralExprSyntax) -> String? {
        if let value = literal.representedLiteralValue {
            return value
        }

        var key = ""
        let isAppIntentsKey = literal.segments.contains {
            $0.as(ExpressionSegmentSyntax.self).flatMap(appIntentsParameterName(of:)) != nil
        }

        for segment in literal.segments {
            switch segment {
            case let .stringSegment(stringSegment):
                let segmentLiteral = literal.with(\.segments, [.stringSegment(stringSegment)])
                guard let value = segmentLiteral.representedLiteralValue else { return nil }

                key += isAppIntentsKey ? value : value.replacingOccurrences(of: "%", with: "%%")
            case let .expressionSegment(expressionSegment):
                key += appIntentsParameterName(of: expressionSegment).map { "${\($0)}" } ?? formatSpecifier(for: expressionSegment)
            }
        }

        return key
    }

    /// The name AppIntents gives to an interpolated parameter: `name` for the key path of a projected value, e.g.
    /// `\.$name` or `\Intent.$name`, and `applicationName` for the `.applicationName` of an App Shortcut phrase.
    private static func appIntentsParameterName(of segment: ExpressionSegmentSyntax) -> String? {
        guard let expression = segment.expressions.first?.expression else { return nil }

        if let member = expression.as(MemberAccessExprSyntax.self) {
            return member.base == nil && member.declName.baseName.text == "applicationName" ? "applicationName" : nil
        }

        guard let component = expression.as(KeyPathExprSyntax.self)?.components.last?.component,
              let name = component.as(KeyPathPropertyComponentSyntax.self)?.declName.baseName.text,
              name.hasPrefix("$")
        else { return nil }

        return String(name.dropFirst())
    }

    private static func formatSpecifier(for segment: ExpressionSegmentSyntax) -> String {
        if let specifier = segment.expressions.first(where: { $0.label?.text == "specifier" }),
           let literal = specifier.expression.as(StringLiteralExprSyntax.self),
           let value = literal.representedLiteralValue
        {
            return value
        }

        guard segment.expressions.count == 1, let expression = segment.expressions.first?.expression else { return "%@" }

        var value = expression
        if let prefix = value.as(PrefixOperatorExprSyntax.self) {
            value = prefix.expression
        }

        if value.is(IntegerLiteralExprSyntax.self) {
            return "%lld"
        }

        if value.is(FloatLiteralExprSyntax.self) {
            return "%lf"
        }

        return "%@"
    }
}
