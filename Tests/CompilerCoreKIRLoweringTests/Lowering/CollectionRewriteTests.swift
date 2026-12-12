#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionRewriteStateTests {
    private typealias State = CollectionLiteralLoweringSupport.CollectionRewriteState
    private typealias Classification = CollectionLiteralLoweringSupport.Classification
    private typealias Facts = CollectionLiteralLoweringSupport.ClassificationFacts
    private typealias Axis = CollectionLiteralLoweringSupport.ClassificationAxis

    private var classifications: [WritableKeyPath<State, Set<Int32>>] {
        [
            \.listExprIDs, \.setExprIDs, \.mapExprIDs, \.arrayExprIDs,
            \.sequenceExprIDs, \.sequenceSourceObjectExprIDs, \.sequenceTypeExprIDs,
            \.rangeExprIDs, \.charRangeExprIDs,
            \.ulongRangeExprIDs, \.stringExprIDs, \.fileExprIDs, \.pathExprIDs,
            \.listIteratorExprIDs, \.mapIteratorExprIDs, \.iteratorBuilderExprIDs,
            \.ulongRangeIteratorExprIDs,
        ]
    }

    @Test
    func copiesPreserveEachClassificationThroughMultipleAliases() {
        let source = KIRExprID(rawValue: 1)
        let alias = KIRExprID(rawValue: 2)
        let secondAlias = KIRExprID(rawValue: 3)
        for classification in classifications {
            var state = State()
            state[keyPath: classification].insert(source.rawValue)
            state.propagateCopy(from: source, to: alias)
            state.propagateCopy(from: alias, to: secondAlias)

            for observed in classifications {
                let expected: Set<Int32> = observed == classification ? [1, 2, 3] : []
                #expect(state[keyPath: observed] == expected)
            }
        }
    }

    @Test
    func rangeCopiesRetainGeneralAndSpecializedFactsTogether() {
        let charRange = KIRExprID(rawValue: 1)
        let unsignedRange = KIRExprID(rawValue: 2)
        let charAlias = KIRExprID(rawValue: 3)
        let unsignedAlias = KIRExprID(rawValue: 4)
        var state = State()
        state.rangeExprIDs = [1, 2]
        state.charRangeExprIDs = [1]
        state.ulongRangeExprIDs = [2]

        state.propagateCopy(from: charRange, to: charAlias)
        state.propagateCopy(from: unsignedRange, to: unsignedAlias)

        #expect(state.rangeExprIDs == [1, 2, 3, 4])
        #expect(state.charRangeExprIDs == [1, 3])
        #expect(state.ulongRangeExprIDs == [2, 4])
    }

    @Test
    func reassigningStorageReplacesItsPreviousClassification() {
        let list = KIRExprID(rawValue: 1)
        let map = KIRExprID(rawValue: 2)
        let storage = KIRExprID(rawValue: 3)
        let priorAlias = KIRExprID(rawValue: 4)
        var state = State()
        state.listExprIDs = [list.rawValue]
        state.mapExprIDs = [map.rawValue]

        state.propagateCopy(from: list, to: storage)
        state.propagateCopy(from: storage, to: priorAlias)
        state.propagateCopy(from: map, to: storage)

        #expect(state.listExprIDs == [list.rawValue, priorAlias.rawValue])
        #expect(state.mapExprIDs == [map.rawValue, storage.rawValue])
    }

    @Test
    func reassigningAnUnknownValueClearsEveryRuntimeClassification() {
        let unknown = KIRExprID(rawValue: 1)
        let storage = KIRExprID(rawValue: 2)
        for classification in classifications {
            var state = State()
            state[keyPath: classification].insert(storage.rawValue)

            state.propagateCopy(from: unknown, to: storage)

            for observed in classifications {
                #expect(state[keyPath: observed].isEmpty)
            }
        }
    }

    @Test
    func seedingCopiesAddSourceFactsWithoutDroppingDestinationFacts() {
        let source = KIRExprID(rawValue: 1)
        let destination = KIRExprID(rawValue: 2)
        for classification in classifications {
            var state = State()
            state[keyPath: classification].insert(destination.rawValue)

            // The pre-scan seeds one body forward, so an unclassified source
            // says nothing about the destination's own facts. `propagateCopy`
            // is the operation that treats a copy as a reassignment.
            state.seedCopy(from: source, to: destination)
            #expect(state[keyPath: classification] == [destination.rawValue])

            state[keyPath: classification].insert(source.rawValue)
            state.seedCopy(from: source, to: destination)
            for observed in classifications {
                let expected: Set<Int32> = observed == classification ? [1, 2] : []
                #expect(state[keyPath: observed] == expected)
            }
        }
    }

    @Test
    func selfCopyPreservesOverlappingRangeFacts() {
        let range = KIRExprID(rawValue: 1)
        var state = State()
        state.rangeExprIDs = [1]
        state.ulongRangeExprIDs = [1]

        state.propagateCopy(from: range, to: range)

        #expect(state.rangeExprIDs == [1])
        #expect(state.ulongRangeExprIDs == [1])
        #expect(state.charRangeExprIDs.isEmpty)
    }

    // MARK: - Storage manifest

    @Test
    func namedAccessorsCoverEveryClassificationExactlyOnce() {
        #expect(classifications.count == Classification.allCases.count)

        // Probe which classification each named accessor writes to, so a
        // mis-paired manifest entry cannot hide behind matching counts.
        var covered: [Classification] = []
        for (index, accessor) in classifications.enumerated() {
            var state = State()
            let probe = KIRExprID(rawValue: Int32(index) + 1)
            state[keyPath: accessor].insert(probe.rawValue)

            let matches = Classification.allCases.filter { state.contains($0, probe) }
            #expect(matches.count == 1)
            covered.append(contentsOf: matches)
        }
        #expect(Set(covered.map(\.rawValue)).count == Classification.allCases.count)
    }

    @Test
    func factsBitPositionsFollowClassificationRawValues() {
        for classification in Classification.allCases {
            #expect(Facts(classification).rawValue == 1 << UInt32(classification.rawValue))
            #expect(Facts(classification).classifications == [classification])
        }
        let everything = Classification.allCases.reduce(into: Facts()) { $0.insert(Facts($1)) }
        #expect(everything.classifications == Classification.allCases)
    }

    // MARK: - Expression-keyed access

    @Test
    func expressionKeyedFactsAgreeWithTheNamedAccessors() {
        var state = State()
        let expr = KIRExprID(rawValue: 7)
        state.rangeExprIDs.insert(expr.rawValue)
        state.ulongRangeExprIDs.insert(expr.rawValue)

        #expect(state[expr] == [Facts(.range), Facts(.ulongRange)])
        #expect(state[expr].classifications == [.range, .ulongRange])
        #expect(state[KIRExprID(rawValue: 8)].isEmpty)

        state[expr] = [Facts(.map), Facts(.mapIterator)]
        #expect(state.mapExprIDs == [expr.rawValue])
        #expect(state.mapIteratorExprIDs == [expr.rawValue])
        #expect(state.rangeExprIDs.isEmpty)
        #expect(state.ulongRangeExprIDs.isEmpty)
    }

    @Test
    func assigningFactsLeavesOtherExpressionsAlone() {
        var state = State()
        let kept = KIRExprID(rawValue: 1)
        let replaced = KIRExprID(rawValue: 2)
        state.listExprIDs = [kept.rawValue, replaced.rawValue]

        state[replaced] = [Facts(.set)]

        #expect(state.listExprIDs == [kept.rawValue])
        #expect(state.setExprIDs == [replaced.rawValue])
    }

    // MARK: - Named views

    @Test
    func namedViewMutationUpdatesTheStore() {
        // Legacy callers can still mutate a named view, and the canonical store
        // API observes the same membership without a second source of truth.
        func seed(_ expressions: inout Set<Int32>) {
            expressions.insert(10)
            expressions.insert(11)
            expressions.remove(10)
        }

        var state = State()
        seed(&state.listExprIDs)

        #expect(state.contains(.list, KIRExprID(rawValue: 11)))
        #expect(!state.contains(.list, KIRExprID(rawValue: 10)))
        #expect(state[KIRExprID(rawValue: 11)] == [Facts(.list)])

        // The reverse direction is also visible through the named view.
        state.insert(.iteratorBuilder, KIRExprID(rawValue: 12))
        func observe(_ expressions: Set<Int32>) -> Bool { expressions.contains(12) }
        #expect(observe(state.iteratorBuilderExprIDs))
    }

    // MARK: - Axes

    @Test
    func axesPartitionEveryClassification() {
        for classification in Classification.allCases {
            let own = Facts.mask(for: classification.axis)
            #expect(own.contains(classification))
            for other in Axis.allCases where other != classification.axis {
                #expect(!Facts.mask(for: other).contains(classification))
            }
        }
        #expect(Facts.staticType.isDisjoint(with: .runtimeRepresentation))
        #expect(Facts.staticType.union(.runtimeRepresentation).classifications == Classification.allCases)
    }

    @Test
    func unknownIsAskedPerAxisRatherThanGlobally() {
        var state = State()
        let expr = KIRExprID(rawValue: 1)
        #expect(state[expr].isUnknown(on: .staticType))
        #expect(state[expr].isUnknown(on: .runtimeRepresentation))

        // A value whose runtime handle lowering materialised is classified on
        // the runtime axis while still unknown on the static-type axis.
        state.insert(.listIterator, expr)
        #expect(!state[expr].isUnknown(on: .runtimeRepresentation))
        #expect(state[expr].isUnknown(on: .staticType))
        #expect(state[expr].facts(on: .runtimeRepresentation).classifications == [.listIterator])
        #expect(state[expr].facts(on: .staticType).isEmpty)

        state.insert(.list, expr)
        #expect(!state[expr].isUnknown(on: .staticType))
        #expect(state[expr].facts(on: .staticType).classifications == [.list])
    }

    // MARK: - Sequence runtime representation

    @Test
    func sequenceRuntimeRepresentationRequiresExclusiveRuntimeEvidence() {
        let runtime = KIRExprID(rawValue: 1)
        let source = KIRExprID(rawValue: 2)
        let staticSequence = KIRExprID(rawValue: 3)
        let nonSequence = KIRExprID(rawValue: 4)
        let conflict = KIRExprID(rawValue: 5)
        let noFacts = KIRExprID(rawValue: 6)
        var state = State()

        state.insert(.sequence, runtime)
        state.insert(.sequenceSourceObject, source)
        state.insert(.sequenceType, staticSequence)
        state.insert(.list, nonSequence)
        state.insert(.sequence, conflict)
        state.insert(.sequenceSourceObject, conflict)

        #expect(state.sequenceRuntimeRepresentation(of: runtime) == .runtimeBox)
        #expect(state.sequenceRuntimeRepresentation(of: source) == .sourceObject)
        #expect(state.sequenceRuntimeRepresentation(of: staticSequence) == .unknown)
        #expect(state.sequenceRuntimeRepresentation(of: nonSequence) == .notSequence)
        #expect(state.sequenceRuntimeRepresentation(of: conflict) == .unknown)
        #expect(state.sequenceRuntimeRepresentation(of: noFacts) == .unknown)
    }

    @Test
    func sequenceRuntimeRepresentationFollowsArgumentCopiesWithoutGuessingUnknownOrigin() {
        let runtime = KIRExprID(rawValue: 1)
        let runtimeAlias = KIRExprID(rawValue: 2)
        let source = KIRExprID(rawValue: 3)
        let sourceAlias = KIRExprID(rawValue: 4)
        let sequenceTypedStorage = KIRExprID(rawValue: 5)
        let unclassified = KIRExprID(rawValue: 6)
        var state = State()

        state.insert(.sequence, runtime)
        state.propagateCopy(from: runtime, to: runtimeAlias)
        state.insert(.sequenceSourceObject, source)
        state.propagateCopy(from: source, to: sourceAlias)
        state.insert(.sequenceType, sequenceTypedStorage)
        state.seedCopy(from: unclassified, to: sequenceTypedStorage)

        #expect(state.sequenceRuntimeRepresentation(of: runtimeAlias) == .runtimeBox)
        #expect(state.sequenceRuntimeRepresentation(of: sourceAlias) == .sourceObject)
        #expect(state.sequenceRuntimeRepresentation(of: sequenceTypedStorage) == .unknown)
    }

    // MARK: - Result tagging

    @Test
    func tagResultMarksBothTheResultAndItsTemporary() {
        var state = State()
        state.tagListResult(KIRExprID(rawValue: 1), temporary: KIRExprID(rawValue: 2))
        state.tagMapResult(KIRExprID(rawValue: 3))
        state.tagResult(.sequence, KIRExprID(rawValue: 4), temporary: KIRExprID(rawValue: 5))
        state.tagListResult(nil, temporary: KIRExprID(rawValue: 9))

        #expect(state.listExprIDs == [1, 2])
        #expect(state.mapExprIDs == [3])
        #expect(state.sequenceExprIDs == [4, 5])
        #expect(!state.contains(.list, KIRExprID(rawValue: 9)))
    }
}

