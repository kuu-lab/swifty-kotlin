#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport
import TestStdlibCache

@Suite
struct SequenceFlatMapLoweringRoutingTests {
    private func lowerSource(_ source: String, moduleName: String) throws -> (CompilationContext, KIRModule) {
        TestStdlibCache.shared.prepare()
        let stdlibLibraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        var result: (CompilationContext, KIRModule)?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: moduleName,
                emit: .kirDump,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: true
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            result = (ctx, try runCollectionLiteralPassOnly(ctx))
        }
        return try #require(result)
    }

    private func call(
        named name: String,
        in body: [KIRInstruction],
        interner: StringInterner
    ) throws -> LoweringTestCall {
        let matches = loweringCalls(in: body).filter { interner.resolve($0.callee) == name }
        try #require(matches.count == 1, "Expected one \(name) call, got: \(matches)")
        return try #require(matches.first)
    }

    @Test
    func ordinaryFlatMapPropagatesSequenceResult() throws {
        let (ctx, module) = try lowerSource(
            """
            fun main() {
                val values = sequenceOf(1, 2).flatMap { listOf(it, it + 1) }
                println(values.toList())
            }
            """,
            moduleName: "SequenceFlatMapOrdinary"
        )
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let flatMap = try call(named: "kk_sequence_flatMap", in: body, interner: ctx.interner)
        let toList = try call(named: "kk_sequence_to_list", in: body, interner: ctx.interner)
        #expect(flatMap.arguments.count == 3)
        #expect(toList.arguments.count == 1)
    }

    @Test
    func capturingFlatMapPreservesItsClosureEnvironment() throws {
        let (ctx, module) = try lowerSource(
            """
            fun main() {
                val multiplier = 3
                val offset = 5
                val values = sequenceOf(1, 2).flatMap { listOf(it * multiplier + offset) }
                println(values.toList())
            }
            """,
            moduleName: "SequenceFlatMapCapturing"
        )
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let flatMap = try call(named: "kk_sequence_flatMap", in: body, interner: ctx.interner)
        let closureRaw = try #require(flatMap.arguments.last)
        #expect(module.arena.expr(closureRaw) != .intLiteral(0))
        _ = try call(named: "kk_sequence_to_list", in: body, interner: ctx.interner)
    }

    @Test
    func indexedFlatMapPropagatesSequenceResult() throws {
        let (ctx, module) = try lowerSource(
            """
            fun main() {
                val values = sequenceOf(2, 4).flatMapIndexed { index, value -> listOf(index + value) }
                println(values.toList())
            }
            """,
            moduleName: "SequenceFlatMapIndexed"
        )
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let flatMap = try call(named: "kk_sequence_flatMapIndexed", in: body, interner: ctx.interner)
        _ = try call(named: "kk_sequence_to_list", in: body, interner: ctx.interner)
        #expect(flatMap.arguments.count == 3)
    }

    @Test
    func packedFunctionValueIsUnpackedForSequenceFlatMap() throws {
        let (ctx, module) = try lowerSource(
            """
            fun collect(transform: (Int) -> Iterable<Int>): List<Int> =
                sequenceOf(1, 2).flatMap(transform).toList()

            fun main() {
                println(collect { listOf(it * 2) })
            }
            """,
            moduleName: "SequenceFlatMapPackedFunction"
        )
        let body = try findKIRFunctionBody(named: "collect", in: module, interner: ctx.interner)
        let calls = loweringCalls(in: body)
        let names = calls.map { ctx.interner.resolve($0.callee) }
        #expect(names.contains("kk_function_value_fn_ptr"))
        #expect(names.contains("kk_function_value_closure_raw"))
        let flatMap = try call(named: "kk_sequence_flatMap", in: body, interner: ctx.interner)
        #expect(flatMap.arguments.count == 3)
        _ = try call(named: "kk_sequence_to_list", in: body, interner: ctx.interner)
    }

    @Test
    func sourceBackedFlatMapShadowKeepsItsCall() throws {
        let (ctx, module) = try lowerSource(
            """
            fun flatMap(sequence: Sequence<Int>, transform: (Int) -> Iterable<Int>): Sequence<Int> = sequence

            fun main() {
                val result = flatMap(sequenceOf(1), { listOf(it) })
                println(result)
            }
            """,
            moduleName: "SequenceFlatMapSourceShadow"
        )
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let shadow = try call(named: "flatMap", in: body, interner: ctx.interner)
        let symbol = try #require(shadow.symbol)
        #expect(sema.symbols.isSourceBackedSymbol(symbol))
        #expect(!loweringCalls(in: body).contains { ctx.interner.resolve($0.callee) == "kk_sequence_flatMap" })
    }

    @Test
    func leanPlanRestrictsRewriteAndResultPropagation() {
        let packed = LeanSequenceFlatMapPlanner.authoritativePlan(
            operation: .flatMap,
            callbackForm: .packedFunctionValue,
            receiverIsSequence: true,
            receiverIsArray: false,
            isSequenceStdlibFunction: true
        )
        #expect(packed.action == .unpackPackedFunctionValue)
        #expect(packed.resultIsSequence)

        let expandedIndexed = LeanSequenceFlatMapPlanner.authoritativePlan(
            operation: .flatMapIndexed,
            callbackForm: .expandedCalleeEnvironment,
            receiverIsSequence: true,
            receiverIsArray: false,
            isSequenceStdlibFunction: true
        )
        #expect(expandedIndexed.action == .useExpandedCalleeEnvironment)
        #expect(expandedIndexed.resultIsSequence)

        for plan in [
            LeanSequenceFlatMapPlanner.authoritativePlan(
                operation: .flatMap,
                callbackForm: .packedFunctionValue,
                receiverIsSequence: true,
                receiverIsArray: false,
                isSequenceStdlibFunction: false
            ),
            LeanSequenceFlatMapPlanner.authoritativePlan(
                operation: .flatMap,
                callbackForm: .packedFunctionValue,
                receiverIsSequence: true,
                receiverIsArray: true,
                isSequenceStdlibFunction: true
            ),
            LeanSequenceFlatMapPlanner.authoritativePlan(
                operation: .flatMap,
                callbackForm: .packedFunctionValue,
                receiverIsSequence: false,
                receiverIsArray: false,
                isSequenceStdlibFunction: true
            ),
        ] {
            #expect(plan.action == .preserve)
            #expect(!plan.resultIsSequence)
        }
    }
}
#endif
