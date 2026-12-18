#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TypeArgumentsLeanParityTests {

    @Test
    func typeArgumentLookaheadBudgetAndCache() throws {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex("<T\n" + String(repeating: "private ", count: limit) + "T>")
        let modifierStart = 2
        let afterModifiers = modifierStart + limit
        try #require(lexed.tokens.indices.contains(afterModifiers))

        let uncached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        _ = uncached.parseTypeArguments()
        #expect(uncached.stream.index == modifierStart)
        #expect(uncached.typeArgumentModifierLookahead.count == limit)
        #expect(uncached.typeArgumentModifierLookahead[afterModifiers - 1] == true)
        let budgetDiagnostic = uncached.diagnostics.diagnostics.first { $0.code == "KSWIFTK-PARSE-0007" }
        #expect(budgetDiagnostic?.primaryRange == lexed.tokens[afterModifiers].range)
        #expect(uncached.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])

        let cached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        cached.typeArgumentModifierLookahead[afterModifiers] = false
        _ = cached.parseTypeArguments()
        #expect(cached.stream.atEOF())
        #expect(cached.typeArgumentModifierLookahead.count == limit + 1)
        #expect(cached.typeArgumentModifierLookahead[modifierStart] == false)
        #expect(cached.diagnostics.diagnostics.isEmpty)

        let annotation = lex("<T\n" + String(repeating: "@A ", count: limit + 1) + "T>")
        let annotated = KotlinParser(
            tokens: annotation.tokens, interner: annotation.interner, diagnostics: annotation.diagnostics
        )
        _ = annotated.parseTypeArguments()
        #expect(annotated.stream.index == modifierStart)
        #expect(annotation.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])
        let excessiveAnnotation = try #require(annotation.tokens.dropFirst(modifierStart + limit * 2).first)
        #expect(annotation.diagnostics.diagnostics.first?.primaryRange == excessiveAnnotation.range)
    }
}
#endif