/// RF-LOWER-CALL-009: pin the source-preservation contract of the List
/// fold / reduce / scan / running family.
///
/// The old preservation gate used to name all nineteen
/// accumulation callees, but eleven of them had nothing left to short-circuit:
/// the legacy `kk_list_fold*` / `kk_list_scan*` bridges are no longer emitted
/// anywhere (they survive only as `RuntimeABISpec` entries), and Sequence /
/// Range accumulation routing happens in `CallLowerer`, which hands the pass an
/// already-`kk_`-named callee.  Removing an inert allowlist entry is invisible
/// today but would stop being invisible the moment a new rewrite branch claimed
/// one of those names, so the contract is asserted here directly instead of
/// resting on the absence of a rewrite.
///
/// The eight `sequenceExprIDs`-gated names stay in the allowlist: whether a
/// source-backed declaration with a RuntimeSequenceBox receiver should be
/// redirected is the KSP-441 question RF-LOWER-CALL-014 owns.  They are pinned
/// here too, so that task changes them deliberately rather than by accident.
///
/// KUU-1393 removed `scanReduce` entirely — it is not a Kotlin stdlib API —
/// leaving ten unguarded names.
@Suite
struct ListAccumulationSourcePreservationTests {
    /// The ten callees RF-LOWER-CALL-009 dropped from the preserve allowlist.
    /// (`scanReduce` was removed in KUU-1393; it is not a Kotlin stdlib API.)
    private static let unguardedAccumulationCallees: Set<String> = [
        "fold", "foldIndexed", "foldRight", "foldRightIndexed",
        "reduce", "reduceOrNull",
        "reduceRight", "reduceRightOrNull",
        "reduceRightIndexed", "reduceRightIndexedOrNull",
    ]

