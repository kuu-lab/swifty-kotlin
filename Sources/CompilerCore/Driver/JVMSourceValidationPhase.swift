import Foundation
import JVMFrontendSyntax

final class JVMSourceValidationPhase: CompilerPhase {
    static let name = "JVMSourceValidation"

    func run(_ ctx: CompilationContext) throws {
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
        for file in ctx.tokensByFile.filter({ ctx.sourceManager.origin(of: $0.0) == .user }).sorted(by: { $0.0.rawValue < $1.0.rawValue }) {
            var grammar = JVMSourceGrammar(tokens: file.1, services: services)
            do { try grammar.file() }
            catch {
                ctx.diagnostics.error("KSWIFTK-JVM-0001", "Unsupported or invalid syntax in JVM M11 source.", range: grammar.currentRange)
            }
        }
    }
}
