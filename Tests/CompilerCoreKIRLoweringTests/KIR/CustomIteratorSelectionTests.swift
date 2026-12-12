@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CustomIteratorSelectionTests {
    @Test
    func runtimeSelectsFirstEligibleCandidateAndRequestsBundledLookup() {
        let plain: LeanParser.IteratorCandidateFacts = [.hasSymbol, .hasNoParameters]
        let oper = plain.union(.isOperator)
        let synthetic = oper.union(.isSynthetic)
        let backed = synthetic.union(.isSourceBacked)
        let extensionFacts = oper.union([.isFunction, .hasExtensionReceiver])

        #expect(LeanParser.selectIteratorCandidate(.iteratorMember, facts: [
            [], .hasSymbol, plain, synthetic, backed, oper,
        ]) == .candidate(4))
        #expect(LeanParser.selectIteratorCandidate(.iteratorMember, facts: [plain, synthetic]) == .searchBundled)

        for search in [LeanParser.IteratorCandidateSearch.hasNextMember, .nextMember] {
            #expect(LeanParser.selectIteratorCandidate(search, facts: [[], .hasSymbol, plain, oper]) == .candidate(2))
            #expect(LeanParser.selectIteratorCandidate(search, facts: [[], .hasSymbol]) == .searchBundled)
        }

        #expect(LeanParser.selectIteratorCandidate(.bundledExtension, facts: [
            oper.union(.isFunction), oper.union(.hasExtensionReceiver), extensionFacts.union(.isSynthetic),
            extensionFacts.union([.isSynthetic, .isSourceBacked]), extensionFacts,
        ]) == .candidate(3))
        #expect(LeanParser.selectIteratorCandidate(.bundledExtension, facts: [plain, oper]) == .exhausted)
    }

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