    /// The eight callees still short-circuited, for RF-LOWER-CALL-014.
    private static let guardedAccumulationCallees: Set<String> = [
        "scan", "scanIndexed",
        "runningFold", "runningFoldIndexed",
        "runningReduce", "runningReduceIndexed",
        "reduceIndexed", "reduceIndexedOrNull",
    ]

    /// Every accumulation callee, on a literal `List<Int>` receiver.
    private static let listAccumulationSource = """
    fun main() {
        val xs = listOf(1, 2, 3, 4)
        val a = xs.fold(0) { acc, v -> acc + v }
        val b = xs.foldIndexed(0) { i, acc, v -> acc + i + v }
        val c = xs.foldRight(0) { v, acc -> acc + v }
        val d = xs.foldRightIndexed(0) { i, v, acc -> acc + i + v }
        val e = xs.reduce { acc, v -> acc + v }
        val f = xs.reduceOrNull { acc, v -> acc + v }
        val g = xs.reduceRight { v, acc -> v + acc }
        val h = xs.reduceRightOrNull { v, acc -> v + acc }
        val i = xs.reduceRightIndexed { idx, v, acc -> acc + idx + v }
        val j = xs.reduceRightIndexedOrNull { idx, v, acc -> acc + idx + v }
        val l = xs.scan(0) { acc, v -> acc + v }
        val m = xs.scanIndexed(0) { i2, acc, v -> acc + i2 + v }
        val n = xs.runningFold(0) { acc, v -> acc + v }
        val o = xs.runningFoldIndexed(0) { i2, acc, v -> acc + i2 + v }
        val p = xs.runningReduce { acc, v -> acc + v }
        val q = xs.runningReduceIndexed { i2, acc, v -> acc + i2 + v }
        val r = xs.reduceIndexed { i2, acc, v -> acc + i2 + v }
        val s = xs.reduceIndexedOrNull { i2, acc, v -> acc + i2 + v }
    }
    """

