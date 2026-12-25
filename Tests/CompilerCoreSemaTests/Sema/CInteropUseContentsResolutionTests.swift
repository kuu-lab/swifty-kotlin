@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CInteropUseContentsResolutionTests {
    @Test(arguments: ["useContents", "contents", "*"])
    func importedUseContentsKeepsReceiverLambdaIntrinsic(mode: String) throws {
        let importLine = switch mode {
        case "contents": "import kotlinx.cinterop.useContents as contents"
        case "*": "import kotlinx.cinterop.*"
        default: "import kotlinx.cinterop.useContents"
        }
        let name = mode == "contents" ? mode : "useContents"
        let ctx = try kirContext(from: """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        \(importLine)

        fun <T : CStructVar> project(value: CValue<T>): T = value.\(name)(block = { this })
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .memberCall(_, callee, _, _, _) = expression {
                return callee == ctx.interner.intern(name)
            }
            return false
        }.first)
        #expect(sema.bindings.scopeFunctionKind(for: call) == .scopeUseContents)
    }

    @Test
    func useContentsRequiresVisibleImport() throws {
        _ = try semaContext(from: """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue

        fun missing(value: CValue<CStructVar>): Int = value.useContents { 1 }
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func useContentsRejectsWrongArgumentLabel() throws {
        _ = try semaContext(from: """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.useContents

        fun bad(value: CValue<CStructVar>): Int = value.useContents(wrong = { 1 })
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func sameNameExtensionUsesOrdinaryResolution() throws {
        let ctx = try semaContext(from: """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue

        private fun CValue<CStructVar>.useContents(work: () -> String): String = work()
        fun local(value: CValue<CStructVar>): String = value.useContents(work = { "local" })
        """)
        let sema = try #require(ctx.sema)
        let ordinary = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("useContents")]))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == ordinary })
    }

    @Test
    func lexicalOverloadWithoutApplicableArgumentShapeDoesNotHideImport() throws {
        let ctx = try kirContext(from: """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.useContents

        private fun CValue<CStructVar>.useContents(extra: Int, work: () -> Int): Int = work() + extra
        fun project(value: CValue<CStructVar>): CStructVar = value.useContents(block = { this })
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ast.arena.exprs.indices.contains {
            sema.bindings.scopeFunctionKind(for: ExprID(rawValue: Int32($0))) == .scopeUseContents
        })
    }

    @Test
    func customMemberWithIntrinsicSpellingRemainsOrdinary() throws {
        let ctx = try kirContext(from: """
        import kotlinx.cinterop.useContents

        class Wrapper {
            fun useContents(block: () -> Int): Int = block()
        }
        fun test(wrapper: Wrapper): Int = wrapper.useContents { 42 }
        """)
        let sema = try #require(ctx.sema)
        let chosen = try #require(sema.symbols.lookup(fqName: ["Wrapper", "useContents"].map(ctx.interner.intern)))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == chosen })
    }

    @Test
    func safeCallKeepsNullableResultAndIntrinsic() throws {
        let ctx = try kirContext(from: """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.useContents

        fun project(value: CValue<CStructVar>?): Int? = value?.useContents { 42 }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .safeMemberCall(_, callee, _, _, _) = expression {
                return callee == ctx.interner.intern("useContents")
            }
            return false
        }.first)
        #expect(sema.bindings.scopeFunctionKind(for: call) == .scopeUseContents)
        #expect(sema.bindings.exprType(for: call) == sema.types.makeNullable(sema.types.intType))
    }

}
