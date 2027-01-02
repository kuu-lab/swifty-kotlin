@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeWindowBootstrapTests {
    @Test(arguments: [
        "fun bad() = (1L..8L).windowed(other = 2)",
        "fun bad() = ('a'..'z').windowed(other = 2)",
        "fun bad(v: String) = (1L..8L).windowed(v)",
        "fun bad(v: Long) = ('a'..'z').windowed(v)",
        "fun bad(v: Short) = (1L..8L).windowed(size = 2, step = v)",
        "fun bad(v: Int) = ('a'..'z').windowed(size = 2, partialWindows = v)",
        "fun bad(v: Boolean?) = (1L..8L).windowed(size = 2, partialWindows = v)",
        "fun bad(v: Int?) = ('a'..'z').windowed(size = v)",
        "fun bad(v: IntArray) = (1L..8L).windowed(*v)",
        "fun bad() = ('a'..'z').windowed(partialWindows = true)",
        "fun bad() = (1L..8L).windowed(size = 2, size = 3)",
        "fun bad() = ('a'..'z').windowed(2, 3, true, false)",
        "fun bad() = (1L..8L).windowed()",
        "fun bad() = (1L..8L)?.windowed(other = 2)",
        "fun bad(v: Int?) = ('a'..'z')?.windowed(size = 2, step = v)",
        "fun bad(f: (List<Long>) -> Int) = (1L..8L).windowed(2, f)",
        "fun bad() = (1..8).windowed(2)",
        "fun bad() = (1u..8u).windowed(2)",
        "fun bad() = (1uL..8uL).windowed(2)",
    ])
    func invalidOrUnsupportedScalarShapesRequireDeclarations(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(source): \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024", "\(source): \(errors)")
    }

    @Test
    func scalarWindowOperandsMapBeforeEmissionWithoutReorderingEvaluation() throws {
        let ctx = try kirContext(from: """
            fun defaults() = (1L..8L).windowed(2)
            fun stride() = ('a'..'z').windowed(2, 3)
            fun partial() = (1L..8L).windowed(partialWindows = true, size = 2)
            fun reordered() = ('a'..'z').windowed(step = 3, partialWindows = true, size = 2)
            fun safe() = (1L..8L)?.windowed(partialWindows = true, size = 2)
            fun start(): Long = 1L
            fun nextPartial(): Boolean = true
            fun nextStep(): Int = 3
            fun nextSize(): Int = 2
            fun evaluation() = (start()..8L).windowed(
                partialWindows = nextPartial(), step = nextStep(), size = nextSize())
            fun safeEvaluation() = (start()..8L)?.windowed(
                partialWindows = nextPartial(), step = nextStep(), size = nextSize())
            """, includeStdlib: false)
        let kir = try #require(ctx.kir)
        for (name, expectedStep, expectedPartial) in [
            ("defaults", Int64(1), false), ("stride", 3, false),
            ("partial", 1, true), ("reordered", 3, true), ("safe", 1, true),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            let calls = body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, args, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_range_windowed" else { return nil }
                #expect(symbol == nil, "\(name)")
                return args
            }
            #expect(calls.count == 1, "\(name)")
            let args = try #require(calls.first)
            try #require(args.count == 4)
            #expect(kir.arena.expr(args[1]) == .intLiteral(2), "\(name)")
            #expect(kir.arena.expr(args[2]) == .intLiteral(expectedStep), "\(name)")
            if expectedPartial {
                #expect(kir.arena.expr(args[3]) == .boolLiteral(true), "\(name)")
            } else {
                #expect(kir.arena.expr(args[3]) == .intLiteral(0), "\(name)")
            }
        }
        for name in ["evaluation", "safeEvaluation"] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            let calls = body.compactMap { instruction -> (String, [KIRExprID], KIRExprID?)? in
                guard case let .call(_, callee, args, result, _, _, _, _) = instruction else { return nil }
                return (ctx.interner.resolve(callee), args, result)
            }
            let expectedOrder = ["start", "nextPartial", "nextStep", "nextSize"]
            #expect(calls.map { $0.0 }.filter { expectedOrder.contains($0) } == expectedOrder, "\(name)")
            let carrier = try #require(calls.first { $0.0 == "__kk_range_windowed" })
            let size = try #require(calls.first { $0.0 == "nextSize" }?.2)
            let step = try #require(calls.first { $0.0 == "nextStep" }?.2)
            let partial = try #require(calls.first { $0.0 == "nextPartial" }?.2)
            #expect(Array(carrier.1.dropFirst()) == [size, step, partial], "\(name)")
        }
        // The ordinary ABI lowering phase supplies the final throwing
        // contract for these runtime calls, after the source operands map.
        try LoweringPhase().run(ctx)
        for name in ["defaults", "stride", "partial", "reordered", "safe", "evaluation", "safeEvaluation"] {
            let body = try findKIRFunctionBody(named: name, in: try #require(ctx.kir), interner: ctx.interner)
            #expect(body.filter {
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = $0
                else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == "__kk_range_windowed"
                    && args.count == 4 && canThrow
            }.count == 1, "\(name)")
        }
    }

    @Test
    func ordinarySourceAndArtifactWindowOverloadsRemainAuthoritative() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun windowed(marker: String): String = marker }
            class CharRange
            fun CharRange.windowed(marker: String): String = marker
            """
        let calls = """
            fun member(r: LongRange): String = r.windowed(marker = "ok")
            fun extensionCall(r: CharRange): String = r.windowed(marker = "ok")
            fun safeMember(r: LongRange?): String? = r?.windowed(marker = "ok")
            fun safeExtension(r: CharRange?): String? = r?.windowed(marker = "ok")
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "windowed"].map(ctx.interner.intern)))
            let ext = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "windowed"].map(ctx.interner.intern)))
            for (name, target) in [("member", member), ("extensionCall", ext),
                                   ("safeMember", member), ("safeExtension", ext)] {
                let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
                #expect(sema.symbols.isSourceBackedSymbol(target))
                #expect(body.contains {
                    guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                    return symbol == target && args.count == 2
                }, "\(name)")
            }
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeWindowProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeWindowProject", inputs: [input], outputPath: library.path,
                emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.windowed
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
