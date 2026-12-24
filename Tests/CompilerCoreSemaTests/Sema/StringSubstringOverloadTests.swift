import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringSubstringOverloadTests {
    @Test(arguments: [false, true])
    func structuralStringUsesOrdinaryNumericOverloads(lexical: Bool) throws {
        let context = makeSubstringContext(
            source: lexical
                ? """
                package custom
                fun String.substring(startIndex: Int): String = "local"
                fun oneIndex(input: String): String = input.substring(1)
                fun twoIndices(input: String): String = input.substring(startIndex = 1, endIndex = 2)
                fun nullable(input: String?): String? = input?.substring(1)
                """
                : """
                fun oneIndex(input: String): String = input.substring(1)
                fun twoIndices(input: String): String = input.substring(startIndex = 1, endIndex = 2)
                fun nullable(input: String?): String? = input?.substring(1)
                """,
            includeSourceDeclarations: true
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for (caller, arity) in [("oneIndex", 1), ("twoIndices", 2), ("nullable", 1)] {
            let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(caller) else { return nil }
                return function
            }.first)
            let resolved = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, operands, _, _, _, _, _) = instruction,
                      operands.count == arity + 1,
                      sema.symbols.symbol(symbol)?.name == context.interner.intern("substring") else {
                    return nil
                }
                return symbol
            }
            let callee = try #require(resolved.count == 1 ? resolved.first : nil)
            let expected = lexical && arity == 1
                ? ["custom", "substring"] : ["kotlin", "text", "substring"]
            #expect(sema.symbols.symbol(callee)?.fqName == expected.map(context.interner.intern))
            #expect(sema.symbols.functionSignature(for: callee)?.parameterTypes == Array(repeating: sema.types.intType, count: arity))
        }
    }

    @Test(arguments: [false, true])
    func unsupportedSubstringRetainsOrdinaryDiagnostics(bundledSource: Bool) throws {
        let context = makeSubstringContext(
            source: bundledSource
                ? "fun invalid(input: String): String = input.substring(\"not an index\")"
                : "fun absent(input: String): String = input.substring(1)",
            includeSourceDeclarations: bundledSource
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let expectedCode = bundledSource ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == expectedCode })
    }

    private func makeSubstringContext(source: String, includeSourceDeclarations: Bool) -> CompilationContext {
        let path = "substring-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if includeSourceDeclarations {
            // Keep the bundled numeric overload shapes, without pulling in their implementation dependencies.
            _ = manager.addFile(path: "__bundled_kotlin/text/StringSubstringSlice.kt", contents: Data("""
            package kotlin.text

            public fun String.substring(startIndex: Int): String = "one"
            public fun String.substring(startIndex: Int, endIndex: Int): String = "two"
            """.utf8), origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(moduleName: "StringSubstringOverloadTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
    }
}
