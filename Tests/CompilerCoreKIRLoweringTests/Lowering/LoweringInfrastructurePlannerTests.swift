import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

// ARCH-019: every lowering pass must keep `instructionLocations` parallel to
// `body`. This test lowers a source that exercises passes which rewrite,
// expand, and synthesize instructions (tailrec, for loops, when, lambdas,
// try/catch, coroutines) and asserts the invariant holds for every function.
struct LoweringInstructionLocationParityTests {
    @Test
    func testInstructionLocationsStayParallelAcrossLoweringPasses() throws {
        let source = """
        tailrec fun countdown(n: Int, acc: Int): Int {
            if (n == 0) return acc
            return countdown(n - 1, acc + n)
        }
        fun pick(x: Int): String = when (x) {
            0 -> "zero"
            in 1..3 -> "small"
            else -> "big"
        }
        suspend fun fetchAll(items: List<Int>): Int {
            var total = 0
            for (item in items) {
                total += item
            }
            return total
        }
        fun risky(x: Int): Int {
            try {
                val fn = { v: Int -> v * 2 }
                return fn(x)
            } catch (e: Exception) {
                return -1
            } finally {
                println("done")
            }
        }
        fun main() {
            println(countdown(10, 0))
            println(pick(2))
            println(risky(4))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "LocParity", emit: .kirDump, includeStdlib: true)

        let module = try #require(ctx.kir)
        var functionCount = 0
        var hasNonNilLocation = false
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else { continue }
            functionCount += 1
            #expect(
                function.instructionLocations.count == function.body.count,
                Comment(rawValue: "\(ctx.interner.resolve(function.name)): instructionLocations "
                    + "has \(function.instructionLocations.count) entries for "
                    + "\(function.body.count) instructions")
            )
            if function.instructionLocations.contains(where: { $0 != nil }) {
                hasNonNilLocation = true
            }
        }
        #expect(functionCount > 0)
        #expect(hasNonNilLocation, "all instruction locations were lost during lowering")
    }
}

// `LoweringPhase` takes a `KIRModule.scanFeatures()` snapshot before the pass
// pipeline and several passes gate `shouldRun` on it. A pass that ran may have
// synthesized instructions the snapshot never saw, so the driver must
// invalidate the snapshot whenever a pass changes feature-scan inputs. Without that,
// `IntegerNarrowingPass` skipped modules whose only Int arithmetic was the
// `hashCode` synthesized by `DataEnumSealedSynthesisPass`, and
// `P(Int.MAX_VALUE, Int.MAX_VALUE).hashCode()` overflowed in 64 bits instead of
// wrapping to `-32` like kotlinc.
struct LoweringFeatureRescanTests {
    @Test
    func testIntegerNarrowingRunsForSynthesizedDataClassHashCode() throws {
        // No arithmetic operator anywhere in user code: the pre-pipeline scan
        // sees neither `.binary` instructions nor `kk_op_*` callees.
        let source = """
        data class P(val a: Int, val b: Int)

        fun main() {
            val p = P(2147483647, 2147483647)
            val h = p.hashCode()
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "FeatureRescan", emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let narrow = ctx.interner.intern(LoweringTestRuntime.intrinsic("int_narrow"))
        var sawNarrowing = false
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { continue }
                if callee == narrow { sawNarrowing = true }
            }
        }
        #expect(
            sawNarrowing,
            Comment(rawValue: "IntegerNarrowingPass must narrow the synthesized hashCode arithmetic "
                + "even though the pre-pipeline feature scan saw no arithmetic")
        )
    }

    @Test
    func testFeatureScanInputRevisionTracksOnlyRelevantArenaChanges() {
        let interner = StringInterner()
        let arena = KIRArena()
        _ = makeModule(body: [.returnUnit], interner: interner, arena: arena)
        let initial = arena.featureScanInputsRevision

        _ = arena.appendExpr(.unit, type: TypeSystem().unitType)
        arena.transformFunctions { $0 }
        #expect(arena.featureScanInputsRevision == initial)

        let callee = interner.intern(LoweringTestRuntime.intrinsic("op_add"))
        arena.transformFunctions { fn in
            var updated = fn
            updated.replaceBody(
                [.call(callee: callee, arguments: [], result: nil, canThrow: false), .returnUnit],
                locations: [nil, nil]
            )
            return updated
        }
        let afterBodyChange = arena.featureScanInputsRevision
        #expect(afterBodyChange != initial)

        arena.transformFunctions { $0 }
        #expect(arena.featureScanInputsRevision == afterBodyChange)

        guard case let .function(function)? = arena.declarations.last else {
            Issue.record("Expected a function declaration")
            return
        }
        _ = arena.appendDecl(.function(function))
        #expect(arena.featureScanInputsRevision != afterBodyChange)
    }

    @Test
    func testTrackedAppendOnlyFeatureScanAndTransformFallbackMatchFullScan() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let sharedCallee = interner.intern("shared")
        let addedCallee = interner.intern("added")
        let (module, _) = makeModule(
            body: [.call(callee: sharedCallee, arguments: [], result: nil, canThrow: false), .returnUnit],
            interner: interner, arena: arena
        )
        guard case let .function(template)? = arena.declarations.last else {
            Issue.record("Expected a function declaration")
            return
        }
        let value = KIRExprID(rawValue: 0)
        func function(
            body: [KIRInstruction], params: [KIRParameter] = [],
            flagged: Bool = false
        ) -> KIRFunction {
            // Duplicate symbols must still contribute by declaration, not by symbol.
            KIRFunction(symbol: template.symbol, name: template.name, params: params,
                        returnType: template.returnType, body: body, isSuspend: flagged,
                        isInline: flagged, isTailrec: flagged)
        }
        func assertMatchesFullScan() {
            module.invalidateFeatureScanForTrackedArenaChange()
            module.ensureFeaturesScanned()
            let features = module.features
            let callees = module.usedCallees
            module.scanFeatures()
            #expect(module.features == features)
            #expect(module.usedCallees == callees)
        }

        module.scanFeatures()
        _ = arena.appendDecl(.global(KIRGlobal(symbol: template.symbol, type: template.returnType)))
        _ = arena.appendDecl(.function(function(body: [], params: [
            KIRParameter(symbol: template.symbol, type: template.returnType),
        ])))
        assertMatchesFullScan()
        #expect(!module.features.contains(.hasNonTerminatedFunction))
        #expect(module.usedCallees == [sharedCallee])

        _ = arena.appendDecl(.function(function(body: [])))
        assertMatchesFullScan()
        #expect(module.features.contains(.hasNonTerminatedFunction))

        _ = arena.appendDecl(.function(function(body: [
            .beginBlock,
            .binary(op: .add, lhs: value, rhs: value, result: value),
            .unary(op: .not, operand: value, result: value),
            .nullAssert(operand: value, result: value),
            .call(callee: sharedCallee, arguments: [], result: nil, canThrow: false),
            .virtualCall(callee: addedCallee, receiver: value, arguments: [],
                         result: nil, canThrow: false, dispatch: .vtable(slot: 0)),
            .returnUnit,
        ], flagged: true)))
        assertMatchesFullScan()
        #expect(module.features.rawValue == 0xff)
        #expect(module.usedCallees == [sharedCallee, addedCallee])

        // Even a no-op transform conservatively invalidates append-only reuse
        // on the next tracked invalidation; its existing feature revision
        // contract is unchanged.
        let revision = arena.featureScanInputsRevision
        arena.transformFunctions { $0 }
        #expect(arena.featureScanInputsRevision == revision)
        _ = arena.appendDecl(.function(function(body: [.returnUnit])))
        assertMatchesFullScan()

        // Exercise the parallel storage path too. Removing the last producer
        // of a feature/callee cannot be handled by a stale prefix union.
        arena.isParallelTransformActive = true
        arena.transformFunctions { original in
            KIRFunction(symbol: original.symbol, name: original.name, params: original.params,
                        returnType: original.returnType, body: [.returnUnit],
                        isSuspend: false, isInline: false)
        }
        arena.isParallelTransformActive = false
        assertMatchesFullScan()
        #expect(module.features.isEmpty)
        #expect(module.usedCallees.isEmpty)

        // A public full scan inside a serial transform observes only the
        // declarations written so far. Later writes in the same invocation
        // must also make that prefix ineligible for append-only reuse.
        var scannedDuringTransform = false
        arena.transformFunctions { original in
            if !scannedDuringTransform {
                module.scanFeatures()
                scannedDuringTransform = true
            }
            return KIRFunction(
                symbol: original.symbol, name: original.name, params: original.params,
                returnType: original.returnType,
                body: [.call(callee: addedCallee, arguments: [], result: nil, canThrow: false), .returnUnit],
                isSuspend: false, isInline: true
            )
        }
        assertMatchesFullScan()
        #expect(module.features.contains(.hasInlineFunction))
        #expect(module.usedCallees == [addedCallee])
    }

    @Test
    func testInvalidateFeatureScanForcesRescan() {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, _) = makeModule(body: [.returnUnit], interner: interner, arena: arena)

        module.scanFeatures()
        #expect(module.usedCallees.isEmpty)

        let callee = interner.intern(LoweringTestRuntime.intrinsic("op_add"))
        let result = arena.appendExpr(.temporary(0), type: TypeSystem().unitType)
        arena.transformFunctions { fn in
            var updated = fn
            updated.replaceBody(
                [
                    .call(callee: callee, arguments: [], result: result, canThrow: false),
                    .returnUnit,
                ],
                locations: [nil, nil]
            )
            return updated
        }

        module.ensureFeaturesScanned()
        #expect(!module.usedCallees.contains(callee), "ensureFeaturesScanned must not rescan while the snapshot is fresh")

        module.invalidateFeatureScan()
        module.ensureFeaturesScanned()
        #expect(module.usedCallees.contains(callee), "invalidateFeatureScan must make the next ensureFeaturesScanned rescan")
    }
}

