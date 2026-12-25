@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringNullableQueriesDeclarationTests {
    @Test(arguments: ["isNullOrEmpty", "isNullOrBlank"])
    func missingStringQueryDiagnosedWithoutBundledDeclarations(name: String) throws {
        let context = try analyze("fun test(s: String?): Boolean = s.\(name)()", declareText: false)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func declaredNullableQueriesRetainReceiverContract() throws {
        let context = try analyze("""
        fun empty(s: String?): Int = if (!s.isNullOrEmpty()) s.length else -1
        fun blank(s: CharSequence?): Int = if (!s.isNullOrBlank()) s.length else -1
        """, declareText: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = context.interner.resolve(callee)
            guard ["isNullOrEmpty", "isNullOrBlank"].contains(name) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", name])
            names.append(name)
        }
        #expect(names == ["isNullOrEmpty", "isNullOrBlank"])
    }

    private func analyze(_ source: String, declareText: Bool) throws -> CompilationContext {
        let manager = SourceManager()
        let input = "nullable-string-declarations.kt"
        _ = manager.addFile(path: input, contents: Data(source.utf8))
        if declareText {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let receiver = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: receiver.path, contents: receiver.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/contracts/ContractFixture.kt", contents: Data("""
            package kotlin.contracts
            @RequiresOptIn annotation class ExperimentalContracts
            interface Returns { infix fun implies(value: Boolean): Unit }
            interface ContractBuilder { fun returns(value: Any?): Returns }
            fun contract(builder: ContractBuilder.() -> Unit) {}
            """.utf8), origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/NullableStringFixture.kt", contents: Data("""
            package kotlin.text
            import kotlin.contracts.ExperimentalContracts
            import kotlin.contracts.contract
            @OptIn(ExperimentalContracts::class)
            fun CharSequence?.isNullOrEmpty(): Boolean {
                contract { returns(false) implies (this@isNullOrEmpty != null) }
                return this == null
            }
            @OptIn(ExperimentalContracts::class)
            fun CharSequence?.isNullOrBlank(): Boolean {
                contract { returns(false) implies (this@isNullOrBlank != null) }
                return this == null
            }
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringNullableQueriesDeclaration", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}

@Suite
struct StringEmptyOverloadResolutionTests {
    @Test
    func selectedDependentReturnTypesWidenAndKeepSafeCallNullability() throws {
        let context = try analyze("""
        fun direct(value: String): Any = value.ifEmpty { 41 }
        fun safe(value: String?): Any? = value?.ifBlank { 42 }
        fun nominal(value: CharSequence): Any? = value.ifEmpty { null }
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var count = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            let name: InternedString
            let safe: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?:
                name = callee
                safe = false
            case let .safeMemberCall(_, callee, _, _, _)?:
                name = callee
                safe = true
            default:
                continue
            }
            guard ["ifEmpty", "ifBlank"].contains(context.interner.resolve(name)) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(decl.fqName.map(context.interner.resolve) == ["kotlin", "text", context.interner.resolve(name)])
            #expect(binding.substitutedTypeArguments.count == 2)
            let result = try #require(sema.bindings.exprType(for: id))
            #expect(result != sema.types.stringType && result != sema.types.makeNullable(sema.types.stringType))
            if safe {
                #expect(sema.types.makeNonNullable(result) != result)
            }
            count += 1
        }
        #expect(count == 3)
    }

    @Test(arguments: [false, true])
    func missingOrInapplicableHelpersAreDiagnosed(bundled: Bool) throws {
        for name in ["ifEmpty", "ifBlank"] {
            let calls = bundled
                ? ["value.\(name)(41)"]
                : ["value.\(name)(41)", #"value.\#(name) { "fallback" }"#]
            for call in calls {
                let context = try analyze("fun invalid(value: String) { \(call) }", bundled: bundled)
                let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
                #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
            }
        }
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-empty-overload.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/EmptyOverloadFixture.kt", contents: Data("""
            package kotlin.text
            fun <C, R> C.ifEmpty(defaultValue: () -> R): R where C : CharSequence, C : R = defaultValue()
            fun <C, R> C.ifBlank(defaultValue: () -> R): R where C : CharSequence, C : R = defaultValue()
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringEmptyOverload", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
