@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IteratorCharSequenceClassificationTests {
    @Test
    func typedStringAndCharSequenceClassificationLeavesNominalIteratorSeparate() throws {
        let context = try kirContext(from: """
        class Text(private val value: String) : CharSequence {
            override val length: Int get() = value.length
            override fun get(index: Int): Char = value[index]
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
        }
        class Counter(private val end: Int) {
            operator fun iterator(): CounterIterator = CounterIterator(end)
        }
        class CounterIterator(private val end: Int) {
            private var current: Int = 0
            operator fun hasNext(): Boolean = current < end
            operator fun next(): Int { val old = current; current += 1; return old }
        }
        fun stringLoop(s: String): Int { var count = 0; for (c in s) { count += c - '\\u0000' }; return count }
        fun charSequenceLoop(s: CharSequence): Int { var count = 0; for (c in s) { count += c - '\\u0000' }; return count }
        fun customTextLoop(s: Text): Int { var count = 0; for (c in s) { count += c - '\\u0000' }; return count }
        fun nullableLoop(s: CharSequence?): Int { if (s == null) return 0; var count = 0; for (c in s) { count += c - '\\u0000' }; return count }
        fun nominalLoop(counter: Counter): Int { var count = 0; for (x in counter) { count += x }; return count }
        fun rangeLoop(n: Int): Int { var count = 0; for (x in 0..n) { count += x }; return count }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let types = sema.types
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let lowerer = driver.controlFlowLowerer
        let charSequence = try #require(types.charSequenceInterfaceSymbol)
        let text = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Text")]))
        let counter = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Counter")]))
        let sequenceType = types.make(.classType(ClassType(classSymbol: charSequence, args: [])))
        let textType = types.make(.classType(ClassType(classSymbol: text, args: [])))
        let counterType = types.make(.classType(ClassType(classSymbol: counter, args: [])))
        #expect(lowerer.isCharSequenceLike(types.stringType, sema: sema))
        #expect(lowerer.isCharSequenceLike(sequenceType, sema: sema))
        #expect(lowerer.isCharSequenceLike(textType, sema: sema))
        #expect(lowerer.isCharSequenceLike(types.makeNonNullable(types.makeNullable(textType)), sema: sema))
        #expect(!lowerer.isCharSequenceLike(counterType, sema: sema))
        #expect(!lowerer.isCharSequenceLike(types.intType, sema: sema))
        let module = try #require(context.kir)
        let nominal = try findKIRFunctionBody(named: "nominalLoop", in: module, interner: context.interner)
        let calls = extractCallees(from: nominal, interner: context.interner)
        #expect(calls.contains("iterator"))
        #expect(calls.contains("hasNext"))
        #expect(calls.contains("next"))
        #expect(!calls.contains("__kk_range_iterator"))
        // A missing interface declaration must not bypass the String fast path.
        types.charSequenceInterfaceSymbol = nil
        #expect(lowerer.isCharSequenceLike(types.stringType, sema: sema))
        #expect(!lowerer.isCharSequenceLike(textType, sema: sema))
    }
}

@Suite
struct ListIteratorSelectedExtensionTests {
    @Test
    func selectedNullableExtensionsRetainOrdinaryCallsAndRealMembersRetainItables() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.collections
            interface ListIterator<out T> : Iterator<T> {
                override fun next(): T
                override fun hasNext(): Boolean
            }
            """,
            """
            package sample
            fun ListIterator<Int>?.next(): String = "next-user"
            fun ListIterator<Int>?.hasNext(): String = "hasNext-user"
            fun userNext(value: ListIterator<Int>?): String = value.next()
            fun userHasNext(value: ListIterator<Int>?): String = value.hasNext()
            fun canonicalNext(value: ListIterator<Int>): Int = value.next()
            fun canonicalHasNext(value: ListIterator<Int>): Boolean = value.hasNext()
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (functionName, memberName) in [("userNext", "next"), ("userHasNext", "hasNext")] {
            let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
            let selected = try #require(sema.symbols.lookup(
                fqName: ["sample", memberName].map(ctx.interner.intern)
            ))
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                return symbol == selected && args.count == 1
            })
            #expect(!function.body.contains {
                if case .virtualCall = $0 { return true }
                return false
            })
        }
        for (functionName, memberName) in [("canonicalNext", "next"), ("canonicalHasNext", "hasNext")] {
            let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
            let owner = try #require(sema.symbols.lookup(
                fqName: ["kotlin", "collections", "Iterator", memberName].map(ctx.interner.intern)
            ))
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                return symbol == owner && args.isEmpty
            })
        }
    }
}

@Suite
struct NullableIteratorDeclarationIdentityTests {
    @Test
    func nullableSourceIteratorExtensionsSurviveCollectionRewriting() throws {
        let ctx = try kirContext(from: """
        package sample
        fun List<Int>?.iterator(): String = "user-list"
        fun List<Int>?.listIterator(): String = "user-listIterator"
        fun directIterator(xs: List<Int>?): String = xs.iterator()
        fun directListIterator(xs: List<Int>?): String = xs.listIterator()
        fun controlIterator(xs: List<Int>): Iterator<Int> = xs.iterator()
        fun safeIterator(xs: List<Int>?): Iterator<Int>? = xs?.iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, target) in [
                ("directIterator", "iterator"), ("directListIterator", "listIterator"),
            ] {
                let selected = try #require(sema.symbols.lookup(
                    fqName: ["sample", target].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 1
                })
            }
        }

        try checkSelectedCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSelectedCalls()
    }
}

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
