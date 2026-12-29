@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CInteropReadValueExtensionResolutionTests {
    // A declaration-only stand-in for an extension supplied by a CInterop
    // producer. The nullable result keeps this fixture independent of memory.
    private let producer = """
    package kotlinx.cinterop
    public fun <T : CStructVar> T.readValue(): CValue<T>? = null
    """

    @Test func importedGenericExtensionResolvesByDeclaration() throws {
        let ctx = try semaContext(from: [producer, """
        package consumer
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.readValue
        import kotlinx.cinterop.readValue as snapshot

        fun <T : CStructVar> direct(value: T): CValue<T>? = value.readValue()
        fun <T : CStructVar> aliased(value: T): CValue<T>? = value.snapshot()
        """])
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var seen: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = ctx.interner.resolve(callee)
            guard name == "readValue" || name == "snapshot" else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlinx", "cinterop", "readValue"])
            #expect(binding.substitutedTypeArguments.count == 1)
            seen.insert(name)
        }
        #expect(seen == ["readValue", "snapshot"])
    }

    @Test func importAndUpperBoundAreStillRequired() throws {
        _ = try semaContext(from: [producer, """
        package unimported
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue

        fun <T : CStructVar> missing(value: T): CValue<T>? = value.readValue()
        """, """
        package wrongreceiver
        import kotlinx.cinterop.readValue

        fun bad(value: String) = value.readValue()
        """], expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "readValue"),
            .error("KSWIFTK-SEMA-BOUND"),
        ])
    }

    @Test func privateProducerExtensionCannotBeImported() throws {
        let privateProducer = """
        package kotlinx.cinterop
        private fun <T : CStructVar> T.readValue(): CValue<T>? = null
        """
        _ = try semaContext(from: [privateProducer, """
        package consumer
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.readValue

        fun <T : CStructVar> inaccessible(value: T): CValue<T>? = value.readValue()
        """], expecting: [
            .error("KSWIFTK-SEMA-0040", containing: "readValue"),
            .error("KSWIFTK-SEMA-0024", containing: "readValue"),
        ])
    }
}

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
        guard case let .safeMemberCall(_, _, _, args, _) = ast.arena.expr(call) else {
            Issue.record("Expected safe member call")
            return
        }
        let argument = try #require(args.first)
        let argumentType = try #require(sema.bindings.exprType(for: argument.expr))
        guard case let .functionType(lambda) = sema.types.kind(of: argumentType) else {
            Issue.record("Expected a typed scope lambda")
            return
        }
        #expect(sema.types.makeNonNullable(lambda.returnType) == sema.types.intType)
        #expect(lambda.receiver != nil)
        #expect(lambda.params.isEmpty)
    }

}

@Suite
struct GenericSafeExtensionReceiverTests {
    @Test func preservesCallerTypeParameterThroughAnIntersectionBound() throws {
        _ = try semaContext(from: """
        interface Left
        interface Right
        class Copy<T>(val value: T)

        fun <T> T.copied(): Copy<T> where T : Left, T : Right = Copy(this)
        fun <T> copy(value: T?): Copy<T>? where T : Left, T : Right = value?.copied()
        """)
    }

    @Test func preservesNominalAndCompetingExtensionResolution() throws {
        let ctx = try semaContext(from: """
        interface Labelled { fun label(): String }

        fun Labelled.nominal(): String = label()
        fun <T : Labelled> T.choose(key: String): String = key
        fun Labelled.choose(disambiguator: Int = 0): String = "other"

        fun <T : Labelled> useNominal(receiver: T?): String? = receiver?.nominal()
        fun <T : Labelled> useOverloaded(receiver: T?): String? = receiver?.choose()
        """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .safeMemberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = ctx.interner.resolve(callee)
            guard name == "nominal" || name == "choose" else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if name == "choose" {
                #expect(signature.parameterTypes == [sema.types.intType])
                #expect(signature.valueParameterHasDefaultValues == [true])
                #expect(signature.typeParameterSymbols.isEmpty)
            } else {
                #expect(signature.parameterTypes.isEmpty)
            }
            calls.insert(name)
        }
        #expect(calls == ["nominal", "choose"])
    }

    @Test func cinteropProducerExtensionRetainsItsTypeArgument() throws {
        _ = try semaContext(from: ["""
        package kotlinx.cinterop
        public fun <T : CStructVar> T.readValue(): CValue<T>? = null
        """, """
        package consumer
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.readValue

        fun <T : CStructVar> copied(value: T?): CValue<T>? = value?.readValue()
        """])
    }
}
