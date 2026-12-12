#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Parity harness for the Lean-migrated branch-merge Sequence provenance
/// resolution (`resolveSequenceProvenanceConflicts`) and the runtime
/// representation decision (`sequenceRuntimeRepresentation`). The reference
/// implementations below transliterate the pre-migration Swift logic; the
/// production entry points now route through `ParserProofs.SequenceProvenanceFacts`
/// in the bundled Lean library.
@Suite
struct SequenceProvenanceFactsParityTests {
    private typealias State = CollectionLiteralLoweringSupport.CollectionRewriteState
    private typealias Facts = CollectionLiteralLoweringSupport.ClassificationFacts
    private typealias Representation = CollectionLiteralLoweringSupport.SequenceRuntimeRepresentation

    // MARK: - Reference implementation (pre-migration Swift semantics)
    //
    // Bit positions mirror `Classification` raw values: `.sequence` 4,
    // `.sequenceSourceObject` 5, `.sequenceType` 16, runtime axis 4/5/12-15,
    // static axis 0-3/6-11/16.

    private static let sequenceBit: UInt32 = 1 << 4
    private static let sourceObjectBit: UInt32 = 1 << 5
    private static let sequenceTypeBit: UInt32 = 1 << 16
    private static let otherRuntimeMask: UInt32 = 0xF000
    private static let runtimeMask: UInt32 = 0xF030
    private static let staticMask: UInt32 = 0x10FCF

    private func referenceResolve(_ facts: UInt32) -> UInt32 {
        if facts & Self.sequenceBit != 0, facts & Self.sourceObjectBit != 0 {
            return facts & ~(Self.sequenceBit | Self.sourceObjectBit)
        }
        return facts
    }

    private func referenceRepresentation(_ facts: UInt32) -> Representation {
        let runtimeFacts = facts & Self.runtimeMask
        let hasRuntimeBox = runtimeFacts & Self.sequenceBit != 0
        let hasSourceObject = runtimeFacts & Self.sourceObjectBit != 0
        let hasOtherRuntimeFact = runtimeFacts & Self.otherRuntimeMask != 0

        if hasRuntimeBox && hasSourceObject {
            return .unknown
        }
        if hasOtherRuntimeFact && (hasRuntimeBox || hasSourceObject) {
            return .unknown
        }
        if hasRuntimeBox {
            return .runtimeBox
        }
        if hasSourceObject {
            return .sourceObject
        }

        let staticFacts = facts & Self.staticMask
        if staticFacts & Self.sequenceTypeBit != 0 {
            return .unknown
        }
        if staticFacts != 0 || runtimeFacts != 0 {
            return .notSequence
        }
        return .unknown
    }

    // MARK: - Exhaustive mask parity

