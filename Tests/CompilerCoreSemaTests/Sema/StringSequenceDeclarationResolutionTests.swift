@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringSequenceDeclarationResolutionTests {
    @Test(arguments: [false, true])
    func noArgumentFallbackDoesNotEraseTypeArguments(safe: Bool) throws {
        let access = safe ? "?." : "."
        let receiverType = safe ? "String?" : "String"
        let context = makeContextFromSource("""
        fun String.lines(): Int = 1
        fun String.lineSequence(): Int = 2
        fun String.asSequence(): Int = 3
        fun test(x: \(receiverType)) {
            x\(access)lines<Int>()
            x\(access)lineSequence<Int>()
            x\(access)asSequence<Int>()
        }
        """, includeStdlib: false)
        try runSema(context)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        for name in ["lines", "lineSequence", "asSequence"] {
            let call = try #require(firstExprID(in: ast) { _, expr in
                switch expr {
                case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                    return context.interner.resolve(callee) == name
                default: return false
                }
            })
            let range = try #require(ast.arena.exprRange(call))
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(context.errorDiagnostics.contains { diagnostic in
                diagnostic.primaryRange.map { range.contains($0) } == true
            }, "Expected a declaration diagnostic for \(name), not fallback success")
        }
    }

    @Test
    func ordinaryGenericExtensionStillAcceptsItsOwnTypeArgument() throws {
        let context = makeContextFromSource("""
        fun String.lines(): Int = 1
        fun <T : String> String.lines(): T = this as T
        fun ordinary(x: String): String = x.lines<String>()
        """, includeStdlib: false)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            if case let .memberCall(_, callee, _, _, _) = expr { return context.interner.resolve(callee) == "lines" }
            return false
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.typeParameterSymbols.count == 1)
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(context.interner.resolve) == ["lines"])
        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
    }

    @Test
    func bootstrapDoesNotInventMissingStringDeclarations() throws {
        let context = makeContextFromSource("""
        fun bootstrap(x: String) {
            x.lines()
            x.lineSequence()
            x.asSequence()
        }
        """, includeStdlib: false)
        try runSema(context)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        for name in ["lines", "lineSequence", "asSequence"] {
            let call = try #require(firstExprID(in: ast) { _, expr in
                if case let .memberCall(_, callee, _, _, _) = expr { return context.interner.resolve(callee) == name }
                return false
            })
            let range = try #require(ast.arena.exprRange(call))
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(context.errorDiagnostics.contains { diagnostic in
                diagnostic.primaryRange.map { range.contains($0) } == true
            }, "An undeclared standard-library operation must not produce a bodyless call")
        }
    }

    @Test
    func actualDeclarationsBindWithoutBundledStdlib() throws {
        let context = makeContextFromSource("""
        fun String.lines(): String = this
        fun String.lineSequence(): String = this
        fun String.asSequence(): String = this
        fun ordinary(x: String, y: String?) {
            x.lines()
            x.lineSequence()
            x.asSequence()
            y?.lines()
        }
        """, includeStdlib: false)
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let expected = Set(["lines", "lineSequence", "asSequence"].map(context.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, InternedString, Bool)? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _) where expected.contains(name): return (id, name, false)
            case let .safeMemberCall(_, name, _, _, _) where expected.contains(name): return (id, name, true)
            default: return nil
            }
        }
        #expect(calls.count == 4)
        for (id, name, safe) in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(binding.chosenCallee == context.symbol(context.interner.resolve(name)))
            let expectedType = safe ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType
            #expect(sema.bindings.exprType(for: id) == expectedType)
        }
    }
}
