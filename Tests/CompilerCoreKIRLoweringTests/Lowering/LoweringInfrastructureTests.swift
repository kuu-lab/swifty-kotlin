@testable import CompilerCore
import Foundation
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
        let ctx = try loweringContext(from: source, moduleName: "LocParity", emit: .kirDump)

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
// invalidate the snapshot after each executed pass. Without that,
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
        let mul = ctx.interner.intern(LoweringTestRuntime.intrinsic("op_mul"))
        let narrow = ctx.interner.intern(LoweringTestRuntime.intrinsic("int_narrow"))
        var sawSynthesizedMul = false
        var sawNarrowing = false
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { continue }
                if callee == mul { sawSynthesizedMul = true }
                if callee == narrow { sawNarrowing = true }
            }
        }
        #expect(sawSynthesizedMul, "data class hashCode synthesis should emit kk_op_mul")
        #expect(
            sawNarrowing,
            Comment(rawValue: "IntegerNarrowingPass must narrow the synthesized hashCode arithmetic "
                + "even though the pre-pipeline feature scan saw no arithmetic")
        )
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

@Suite("Closure capture planner")
struct ClosureCapturePlannerTests {
    @Test(arguments: [65_533, 65_534, 65_535, 65_536, 100_000])
    func captureLayoutUsesFullWidthCounts(_ count: Int) {
        let decision = LeanClosureCapturePlanner.authoritativeDecision(captureCount: count, captureIndex: count - 1)
        #expect(decision.slotCount == Int64(count + 2))
        #expect(decision.fieldOffset == Int64(count + 1))
        #expect(decision.isValid)
    }

    @Test("Lean decision matches legacy fallback across capture counts and indices")
    func leanDecisionMatchesLegacyFallback() {
        for captureCount in 0 ..< 24 {
            for captureIndex in 0 ..< (captureCount + 2) {
                let input = (captureCount, captureIndex)
                let lean = LeanClosureCapturePlanner.decision(
                    captureCount: input.0,
                    captureIndex: input.1
                )
                let fallback = LeanClosureCapturePlanner.fallbackDecision(
                    captureCount: input.0,
                    captureIndex: input.1
                )
                #expect(lean == fallback)
            }
        }
    }

    @Test("capture field offsets are distinct and inside the allocated slots")
    func captureFieldOffsetsAreDistinctAndInBounds() {
        for captureCount in 1 ..< 16 {
            var offsets: Set<Int64> = []
            for captureIndex in 0 ..< captureCount {
                let decision = LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: captureIndex
                )
                #expect(decision.isValid)
                #expect(decision.fieldOffset >= 2)
                #expect(decision.fieldOffset < decision.slotCount)
                #expect(offsets.insert(decision.fieldOffset).inserted)
            }
        }
    }

    @Test("slot count reserves two header slots beyond the captures")
    func slotCountReservesHeaderSlots() {
        for captureCount in 0 ..< 16 {
            let decision = LeanClosureCapturePlanner.authoritativeDecision(
                captureCount: captureCount,
                captureIndex: 0
            )
            #expect(decision.slotCount == Int64(captureCount + 2))
        }
    }

    @Test("store and reload derive the same offset for every capture")
    func storeAndReloadShareTheSameOffset() {
        for captureCount in 1 ..< 12 {
            for captureIndex in 0 ..< captureCount {
                let storeSide = LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: captureIndex
                )
                let reloadSide = LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: captureIndex
                )
                #expect(storeSide.fieldOffset == reloadSide.fieldOffset)
                #expect(storeSide.fieldOffset == Int64(captureIndex + 2))
            }
        }
    }
    @Test("Generated word batch resolves directly")
    func directGeneratedWordBatch() {
        let rows = [ClosureCapturePlanInput(captureCount: 3, captureIndex: 1)]
        let results = LeanParser.runWordBatch(rows)
        #expect(results?.count == 1)
        if let row = results?.first {
            #expect(row.slotCount == 5)
            #expect(row.fieldOffset == 3)
            #expect(row.valid)
        } else {
            Issue.record("word batch returned no row")
        }
        let invalid = LeanParser.runWordBatch([ClosureCapturePlanInput(captureCount: 2, captureIndex: 2)])
        if let row = invalid?.first {
            #expect(!row.valid)
        } else {
            Issue.record("word batch returned no row")
        }
    }

}

private extension LeanClosureCapturePlanner {
    static func fallbackDecision(captureCount: Int, captureIndex: Int) -> Decision {
        Decision(
            slotCount: Int64(captureCount + 2),
            fieldOffset: Int64(captureIndex + 2),
            isValid: captureIndex < captureCount
        )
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
        let ctx = try kirContext(from: source, moduleName: "UseContentsLowering", emit: .kirDump)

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