    /// The same family reached through a `List<Int>` parameter, so the receiver
    /// is not a tracked literal in `CollectionRewriteState`.
    private static let parameterReceiverSource = """
    fun viaParam(xs: List<Int>): Int {
        val a = xs.fold(0) { acc, v -> acc + v }
        val b = xs.foldIndexed(0) { i, acc, v -> acc + i + v }
        val c = xs.foldRight(0) { v, acc -> acc + v }
        val d = xs.foldRightIndexed(0) { i, v, acc -> acc + i + v }
        val e = xs.reduce { acc, v -> acc + v }
        val f = xs.reduceRight { v, acc -> v + acc }
        val g = xs.reduceRightIndexed { idx, v, acc -> acc + idx + v }
        return a + b + c + d + e + f + g
    }

    fun main() {
        println(viaParam(listOf(1, 2, 3)))
    }
    """

    /// `.call` instructions in `body` whose callee is an accumulation name,
    /// with the resolved symbol so a dropped symbol is caught too.
    private static func accumulationCalls(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(callee: String, symbol: SymbolID?)] {
        body.compactMap { instruction in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return nil }
            let name = interner.resolve(callee)
            guard unguardedAccumulationCallees.contains(name)
                || guardedAccumulationCallees.contains(name)
            else { return nil }
            return (name, symbol)
        }
    }

    private static func loweredBody(
        of source: String,
        function: String,
        moduleName: String
    ) throws -> (body: [KIRInstruction], interner: StringInterner) {
        var captured: ([KIRInstruction], StringInterner)?
        let ctx = try kirContext(from: source, moduleName: moduleName, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
        captured = (body, ctx.interner)
        return try #require(captured)
    }

    // MARK: - the ten names dropped from the allowlist

    /// Each of the ten survives the pass as a resolved source call.  If a
    /// future rewrite branch claims one of these names, this fails instead of
    /// silently redirecting a bundled Kotlin declaration to a runtime bridge.
    @Test
    func listAccumulationCallsKeepTheirSourceDeclaration() throws {
        let (body, interner) = try Self.loweredBody(
            of: Self.listAccumulationSource,
            function: "main",
            moduleName: "ListAccumulationPreserve"
        )
        let calls = Self.accumulationCalls(in: body, interner: interner)

        let survivors = Set(calls.map(\.callee))
        #expect(
            survivors == Self.unguardedAccumulationCallees.union(Self.guardedAccumulationCallees),
            "missing: \(Self.unguardedAccumulationCallees.union(Self.guardedAccumulationCallees).subtracting(survivors))"
        )

        // A preserved call keeps the symbol Sema selected; a rewrite emits
        // `symbol: nil` with a `kk_*` callee.
        for call in calls {
            #expect(call.symbol != nil, "\(call.callee) lost its resolved symbol")
        }
    }

    /// No accumulation call is redirected to a runtime bridge.  Matched by
    /// prefix so both the `kk_list_*` legacy names and any `kk_sequence_*`
    /// redirect are caught.
    @Test
    func listAccumulationCallsAreNotRedirectedToRuntimeBridges() throws {
        let (body, interner) = try Self.loweredBody(
            of: Self.listAccumulationSource,
            function: "main",
            moduleName: "ListAccumulationNoBridge"
        )
        let callees = extractCallees(from: body, interner: interner)

        let accumulationSuffixes = Self.unguardedAccumulationCallees
            .union(Self.guardedAccumulationCallees)
        let bridged = callees.filter { callee in
            guard let operation = LoweringTestRuntime.operation(of: callee) else { return false }
            return accumulationSuffixes.contains { operation.hasSuffix("_\($0)") }
        }
        #expect(bridged.isEmpty, "redirected to runtime bridges: \(bridged)")
    }

    /// An untracked receiver (a `List<Int>` parameter rather than a literal)
    /// takes the same route, so the contract does not depend on
    /// `CollectionRewriteState` literal tracking.
    @Test
    func parameterReceiverAccumulationCallsKeepTheirSourceDeclaration() throws {
        let (body, interner) = try Self.loweredBody(
            of: Self.parameterReceiverSource,
            function: "viaParam",
            moduleName: "ListAccumulationParameterReceiver"
        )
        let calls = Self.accumulationCalls(in: body, interner: interner)

        let survivors = Set(calls.map(\.callee))
        #expect(
            survivors == [
                "fold", "foldIndexed", "foldRight", "foldRightIndexed",
                "reduce", "reduceRight", "reduceRightIndexed",
            ],
            "survivors: \(survivors.sorted())"
        )
        for call in calls {
            #expect(call.symbol != nil, "\(call.callee) lost its resolved symbol")
        }
    }
}
#endif