@Suite
struct NativeCInteropUseContentsLoweringTests {
    @Test
    func testUseContentsLowersReceiverInitializationCopy() throws {
        let source = """
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.ExperimentalForeignApi
        import kotlinx.cinterop.useContents

        @ExperimentalForeignApi
        fun <T : CStructVar> expose(value: CValue<T>): T {
            return value.useContents { this }
        }
        """
        let ctx = try kirContext(from: source, moduleName: "UseContentsLowering", emit: .kirDump, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try #require(ctx.kir)
        let expose = try findKIRFunction(named: "expose", in: module, interner: ctx.interner)

        func symbol(of exprID: KIRExprID) -> SymbolID? {
            guard case let .symbolRef(symbol) = module.arena.expr(exprID) else { return nil }
            return symbol
        }

        let receiverCopies = expose.body.compactMap { instruction -> (from: SymbolID, to: KIRExprID, toSymbol: SymbolID)? in
            guard case let .copy(from, to) = instruction,
                  let fromSymbol = symbol(of: from),
                  let toSymbol = symbol(of: to)
            else { return nil }
            return (from: fromSymbol, to: to, toSymbol: toSymbol)
        }

        let receiverCopy = try #require(
            receiverCopies.first,
            "useContents lowering must copy the CValue receiver into the block's synthetic receiver storage; body: \(expose.body)"
        )
        #expect(
            receiverCopy.from != receiverCopy.toSymbol,
            "Receiver copy should move the lowered receiver into a distinct synthetic storage symbol"
        )

