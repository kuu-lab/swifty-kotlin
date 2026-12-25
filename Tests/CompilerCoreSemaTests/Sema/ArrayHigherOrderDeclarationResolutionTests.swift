@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ArrayReductionAccumulatorResolutionTests {
    @Test
    func declaredArrayReductionsAllowAccumulatorSupertype() throws {
        let ctx = try semaContext(from: """
        interface Value
        class Item : Value
        class Result : Value
        fun inferred(vararg values: Item): Value =
            values.reduce { _: Value, _ -> Result() }
        fun indexed(values: Array<out Item>): Value =
            values.reduceIndexed<Value, Item> { _, _, _ -> Result() }
        fun nullable(values: Array<out Item>): Value? =
            values.reduceOrNull { _: Value, _ -> Result() }
        fun indexedNullable(values: Array<out Item>): Value? =
            values.reduceIndexedOrNull<Value, Item> { _, _, _ -> Result() }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        for name in ["reduce", "reduceIndexed", "reduceOrNull", "reduceIndexedOrNull"] {
            let ids = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            #expect(ids.count == 1)
            let id = try #require(ids.first)
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = binding.chosenCallee
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(info) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal array receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(info.classSymbol))
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "Array"])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func unrelatedAccumulatorAndUnknownLabelAreRejected() throws {
        let ctx = try semaContext(from: """
        interface Value
        class Item : Value
        fun bad(values: Array<out Item>): Value =
            values.reduce<Value, Item> { _, _ -> "wrong" }
        fun wrongLabel(values: Array<Item>) =
            values.reduce(other = { a, _: Item -> a })
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-0469", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func localArrayReductionExtensionWins() throws {
        let ctx = try semaContext(from: """
        fun Array<out Int>.reduce(op: (Int, Int) -> Int): String = "local"
        fun test(values: Array<Int>): String = values.reduce { a, b -> a + b }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = memberCallExprIDs(
            named: "reduce", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
        )
        #expect(ids.count == 1)
        let id = try #require(ids.first)
        let binding = try #require(sema.bindings.callBinding(for: id))
        let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
        #expect(ctx.sourceManager.origin(of: file) == .user)
    }
}

struct ArrayFirstNotNullOfSourceBindingTests {
    @Test
    func arrayReceiverBindsSourceBackedArrayFirstNotNullOf() throws {
        let ctx = try semaContext(from: """
        fun pick(values: Array<String>): Int = values.firstNotNullOf { it.toIntOrNull() }

        fun pickProjected(values: Array<out String?>): String = values.firstNotNullOf { it }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ids = memberCallExprIDs(
            named: "firstNotNullOf",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 2)
        let expectedFQName = ["kotlin", "collections", "firstNotNullOf"].map { ctx.interner.intern($0) }
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = binding.chosenCallee
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName == expectedFQName)
            let receiver = try #require(sema.symbols.functionSignature(for: callee)?.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: sema.types.makeNonNullable(receiver)) else {
                Issue.record("Expected a class receiver, got \(sema.types.kind(of: receiver))")
                continue
            }
            let receiverSymbol = try #require(sema.symbols.symbol(receiverClass.classSymbol))
            #expect(ctx.interner.resolve(receiverSymbol.name) == "Array")
        }
    }
}
