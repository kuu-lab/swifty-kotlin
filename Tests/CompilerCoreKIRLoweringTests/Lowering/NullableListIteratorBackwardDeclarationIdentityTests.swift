@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NullableListIteratorBackwardDeclarationIdentityTests {
    @Test
    func selectedNullableBackwardExtensionsSurviveTrackedIteratorRewrite() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.collections
            interface ListIterator<out T> : Iterator<T> {
                override fun next(): T
                override fun hasNext(): Boolean
                fun previous(): T
                fun hasPrevious(): Boolean
                fun nextIndex(): Int
                fun previousIndex(): Int
            }
            """,
            """
            package sample
            fun ListIterator<Int>?.previous(): String = "user-previous"
            fun ListIterator<Int>?.hasPrevious(): String = "user-hasPrevious"
            fun ListIterator<Int>?.nextIndex(): String = "user-nextIndex"
            fun ListIterator<Int>?.previousIndex(): String = "user-previousIndex"
            fun userPrevious(value: ListIterator<Int>?): String = value.previous()
            fun userHasPrevious(value: ListIterator<Int>?): String = value.hasPrevious()
            fun userNextIndex(value: ListIterator<Int>?): String = value.nextIndex()
            fun userPreviousIndex(value: ListIterator<Int>?): String = value.previousIndex()
            """,
        ], includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let registry = CollectionLiteralLoweringRegistry(interner: ctx.interner)
        let context = makeKIRContext(from: ctx)
        for (functionName, memberName) in [
            ("userPrevious", "previous"), ("userHasPrevious", "hasPrevious"),
            ("userNextIndex", "nextIndex"), ("userPreviousIndex", "previousIndex"),
        ] {
            let selected = try #require(sema.symbols.lookup(
                fqName: ["sample", memberName].map(ctx.interner.intern)
            ))
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            let call = try #require(body.first {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                return symbol == selected && args.count == 1
            })
            guard case let .call(symbol, callee, args, result, canThrow, thrown, _, _) = call else {
                Issue.record("Expected selected extension")
                continue
            }
            // Project the runtime iterator marker explicitly. A nullable
            // selected extension remains a source call even when its receiver
            // is known to carry a runtime ListIterator representation.
            var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
            state.listIteratorExprIDs.insert(args[0].rawValue)
            var lowered = KIRLoweringEmitContext()
            registry.constructionPass.lowerCallInstruction(
                instruction: call, symbol: symbol, callee: callee, arguments: args,
                result: result, canThrow: canThrow, thrownResult: thrown,
                module: module, ctx: context, lookup: registry.lookupRegistry.tables,
                state: &state, loweredBody: &lowered
            )
            #expect(Array(lowered) == [call])

            // The corresponding nonnullable member and symbol-less or unknown
            // compatibility calls still use the registered runtime bridge.
            let canonical = try #require(sema.symbols.lookup(
                fqName: ["kotlin", "collections", "ListIterator", memberName].map(ctx.interner.intern)
            ))
            let expectedBridge = ctx.interner.intern("kk_list_iterator_" + memberName)
            let resultType = memberName == "hasPrevious" ? sema.types.booleanType : sema.types.intType
            for compatibilitySymbol in [canonical as SymbolID?, nil, SymbolID(rawValue: -999123)] {
                let rawResult = module.arena.appendTemporary(type: resultType)
                let raw = KIRInstruction.call(
                    symbol: compatibilitySymbol, callee: callee, arguments: args,
                    result: rawResult, canThrow: memberName == "previous"
                )
                var compatibilityState = state
                var compatibilityBody = KIRLoweringEmitContext()
                registry.constructionPass.lowerCallInstruction(
                    instruction: raw, symbol: compatibilitySymbol, callee: callee, arguments: args,
                    result: rawResult, canThrow: memberName == "previous", thrownResult: nil,
                    module: module, ctx: context, lookup: registry.lookupRegistry.tables,
                    state: &compatibilityState, loweredBody: &compatibilityBody
                )
                #expect(compatibilityBody.contains {
                    guard case let .call(_, runtime, operands, _, _, _, _, _) = $0 else { return false }
                    return runtime == expectedBridge && operands == args
                })
            }
        }
    }
}
