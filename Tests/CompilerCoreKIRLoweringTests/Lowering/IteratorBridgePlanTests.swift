#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IteratorBridgePlanTests {
    enum Origin: CaseIterable {
        case list, set, map, ulongRange, builder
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
