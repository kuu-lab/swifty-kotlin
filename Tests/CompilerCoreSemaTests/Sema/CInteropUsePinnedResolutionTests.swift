@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CInteropUsePinnedResolutionTests {
    @Test(arguments: ["usePinned", "withPinned", "*"])
    func importedUsePinnedKeepsInlineScopeBinding(mode: String) throws {
        let importLine = switch mode {
        case "withPinned": "import kotlinx.cinterop.usePinned as withPinned"
        case "*": "import kotlinx.cinterop.*"
        default: "import kotlinx.cinterop.usePinned"
        }
        let name = mode == "withPinned" ? mode : "usePinned"
        let ctx = try kirContext(from: """
        \(importLine)

        fun first(value: ByteArray): Byte {
            value.\(name)(block = { return value[0] })
        }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .memberCall(_, callee, _, _, _) = expression {
                return callee == ctx.interner.intern(name)
            }
            return false
        }.first)
        #expect(sema.bindings.scopeFunctionKind(for: call) == .scopeUsePinned)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.flags.contains(.inlineFunction) == true)
    }

    @Test
    func usePinnedRequiresVisibleImport() throws {
        _ = try semaContext(from: """
        fun missing(value: ByteArray): Int = value.usePinned { 1 }
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func usePinnedRejectsWrongArgumentLabel() throws {
        _ = try semaContext(from: """
        import kotlinx.cinterop.usePinned

        fun bad(value: ByteArray): Int = value.usePinned(wrong = { 1 })
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func sameNameExtensionUsesOrdinaryResolution() throws {
        let ctx = try semaContext(from: """
        private fun ByteArray.usePinned(work: () -> String): String = work()
        fun local(value: ByteArray): String = value.usePinned(work = { "local" })
        """)
        let sema = try #require(ctx.sema)
        let ordinary = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("usePinned")]))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == ordinary })
    }

    @Test
    func safeCallKeepsNullableResultAndInlineScope() throws {
        let ctx = try kirContext(from: """
        import kotlinx.cinterop.usePinned

        fun first(value: ByteArray?): Int? = value?.usePinned { 1 }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .safeMemberCall(_, callee, _, _, _) = expression {
                return callee == ctx.interner.intern("usePinned")
            }
            return false
        }.first)
        #expect(sema.bindings.scopeFunctionKind(for: call) == .scopeUsePinned)
        #expect(sema.bindings.exprType(for: call) == sema.types.makeNullable(sema.types.intType))
    }

}