        let copyIndex = try #require(expose.body.firstIndex { instruction in
            if case let .copy(_, to) = instruction { return to == receiverCopy.to }
            return false
        })
        let storageIsRead = expose.body[(copyIndex + 1)...].contains { instruction in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction else { return false }
            return arguments.contains(receiverCopy.to)
        }
        #expect(storageIsRead, "Initialized useContents receiver storage must be captured by the block")
    }
}

@Suite
struct BlockNormalizationPlannerTests {
    private func makeModule(
        body: [KIRInstruction], locations: [SourceRange?], interner: StringInterner, arena: KIRArena
    ) -> (KIRModule, KIRDeclID) {
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("main"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: false, isInline: false,
            instructionLocations: locations
        )
        let declID = arena.appendDecl(.function(function))
        return (KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena), declID)
    }

    private func functionInDecl(_ declID: KIRDeclID, module: KIRModule) -> KIRFunction? {
        module.arena.decl(declID)?.function
    }

    private func range(_ offset: Int) -> SourceRange {
        SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: offset),
            end: SourceLocation(file: FileID(rawValue: 0), offset: offset + 1)
        )
    }

    @Test
    func emptyFunctionReceivesReturnUnit() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = makeModule(body: [], locations: [], interner: interner, arena: arena)

        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let function = try #require(functionInDecl(declID, module: module))
        #expect(function.body == [.returnUnit])
        #expect(function.instructionLocations == [nil])
    }

    @Test
    func keptInstructionsKeepParallelSourceLocations() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let locations: [SourceRange?] = [range(10), range(20), range(30), range(40)]
        let (module, declID) = makeModule(
            body: [.beginBlock, .nop, .endBlock, .returnUnit],
            locations: locations, interner: interner, arena: arena
        )

        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let function = try #require(functionInDecl(declID, module: module))
        #expect(function.body == [.nop, .returnUnit])
        #expect(function.instructionLocations == [locations[1], locations[3]])
    }

    @Test
    func missingLocationsAndAlreadyReturningBodiesRemainAlignedAndIdempotent() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let value = arena.appendExpr(.temporary(0))
        let (module, declID) = makeModule(
            body: [.beginBlock, .nop, .endBlock, .returnValue(value)],
            locations: [], interner: interner, arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try NormalizeBlocksPass().run(module: module, ctx: ctx)
        let once = try #require(functionInDecl(declID, module: module))
        #expect(once.body == [.nop, .returnValue(value)])
        #expect(once.instructionLocations == [nil, nil])

        try NormalizeBlocksPass().run(module: module, ctx: ctx)
        let twice = try #require(functionInDecl(declID, module: module))
        #expect(twice.body == once.body)
        #expect(twice.instructionLocations == once.instructionLocations)
    }
}

