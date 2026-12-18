#if canImport(Testing)
import Foundation
@testable import CompilerCore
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

}
#endif