    /// Every mask the production store can produce uses bits 0-16, so the
    /// full input space of both migrated functions is exactly `0 ..< 2^17`.
    /// Iterate it exhaustively: the Lean decisions must agree with the
    /// reference transliteration on every single input.
    @Test
    func leanDecisionsMatchReferenceAcrossEveryReachableMask() {
        var state = State()
        let expr = KIRExprID(rawValue: 1)
        var representationMismatches: [UInt32] = []
        var resolutionMismatches: [UInt32] = []
        for mask in UInt32(0) ..< UInt32(1 << 17) {
            state[expr] = Facts(rawValue: mask)
            if state.sequenceRuntimeRepresentation(of: expr) != referenceRepresentation(mask) {
                representationMismatches.append(mask)
            }
            state.resolveSequenceProvenanceConflicts(at: expr)
            if state[expr].rawValue != referenceResolve(mask) {
                resolutionMismatches.append(mask)
            }
        }
        #expect(
            representationMismatches.isEmpty,
            "representation mismatches \(representationMismatches.count), first: \(representationMismatches.prefix(8))"
        )
        #expect(
            resolutionMismatches.isEmpty,
            "resolution mismatches \(resolutionMismatches.count), first: \(resolutionMismatches.prefix(8))"
        )
    }

    /// `seedCopy` unions branch facts and `propagateCopy` overwrites them;
    /// the migration must preserve that distinction while only the conflict
    /// resolution moved to Lean.
    @Test
    func seedCopyUnionStillFeedsResolutionWhilePropagateCopyOverwrites() {
        let box = KIRExprID(rawValue: 1)
        let source = KIRExprID(rawValue: 2)
        let merged = KIRExprID(rawValue: 3)
        var state = State()
        state.insert(.sequence, box)
        state.insert(.sequenceSourceObject, source)

        state.seedCopy(from: box, to: merged)
        state.seedCopy(from: source, to: merged)
        state.resolveSequenceProvenanceConflicts(at: merged)
        // The union claimed both provenances at once; resolution drops both.
        #expect(state[merged].isEmpty)

        // A propagating copy is a reassignment, so the overwritten slot keeps
        // exactly the source facts and never becomes contradictory.
        state.propagateCopy(from: box, to: merged)
        #expect(state[merged] == Facts(.sequence))
        #expect(state.sequenceRuntimeRepresentation(of: merged) == .runtimeBox)
    }

    // MARK: - Real-KIR branch-merge parity

    /// Two branches seeding the same slot with a `RuntimeSequenceBox` and a
    /// source object respectively: the pre-scan union is contradictory, so
    /// the merged slot must lose both provenances while the producers keep
    /// their own confirmed facts. Runs the pass pre-scan over real KIR in
    /// both copy orders; the union is order-independent.
    @Test(arguments: [true, false])
    func branchMergedProvenanceConflictDropsBothFactsAtScanTime(boxCopiedFirst: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let sema = makeSemaModule().ctx
        let types = sema.types
        let symbols = sema.symbols
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)

        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let box = arena.appendExpr(.temporary(2))
        let seedFn = arena.appendExpr(.temporary(3))
        let nextFn = arena.appendExpr(.temporary(4))
        let sourceObject = arena.appendExpr(.temporary(5))
        let merged = arena.appendExpr(.temporary(6))
        let boxCopy = KIRInstruction.copy(from: box, to: merged)
        let sourceCopy = KIRInstruction.copy(from: sourceObject, to: merged)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1000),
            name: interner.intern("probe"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(
                    callee: interner.intern("__kk_sequence_generate"),
                    arguments: [seed, fn],
                    result: box,
                    canThrow: false
                ),
                .call(
                    symbol: genSymbol,
                    callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                    arguments: [seedFn, nextFn],
                    result: sourceObject,
                    canThrow: true
                ),
                boxCopiedFirst ? boxCopy : sourceCopy,
                boxCopiedFirst ? sourceCopy : boxCopy,
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        var state = State()
        CollectionLiteralLoweringSupport().collectInitialCollectionExprIDs(
            function: function,
            lookup: CollectionLiteralLookupTables(interner: interner),
            arena: arena,
            sema: sema,
            interner: interner,
            state: &state
        )

        // The union claimed both mutually exclusive provenances at once, so
        // the slot's provenance is dropped entirely; the producers keep
        // their own confirmed facts.
        #expect(!state.sequenceExprIDs.contains(merged.rawValue))
        #expect(!state.sequenceSourceObjectExprIDs.contains(merged.rawValue))
        #expect(state.sequenceRuntimeRepresentation(of: merged) == .unknown)
        #expect(state.sequenceExprIDs.contains(box.rawValue))
        #expect(state.sequenceRuntimeRepresentation(of: box) == .runtimeBox)
        #expect(state.sequenceSourceObjectExprIDs.contains(sourceObject.rawValue))
        #expect(state.sequenceRuntimeRepresentation(of: sourceObject) == .sourceObject)
    }

    /// End-to-end pin for the rewrite-phase interaction: the rewrite pass
    /// re-propagates copies with reassignment (`propagateCopy`) semantics, so
    /// after a linearized branch merge the textually last copy decides the
    /// merged slot's provenance at rewrite time. This is the migration-era
    /// end-to-end behavior and must not change silently.
    @Test(arguments: [true, false])
    func branchMergeEndToEndFollowsTheLastCopyAtRewriteTime(boxCopiedFirst: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)

        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let box = arena.appendExpr(.temporary(2))
        let seedFn = arena.appendExpr(.temporary(3))
        let nextFn = arena.appendExpr(.temporary(4))
        let sourceObject = arena.appendExpr(.temporary(5))
        let merged = arena.appendExpr(.temporary(6))
        let n = arena.appendExpr(.temporary(7))
        let taken = arena.appendExpr(.temporary(8))
        let boxCopy = KIRInstruction.copy(from: box, to: merged)
        let sourceCopy = KIRInstruction.copy(from: sourceObject, to: merged)
        let (module, declID) = makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, fn],
                result: box,
                canThrow: false
            ),
            .call(
                symbol: genSymbol,
                callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                arguments: [seedFn, nextFn],
                result: sourceObject,
                canThrow: true
            ),
            boxCopiedFirst ? boxCopy : sourceCopy,
            boxCopiedFirst ? sourceCopy : boxCopy,
            .call(callee: interner.intern("take"), arguments: [merged, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        // boxCopiedFirst means the source-object copy is textually last, so
        // the merged slot ends the rewrite phase with source-object facts and
        // `take` is not rewritten; the reverse order ends with runtime-box
        // facts and rewrites.
        if boxCopiedFirst {
            #expect(
                !callees.contains("kk_sequence_take"),
                "last-copy source-object provenance must not rewrite take, got: \(callees)"
            )
            #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
        } else {
            #expect(
                callees.contains("kk_sequence_take"),
                "last-copy runtime-box provenance should rewrite take, got: \(callees)"
            )
        }
    }

    /// Control for the merge scenario: a slot seeded only from the
    /// runtime-box branch keeps its provenance, so `take` rewrites.
    @Test
    func singleBranchRuntimeBoxCopyStillRewritesTake() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let box = arena.appendExpr(.temporary(2))
        let merged = arena.appendExpr(.temporary(3))
        let n = arena.appendExpr(.temporary(4))
        let taken = arena.appendExpr(.temporary(5))
        let (module, declID) = makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, fn],
                result: box,
                canThrow: false
            ),
            .copy(from: box, to: merged),
            .call(callee: interner.intern("take"), arguments: [merged, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try CollectionLiteralLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner))
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            callees.contains("kk_sequence_take"),
            "unmerged runtime-box provenance should still rewrite take, got: \(callees)"
        )
    }

    /// Control for the merge scenario: a slot seeded only from the
    /// source-object branch keeps source-backed provenance, so `take` does
    /// not rewrite even without any contradiction.
    @Test
    func singleBranchSourceObjectCopyKeepsBundledTake() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)
        let seedFn = arena.appendExpr(.temporary(0))
        let nextFn = arena.appendExpr(.temporary(1))
        let sourceObject = arena.appendExpr(.temporary(2))
        let merged = arena.appendExpr(.temporary(3))
        let n = arena.appendExpr(.temporary(4))
        let taken = arena.appendExpr(.temporary(5))
        let (module, declID) = makeModule(body: [
            .call(
                symbol: genSymbol,
                callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                arguments: [seedFn, nextFn],
                result: sourceObject,
                canThrow: true
            ),
            .copy(from: sourceObject, to: merged),
            .call(callee: interner.intern("take"), arguments: [merged, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            !callees.contains("kk_sequence_take"),
            "unmerged source-object provenance must not rewrite take, got: \(callees)"
        )
        #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
    }

    // MARK: - Helpers

    private func makeKIRContextWithSema(
        interner: StringInterner
    ) -> (KIRContext, TypeSystem, SymbolTable) {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diag = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diag).ctx
        let ctx = makeKIRContext(
            moduleName: "SequenceProvenanceFactsParity",
            interner: interner,
            sema: sema,
            diagnostics: diag
        )
        return (ctx, types, symbols)
    }
}
#endif