@Suite
struct ControlFlowBlockPlannerTests {
    private struct BlockShape: Equatable {
        let instructions: [Int]
        let successors: [Int]
    }

    private func shapes(_ blocks: [CoroutineLoweringPass.CFGBlock]) -> [BlockShape] {
        blocks.map { block in
            BlockShape(instructions: block.instructions.map(\.sourceIndex), successors: block.successors)
        }
    }

    private func expr(_ value: Int32) -> KIRExprID {
        KIRExprID(rawValue: value)
    }

    @Test
    func emptyInputHasNoBlocks() {
        #expect(CoroutineLoweringPass().buildControlFlowBlocks([]).isEmpty)
    }

    @Test
    func conditionalBranchUsesTargetThenFallthroughOrder() {
        let blocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .jumpIfEqual(lhs: expr(1), rhs: expr(2), target: 10),
            .nop,
            .label(10),
            .returnUnit,
        ])
        #expect(shapes(blocks) == [
            BlockShape(instructions: [0], successors: [2, 1]),
            BlockShape(instructions: [1], successors: [2]),
            BlockShape(instructions: [2, 3], successors: []),
        ])
    }

    @Test
    func loopBackEdgeAndTrailingJumpArePreserved() {
        let loopBlocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .label(10),
            .nop,
            .jump(10),
            .nop,
            .returnUnit,
        ])
        #expect(shapes(loopBlocks) == [
            BlockShape(instructions: [0, 1, 2], successors: [0]),
            BlockShape(instructions: [3, 4], successors: []),
        ])

        let trailingBlocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .jump(20),
            .label(20),
        ])
        #expect(shapes(trailingBlocks) == [
            BlockShape(instructions: [0], successors: [1]),
            BlockShape(instructions: [1], successors: []),
        ])
    }

    @Test
    func leanPathExercisesInputConversionAndOutputValidation() throws {
        let input: [KIRInstruction] = [
            .jumpIfEqual(lhs: expr(1), rhs: expr(2), target: 2),
            .nop,
            .label(2),
            .returnUnit,
        ]
        let blocks = try #require(CoroutineLoweringPass().leanControlFlowBlocks(input))
        #expect(blocks.flatMap(\.instructions).map(\.instruction) == input)
        #expect(shapes(blocks) == [
            BlockShape(instructions: [0], successors: [2, 1]),
            BlockShape(instructions: [1], successors: [2]),
            BlockShape(instructions: [2, 3], successors: []),
        ])
    }

    @Test
    func leanPathDistinguishesSignedLabelExtremes() throws {
        let blocks = try #require(CoroutineLoweringPass().leanControlFlowBlocks([
            .label(.min),
            .jumpIfNotNull(value: expr(1), target: .max),
            .jump(.min),
            .label(.max),
            .returnUnit,
        ]))
        #expect(shapes(blocks) == [
            BlockShape(instructions: [0, 1], successors: [2, 1]),
            BlockShape(instructions: [2], successors: [0]),
            BlockShape(instructions: [3, 4], successors: []),
        ])
    }
}

struct KIRStageTests {
    @Test
    func testDefaultLoweringPassesDeclareAnOrderedStagePipeline() {
        var stage: KIRStage = .raw

        for pass in LoweringPhase.makeDefaultPasses() {
            let passType = type(of: pass)
            #expect(
                passType.requiredStage == stage,
                "\(passType.name) requires \(passType.requiredStage), current stage is \(stage)"
            )
            #expect(
                passType.producedStage >= passType.requiredStage,
                "\(passType.name) regresses from \(passType.requiredStage) to \(passType.producedStage)"
            )
            stage = passType.producedStage
        }

        #expect(stage == .abiLowered)
    }

    @Test
    func testLoweringPhasePublishesABILoweredStageAfterSuccessfulRun() throws {
        let module = KIRModule(files: [], arena: KIRArena())
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "KIRStage",
            includeStdlib: false
        )
        ctx.kir = module

        try LoweringPhase().run(ctx)

        #expect(module.stage == .abiLowered)
    }

    #if DEBUG
    @Test
    func testLoweringPhaseRejectsAnOutOfOrderPassBeforeRunningIt() {
        let module = KIRModule(files: [], arena: KIRArena())
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "KIRStageViolation",
            includeStdlib: false
        )
        ctx.kir = module

        let incorrectlyOrderedPhase = LoweringPhase(passes: [
            TailrecLoweringPass(),
            NormalizeBlocksPass(),
            TailrecLoweringPass(),
        ])

        #expect(throws: KIRStageViolation.self) {
            try incorrectlyOrderedPhase.run(ctx)
        }
        #expect(module.stage == .desugared)
        #expect(module.executedLowerings == [
            TailrecLoweringPass.name,
            NormalizeBlocksPass.name,
        ])
    }
    #endif
}
