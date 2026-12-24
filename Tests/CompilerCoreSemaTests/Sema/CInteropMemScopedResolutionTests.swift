@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CInteropMemScopedResolutionTests {
    @Test(arguments: ["direct", "alias", "wildcard", "qualified"])
    func resolvesTheDeclaredReceiverLambda(mode: String) throws {
        let (importLine, call) = switch mode {
        case "alias": ("import kotlinx.cinterop.memScoped as memoryScope", "memoryScope")
        case "wildcard": ("import kotlinx.cinterop.*", "memScoped")
        case "qualified": ("", "kotlinx.cinterop.memScoped")
        default: ("import kotlinx.cinterop.memScoped", "memScoped")
        }
        let ctx = try kirContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.MemScope
        \(importLine)

        fun scope(): Int = \(call)(block = {
            fun verifyReceiver(scope: MemScope): Int = 42
            verifyReceiver(this)
        })
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let memScoped = ["kotlinx", "cinterop", "memScoped"].map(ctx.interner.intern)
        let callID = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            guard let callee = sema.bindings.callBinding(for: $0)?.chosenCallee else { return false }
            return sema.symbols.symbol(callee)?.fqName == memScoped
        })
        #expect(sema.bindings.scopeFunctionKind(for: callID) == .scopeMemScoped)
        let binding = try #require(sema.bindings.callBinding(for: callID))
        #expect(binding.parameterMapping == [0: 0])
        #expect(binding.substitutedTypeArguments == [sema.types.intType])
        let module = try #require(ctx.kir)
        let instructions = try findKIRFunctionBody(named: "scope", in: module, interner: ctx.interner)
        #expect(instructions.contains {
            if case .beginFinallyGuard = $0 { return true }
            return false
        })
        #expect(instructions.contains {
            if case .endFinallyGuard = $0 { return true }
            return false
        })
        #expect(!instructions.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == binding.chosenCallee }
            return false
        })
    }

    @Test(arguments: ["wrong = { 1 }", "block = { 1 }, { 2 }"])
    func rejectsInvalidDeclaredArgumentShape(arguments: String) throws {
        _ = try semaContext(from: """
        import kotlinx.cinterop.memScoped

        fun bad(): Int = memScoped(\(arguments))
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func doesNotTreatSameSpellingAsAnIntrinsic() throws {
        let ctx = try kirContext(from: """
        private fun memScoped(work: () -> Int): Int = work()
        fun ordinary(): Int = memScoped(work = { 42 })
        """)
        let sema = try #require(ctx.sema)
        let callee = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("memScoped")]))
        let caller = try #require(sema.bindings.callBindings.first { $0.value.chosenCallee == callee })
        #expect(sema.bindings.scopeFunctionKind(for: caller.key) == nil)
    }

    @Test
    func explicitResultTypeConstrainsTheBlock() throws {
        let ctx = try kirContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun infer(): Int = memScoped<Int> {
            alloc<IntVar>()
            42
        }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ast.arena.exprs.indices.contains {
            sema.bindings.scopeFunctionKind(for: ExprID(rawValue: Int32($0))) == .scopeMemScoped
        })
        _ = try semaContext(from: """
        import kotlinx.cinterop.memScoped

        fun bad() = memScoped<String> { 42 }
        """, expecting: [.error(atLeast: true)])
    }

}
