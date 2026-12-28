@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CustomIteratorSelectionTests {

    @Test
    func forLoweringResolvesMembersAndSpecializesBundledExtensionReceiver() throws {
        let ctx = try semaContext(from: """
        package loopselection

        class Members {
            fun iterator(index: Int): Cursor = Cursor()
            operator fun iterator(): Cursor = Cursor()
        }

        class Cursor {
            fun hasNext(index: Int): Boolean = false
            operator fun hasNext(): Boolean = false
            fun next(index: Int): Int = index
            operator fun next(): Int = 1
        }

        operator fun Members.iterator(): Cursor = Cursor()
        operator fun Cursor.hasNext(): Boolean = true
        operator fun Cursor.next(): Int = 2

        class Extensions<T> {
            fun iterator(index: Int): GenericCursor<T> = GenericCursor<T>()
        }

        class GenericCursor<T>
        class Unrelated

        operator fun Unrelated.iterator(): Cursor = Cursor()
        operator fun <T> Extensions<T>.iterator(): GenericCursor<T> = GenericCursor<T>()
        operator fun Unrelated.hasNext(): Boolean = true
        operator fun GenericCursor<Int>.hasNext(): Boolean = false
        operator fun Unrelated.next(): Int = 3
        operator fun GenericCursor<Int>.next(): Int = 4

        fun memberLoop(values: Members) {
            for (unused in values) { break }
        }

        fun extensionLoop(values: Extensions<Int>) {
            for (unused in values) { break }
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let memberIterator = try #require(sema.symbols.lookupAll(fqName: ["loopselection", "Members", "iterator"].map(interner.intern))
            .first { sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true })
        let genericIterator = try #require(sema.symbols.lookupAll(fqName: ["loopselection", "iterator"].map(interner.intern))
            .first { sema.symbols.functionSignature(for: $0)?.typeParameterSymbols.count == 1 })

        let loopBindings = sema.bindings.loopIterationBindings
        for iterator in [memberIterator, genericIterator] {
            let loop = try #require(loopBindings.first { $0.value.iteratorCall?.chosenCallee == iterator })
            sema.bindings.removeExprBindings(loop.key)
        }

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        for (name, iterator) in [("memberLoop", memberIterator), ("extensionLoop", genericIterator)] {
            let binding = try #require(loopBindings.values.first { $0.iteratorCall?.chosenCallee == iterator })
            let body = try findKIRFunctionBody(named: name, in: module, interner: interner)
            let calls = body.compactMap { instruction -> (SymbolID, KIRExprID?)? in
                switch instruction {
                case let .call(symbol?, _, _, result, _, _, _, _),
                     let .virtualCall(symbol?, _, _, _, result, _, _, _):
                    (symbol, result)
                default:
                    nil
                }
            }
            #expect(calls.map { $0.0 } == [iterator, binding.hasNextCall.chosenCallee, binding.nextCall.chosenCallee])
            let iteratorResult = try #require(calls.first?.1)
            #expect(module.arena.exprType(iteratorResult) == binding.iteratorType)
        }
    }
}

#if canImport(Testing)
@Suite
struct IteratorBridgePlanTests {
    enum Origin: CaseIterable {
        case list, set, map, ulongRange, builder
    }

    @Test(arguments: ["Map", "MutableMap", "foreign", "bare"], [false, true])
    func unboundMapLoopsKeepEntryAndDestructuringRoutesDistinct(family: String, nullable: Bool) throws {
        let f = makeKIRDirectLoweringFixture()
        f.types.symbolTable = f.symbols
        let name = f.interner.intern(family == "MutableMap" ? "MutableMap" : "Map")
        let fqName = family == "bare" ? [] : (family == "foreign" ? ["user", "Map"] : ["kotlin", "collections", family]).map(f.interner.intern)
        let ownerKind: SymbolKind = family == "foreign" || family == "bare" ? .class : .interface
        let owner = f.symbols.define(kind: ownerKind, name: name, fqName: fqName, declSite: nil, visibility: .public)
        let type = f.types.make(.classType(ClassType(classSymbol: owner,
            args: [.invariant(f.types.intType), .invariant(f.types.intType)], nullability: nullable ? .nullable : .nonNull)))
        let local = defineSemanticSymbol(in: f, kind: .local, fqName: ["pkg", "input"])
        let slot = f.kirArena.appendTemporary(type: type)
        f.driver.ctx.setLocalValue(slot, for: local)
        let range = makeRange()
        let iterable = appendTypedExpr(.nameRef(f.interner.intern("input"), range), type: type, fixture: f)
        f.bindings.bindIdentifier(iterable, symbol: local)
        let body = appendTypedExpr(.intLiteral(1, range), type: f.types.intType, fixture: f)
        let loop = f.astArena.appendExpr(.forExpr(loopVariable: f.interner.intern("entry"), iterable: iterable, body: body, range: range))
        let names: [InternedString?] = [f.interner.intern("key"), f.interner.intern("value")]
        let destructuring = f.astArena.appendExpr(.forDestructuringExpr(names: names, iterable: iterable,
            body: body, syntax: .parentheses, range: range))
        let lowerer = f.driver.controlFlowLowerer
        var single: [KIRInstruction] = []
        _ = lowerer.lowerForExpr(loop, iterableExpr: iterable, bodyExpr: body, ast: f.ast, sema: f.sema,
            arena: f.kirArena, interner: f.interner, propertyConstantInitializers: [:], instructions: &single)
        let singleCalls = kirCalls(in: single)
        try #require(singleCalls.count == 3)
        #expect(singleCalls[0].arguments == [slot])
        let isMap = family != "foreign"
        #expect(singleCalls[2].canThrow == isMap)
        var pair: [KIRInstruction] = []
        _ = lowerer.lowerForDestructuringExpr(destructuring, names: names, iterableExpr: iterable, bodyExpr: body,
            syntax: .parentheses, ast: f.ast, sema: f.sema, arena: f.kirArena, interner: f.interner,
            propertyConstantInitializers: [:], instructions: &pair)
        let pairCalls = kirCalls(in: pair)
        try #require(pairCalls.count >= 3)
        let next = try #require(pairCalls[2].result)
        let components = Array(pairCalls.dropFirst(3))
        if isMap {
            #expect(components.map(\.arguments) == [[slot, next]])
            #expect(pair.contains { if case let .copy(from, _) = $0 { return from == next }; return false })
        } else {
            #expect(components.map(\.arguments) == [[next], [next]])
        }
    }

    @Test
    func trackedListIteratorPreviousKeepsCheckedChannelButHasPreviousDoesNot() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        let registry = CollectionLiteralLoweringRegistry(interner: interner)
        let iterator = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.listIteratorExprIDs.insert(iterator.rawValue)
        var body: KIRLoweringEmitContext = []
        func rewrite(_ callee: String, canThrow: Bool, thrownResult: KIRExprID?) -> Bool {
            registry.constructionPass.rewriteArrayAndIteratorBridgeCall(
                symbol: nil, callee: interner.intern(callee), arguments: [iterator], result: result,
                canThrow: canThrow, thrownResult: thrownResult, module: module, ctx: ctx,
                lookup: registry.lookupRegistry.tables, state: &state, loweredBody: &body
            )
        }
        try #require(rewrite("previous", canThrow: true, thrownResult: thrown))
        try #require(rewrite("previous", canThrow: false, thrownResult: nil))
        try #require(rewrite("hasPrevious", canThrow: true, thrownResult: thrown))
        #expect(Array(body) == [
            .call(callee: interner.intern("kk_list_iterator_previous"), arguments: [iterator], result: result,
                  canThrow: true, thrownResult: thrown),
            .call(callee: interner.intern("kk_list_iterator_previous"), arguments: [iterator], result: result,
                  canThrow: true),
            .call(callee: interner.intern("kk_list_iterator_hasPrevious"), arguments: [iterator], result: result,
                  canThrow: false),
        ])
    }

    @Test(arguments: Origin.allCases)
    func rangeBridgeTracksIteratorOriginAndPreservesTheThrowingABI(origin: Origin) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        let registry = CollectionLiteralLoweringRegistry(interner: interner)
        let receiver = arena.appendTemporary(type: TypeSystem().anyType)
        let iterator = arena.appendTemporary(type: nil)
        let hasNext = arena.appendTemporary(type: nil)
        let next = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)

        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        let expected: (iterator: String, hasNext: String, next: String)
        switch origin {
        case .list:
            state.listExprIDs.insert(receiver.rawValue)
            expected = ("kk_list_iterator", "kk_list_iterator_hasNext", "kk_list_iterator_next")
        case .set:
            state.setExprIDs.insert(receiver.rawValue)
            expected = ("kk_list_iterator", "kk_list_iterator_hasNext", "kk_list_iterator_next")
        case .map:
            state.mapExprIDs.insert(receiver.rawValue)
            expected = ("__kk_map_iterator", "__kk_map_iterator_hasNext", "__kk_map_iterator_next")
        case .ulongRange:
            state.ulongRangeExprIDs.insert(receiver.rawValue)
            expected = ("__kk_ulong_range_iterator", "__kk_ulong_range_hasNext", "__kk_ulong_range_next")
        case .builder:
            state.iteratorBuilderExprIDs.insert(receiver.rawValue)
            expected = ("", "kk_iterator_hasNext", "__kk_iterator_builder_next")
        }

        var body: KIRLoweringEmitContext = []
        func rewrite(_ callee: String, receiver: KIRExprID, result: KIRExprID) -> Bool {
            registry.constructionPass.rewriteArrayAndIteratorBridgeCall(
                symbol: nil, callee: interner.intern(callee), arguments: [receiver], result: result,
                canThrow: true, thrownResult: thrown, module: module, ctx: ctx,
                lookup: registry.lookupRegistry.tables, state: &state, loweredBody: &body
            )
        }

        try #require(rewrite("__kk_range_iterator", receiver: receiver, result: iterator))
        try #require(rewrite("__kk_range_hasNext", receiver: iterator, result: hasNext))
        try #require(rewrite("__kk_range_next", receiver: iterator, result: next))
        let keepsIteratorSlot = origin == .list || origin == .set
        let throwingNext = keepsIteratorSlot || origin == .map
        #expect(Array(body) == [
            origin == .builder ? .copy(from: receiver, to: iterator) : .call(
                callee: interner.intern(expected.iterator), arguments: [receiver], result: iterator,
                canThrow: false, thrownResult: keepsIteratorSlot ? thrown : nil
            ),
            .call(
                callee: interner.intern(expected.hasNext), arguments: [iterator], result: hasNext,
                canThrow: origin == .builder, thrownResult: origin == .builder ? thrown : nil
            ),
            .call(
                callee: interner.intern(expected.next), arguments: [iterator], result: next,
                canThrow: throwingNext, thrownResult: throwingNext ? thrown : nil
            ),
        ])

        if origin == .builder {
            try #require(rewrite("kk_iterator_next", receiver: iterator, result: next))
            #expect(body.last == .call(
                callee: interner.intern("kk_iterator_next"), arguments: [iterator], result: next,
                canThrow: true, thrownResult: thrown
            ))
        }
    }
}
#endif
