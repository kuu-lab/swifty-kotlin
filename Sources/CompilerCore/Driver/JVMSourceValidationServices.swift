import JVMFrontendSyntax

/// The shared Core lexer/parser remains authoritative for these operations.
/// JVMFrontend owns the phase and its lower grammar runner owns validation.
package enum JVMSourceValidationServices {
    package static func make(in ctx: CompilationContext) -> JVMSourceGrammar.Services {
        return JVMSourceGrammar.Services(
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
    }
}
