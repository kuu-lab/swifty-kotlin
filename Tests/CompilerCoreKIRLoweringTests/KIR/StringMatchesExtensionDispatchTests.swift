import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringMatchesExtensionDispatchTests {
    @Test(arguments: [false, true])
    func keepsSelectedMatchesExtensionAndResultType(lexical: Bool) throws {
        let path = "string-matches-user.kt"
        let manager = SourceManager()
        let source = lexical ? """
        package user
        fun String.matches(candidate: Int): Int = candidate + 1
        fun direct(value: String): Int = value.matches(41)
        fun safe(value: String?): Int? = value?.matches(41)
        """ : """
        fun direct(value: String, regex: Regex): Boolean = value.matches(regex)
        fun safe(value: String?, regex: Regex): Boolean? = value?.matches(regex)
        """
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if !lexical {
            _ = manager.addFile(path: "__bundled_kotlin/text/MatchesFixture.kt", contents: Data("""
            package kotlin.text
            public class Regex
            public infix fun String.matches(regex: Regex): Boolean = true
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringMatchesDispatch", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for name in ["direct", "safe"] {
            let fn = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(name) else { return nil }
                return function
            }.first)
            let calls = fn.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      let declaration = sema.symbols.symbol(symbol),
                      declaration.name == context.interner.intern("matches") else { return nil }
                return symbol
            }
            let target = try #require(calls.first)
            #expect(calls.count == 1)
            let declaration = try #require(sema.symbols.symbol(target))
            #expect(declaration.fqName.map(context.interner.resolve) ==
                (lexical ? ["user", "matches"] : ["kotlin", "text", "matches"]))
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(signature.returnType == (lexical ? sema.types.intType : sema.types.booleanType))
        }
    }
}
