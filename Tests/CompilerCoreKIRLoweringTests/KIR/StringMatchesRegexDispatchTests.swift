@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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

@Suite
struct StringRegexNominalFallbackTests {
    @Test(arguments: [false, true])
    func onlyKotlinRegexNominalSelectsDeclaredContains(isKotlinRegex: Bool) throws {
        let path = "string-contains-regex.kt"
        let manager = SourceManager()
        let source = isKotlinRegex ? """
        fun use(value: String, pattern: Regex): Boolean = value.contains(pattern)
        """ : """
        package example
        class Regex
        fun use(value: String, pattern: Regex): Boolean = value.contains(pattern)
        """
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        // Supply the ordinary bundled declaration, with its real delegation shape.
        // No synthetic Regex name or unbound compatibility dispatch is needed.
        _ = manager.addFile(path: "__bundled_kotlin/text/ContainsFixture.kt", contents: Data("""
        package kotlin.text
        public class Regex {
            public fun containsMatchIn(input: String): Boolean = true
        }
        public operator fun String.contains(regex: Regex): Boolean =
            regex.containsMatchIn(this)
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringContainsNominalDispatch", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        if !isKotlinRegex {
            try runFrontendSyntaxPhases(context)
            try SemaPhase().run(context)
            #expect(context.diagnostics.hasError, "Foreign Regex must not select kotlin.text.contains")
            return
        }
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let target = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "text", "contains"].map(context.interner.intern)
        ))
        let signature = try #require(sema.symbols.functionSignature(for: target))
        #expect(signature.receiverType == sema.types.stringType)
        #expect(signature.returnType == sema.types.booleanType)
        let function = try findKIRFunction(named: "use", in: module, interner: context.interner)
        let calls = kirCalls(to: target, in: function.body)
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        #expect(call.arguments.count == 2)
        #expect(call.arguments.compactMap(module.arena.expr) ==
            function.params.map { KIRExprKind.symbolRef($0.symbol) })
        let result = try #require(call.result)
        #expect(module.arena.exprType(result) == sema.types.booleanType)
        #expect(function.body.contains(.returnValue(result)))
        #expect(!call.canThrow)
        #expect(call.thrownResult == nil)
        #expect(kirCalls(in: function.body).allSatisfy {
            context.interner.resolve($0.callee) != "__kk_string_contains_regex_flat"
        })
    }

    @Test
    func declaredUserRegexExtensionKeepsItsOwnCall() throws {
        let ctx = try kirContext(from: """
            package example
            class Regex
            fun String.contains(pattern: Regex): Boolean = true
            fun use(value: String, pattern: Regex): Boolean = value.contains(pattern)
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let chosen = try #require(sema.symbols.lookup(fqName: ["example", "contains"].map(ctx.interner.intern)))
        let body = try findKIRFunctionBody(named: "use", in: module, interner: ctx.interner)
        #expect(kirCalls(to: chosen, in: body).count == 1)
        #expect(kirCalls(in: body).allSatisfy { ctx.interner.resolve($0.callee) != "__kk_string_contains_regex_flat" })
    }

    @Test
    func unrelatedRegexRequiresAnApplicableDeclaration() throws {
        _ = try semaContext(from: """
            package example
            class Regex
            fun invalid(value: String, pattern: Regex): Boolean = value.contains(pattern)
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
    }
}
