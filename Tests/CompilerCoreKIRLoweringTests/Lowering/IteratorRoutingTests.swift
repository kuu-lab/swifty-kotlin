@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CustomIteratorSelectionTests {

    @Test(arguments: [false, true])
    func unboundMapDestructuringKeepsKeyValueOrderAndRestoresLocals(named: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        fixture.types.symbolTable = fixture.symbols
        let range = makeRange()
        let intType = fixture.types.intType
        let mapSymbol = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "Map"])
        let mapType = fixture.types.make(.classType(ClassType(
            classSymbol: mapSymbol, args: [.invariant(intType), .invariant(intType)], nullability: .nonNull
        )))
        let mapLocal = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["pkg", "sourceMap"])
        let mapValue = fixture.kirArena.appendTemporary(type: mapType)
        fixture.driver.ctx.setLocalValue(mapValue, for: mapLocal)
        let iterable = appendTypedExpr(.nameRef(fixture.interner.intern("sourceMap"), range), type: mapType, fixture: fixture)
        fixture.bindings.bindIdentifier(iterable, symbol: mapLocal)
        let firstRead = appendTypedExpr(.nameRef(fixture.interner.intern("first"), range), type: intType, fixture: fixture)
        let secondRead = appendTypedExpr(.nameRef(fixture.interner.intern("second"), range), type: intType, fixture: fixture)
        let body = appendTypedExpr(.binary(op: .subtract, lhs: firstRead, rhs: secondRead, range: range), type: intType, fixture: fixture)
        let names: [InternedString?] = [fixture.interner.intern("first"), fixture.interner.intern("second"), nil]
        let expr = fixture.astArena.appendExpr(.forDestructuringExpr(
            names: names, iterable: iterable, body: body, syntax: .parentheses, range: range
        ))
        let localPrefix = "__for_destructuring_\(expr.rawValue)"
        let first = defineSemanticSymbol(in: fixture, kind: .local, fqName: [localPrefix, "first"])
        let second = defineSemanticSymbol(in: fixture, kind: .local, fqName: [localPrefix, "second"])
        fixture.symbols.setPropertyType(intType, for: first)
        fixture.symbols.setPropertyType(intType, for: second)
        fixture.bindings.bindIdentifier(firstRead, symbol: first)
        fixture.bindings.bindIdentifier(secondRead, symbol: second)
        let previous = fixture.kirArena.appendTemporary(type: intType)
        fixture.driver.ctx.setLocalValue(previous, for: first)
        if named {
            // Reverse the property names to distinguish named key/value routing
            // from positional component1/component2 compatibility.
            for (index, propertyName) in ["value", "key"].enumerated() {
                let property = defineSemanticSymbol(in: fixture, kind: .property,
                    fqName: ["kotlin", "collections", "Map", "Entry", propertyName])
                fixture.bindings.bindDestructuringProperty(
                    expr, index: index,
                    binding: DestructuringPropertyBinding(propertySymbol: property, type: intType, getterCall: nil)
                )
            }
        }
        let shared = fixture.makeShared()
        var instructions: [KIRInstruction] = []
        _ = fixture.driver.controlFlowLowerer.lowerForDestructuringExpr(
            expr, names: names, iterableExpr: iterable, bodyExpr: body, syntax: .parentheses,
            ast: shared.ast, sema: shared.sema, arena: shared.arena, interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers, instructions: &instructions
        )

        let mapReadIndex = try #require(instructions.firstIndex { instruction in
            if case let .call(_, _, args, _, _, _, _, _) = instruction {
                return args.count == 2 && args[0] == mapValue
            }
            return false
        })
        guard case let .call(_, _, args, mapResult?, canThrow, _, _, _) = instructions[mapReadIndex] else {
            Issue.record("Map value read must produce a result")
            return
        }
        #expect(!canThrow)
        let key = args[1]
        let keyCopyIndex = try #require(instructions.firstIndex { instruction in
            if case let .copy(from, _) = instruction { return from == key }
            return false
        })
        guard case let .copy(_, keyCopy) = instructions[keyCopyIndex] else {
            Issue.record("Expected copied map key")
            return
        }
        #expect((mapReadIndex < keyCopyIndex) == named)
        #expect(keyCopy != mapResult)
        #expect(fixture.kirArena.exprType(keyCopy) == intType)
        #expect(fixture.kirArena.exprType(mapResult) == intType)
        let expectedLHS = named ? mapResult : keyCopy
        let expectedRHS = named ? keyCopy : mapResult
        let bodyIndex = try #require(instructions.firstIndex { instruction in
            if case let .binary(.subtract, lhs, rhs, _) = instruction {
                return lhs == expectedLHS && rhs == expectedRHS
            }
            return false
        }, "Loop body must read each destructured local in source order")
        #expect(bodyIndex > max(mapReadIndex, keyCopyIndex))
        #expect(fixture.driver.ctx.localValue(for: first) == previous)
        #expect(fixture.driver.ctx.localValue(for: second) == nil)
    }

    @Test
    func forLoweringResolvesMembersAndSpecializesBundledExtensionReceiver() throws {
        let ctx = try semaContext(from: """
        package loopselection

        class MemberSource
        class MemberCursor
        class MemberOwner {
            private var available = true
            operator fun MemberSource.iterator(): MemberCursor = MemberCursor()
            operator fun MemberCursor.hasNext(): Boolean = if (available) { available = false; true } else false
            operator fun MemberCursor.next(): Int = 5

            fun memberExtensionLoop() {
                for (unused in MemberSource()) { break }
            }
        }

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

        class BoundSource {
            operator fun iterator(): BoundCursor = BoundCursor()
        }

        class BoundCursor {
            operator fun hasNext(): Boolean = false
            operator fun next(): BoundPair = BoundPair()
        }

        class BoundPair {
            operator fun component1(): Int = 1
            operator fun component2(): Int = 2
        }

        fun boundLoop(values: BoundSource) {
            for (unused in values) { break }
        }

        fun boundDestructuringLoop(values: BoundSource) {
            for ((first, second) in values) { break }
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

        // Member extensions need both receiver roles; virtual dispatch removes
        // only the dispatch receiver from the explicit argument list.
        let memberOwner = try #require(sema.symbols.lookupAll(fqName: ["loopselection", "MemberOwner"].map(interner.intern)).first)
        let extensionBinding = try #require(loopBindings.values.first { binding in
            guard let iterator = binding.iteratorCall else { return false }
            return sema.symbols.memberExtensionOwnerSymbol(for: iterator.chosenCallee) == memberOwner
        })
        let extensionIterator = try #require(extensionBinding.iteratorCall?.chosenCallee)
        let expectedSymbols = [extensionIterator, extensionBinding.hasNextCall.chosenCallee, extensionBinding.nextCall.chosenCallee]
        let extensionBody = try findKIRFunctionBody(named: "memberExtensionLoop", in: module, interner: interner)
        let extensionCalls = extensionBody.compactMap { instruction -> SymbolID? in
            switch instruction {
            case let .call(symbol?, _, arguments, _, _, _, _, _) where expectedSymbols.contains(symbol):
                #expect(arguments.count == 2)
                return symbol
            case let .virtualCall(symbol?, _, _, arguments, _, _, _, _) where expectedSymbols.contains(symbol):
                #expect(arguments.count == 1)
                return symbol
            default:
                return nil
            }
        }
        #expect(extensionCalls == expectedSymbols)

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

        // Keep the two new binding entries intact so these loops take the
        // bound iterator path (including destructuring) rather than fallback.
        let boundIterator = try #require(sema.symbols.lookupAll(fqName: ["loopselection", "BoundSource", "iterator"].map(interner.intern)).first)
        let boundBindings = loopBindings.values.filter { $0.iteratorCall?.chosenCallee == boundIterator }
        #expect(boundBindings.count == 2)
        let bound = try #require(boundBindings.first)
        for name in ["boundLoop", "boundDestructuringLoop"] {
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
            #expect(calls.prefix(3).map { $0.0 } == [
                boundIterator, bound.hasNextCall.chosenCallee, bound.nextCall.chosenCallee,
            ])
            let iteratorResult = try #require(calls.first?.1)
            #expect(module.arena.exprType(iteratorResult) == bound.iteratorType)
            let hasNextResult = try #require(calls.dropFirst().first?.1)
            let exitLabel = try #require(body.compactMap { instruction -> Int32? in
                if case let .jumpIfEqual(lhs, _, target) = instruction, lhs == hasNextResult {
                    return target
                }
                return nil
            }.first)
            #expect(body.contains(.label(exitLabel)))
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
            expected = ("", "kk_iterator_hasNext", "kk_iterator_next")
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
        let throwingNext = keepsIteratorSlot || origin == .map || origin == .builder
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
