import Foundation
import JVMFrontendSyntax

package final class JVMSourceValidationPhase: CompilerPhase {
    package static let name = JVMSourceValidation.phaseName

    package init() {}

    package func run(_ ctx: CompilationContext) throws {
        let services = JVMSourceGrammar.Services(
            contents: { ctx.sourceManager.contents(of: $0) },
            resolve: { ctx.interner.resolve($0) },
            isLabelName: { $0.isLabelName },
            isNullableReferenceMarker: { $0.isNullableReferenceMarker },
            annotationNextIndex: { tokens, start, typeContext in
                guard let parsed = AnnotationParsingSupport.parseAnnotation(
                    from: tokens, start: start, interner: ctx.interner,
                    allowUseSiteTarget: false, typeContext: typeContext
                ), parsed.invalidUseSiteTargetRange == nil else { return nil }
                return parsed.nextIndex
            },
            endOfTypeArguments: { AnnotationParsingSupport.endOfTypeArguments(in: $0, at: $1) },
            continuesExpressionBeforeNewline: { LeanParser.continuesExpressionBeforeNewline($0, diagnostics: ctx.diagnostics) },
            nullableReferenceSeparator: { TypeRefParserCore.nullableReferenceSeparator(in: $0) }
        )
        JVMSourceValidation.run(
            files: ctx.tokensByFile, services: services,
            isUserSource: { ctx.sourceManager.origin(of: $0) == .user },
            reportError: { code, message, range in ctx.diagnostics.error(code, message, range: range) }
        )
    }
}
