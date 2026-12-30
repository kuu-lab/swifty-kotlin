@testable import CompilerCore
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct WideProgressionStepPropertyTests {
    @Test
    func declarationlessWideProgressionStepPropertiesRetainTheirSignedWidth() throws {
        let ctx = try kirContext(from: """
            fun longLiteral(): Long = (1L..10000000000L step 4294967296L).step
            fun longDesc(): Long = (10000000000L downTo 1L step 4294967296L).step
            fun ulongLiteral(): Long = (1uL..10000000000uL step 4294967296L).step
            fun ulongDesc(): Long = (10000000000uL downTo 1uL step 4294967296L).step
            fun longRange(): Long = (1L..8L).step
            fun uintRange(): Int = (1u..8u).step
            fun charRange(): Int = ('a'..'z').step
            fun intRange(): Int = (1..8).step
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        for (name, link, type) in [
            ("longLiteral", "__kk_long_range_step", sema.types.longType),
            ("longDesc", "__kk_long_range_step", sema.types.longType),
            ("ulongLiteral", "__kk_ulong_range_step", sema.types.longType),
            ("ulongDesc", "__kk_ulong_range_step", sema.types.longType),
            ("longRange", "__kk_long_range_step", sema.types.longType),
            ("uintRange", "__kk_uint_range_step", sema.types.intType),
            ("charRange", "__kk_range_step", sema.types.intType),
            ("intRange", "__kk_range_step", sema.types.intType),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            let calls = body.compactMap { instruction -> KIRExprID? in
                guard case let .call(symbol, callee, args, result, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == link
                else { return nil }
                #expect(symbol == nil && args.count == 1, "\(name)")
                return result
            }
            #expect(calls.count == 1, "\(name)")
            #expect(calls.allSatisfy { kir.arena.exprType($0) == type }, "\(name)")
        }
        _ = try semaContext(from: """
            fun badLong(): Int = (1L..8L).step
            fun badULong(): Int = (1uL..8uL).step
            """, expecting: [.error("KSWIFTK-SEMA-0469", count: 2)], includeStdlib: false)
        _ = try semaContext(from: """
            fun safeLong(): Long? = (1L..8L)?.step
            fun safeULong(): Long? = (1uL..8uL)?.step
            """, includeStdlib: false)
    }

    @Test
    func ordinaryStepPropertiesRemainSelectedInSourceAndProjectMetadata() throws {
        let declarations = """
        package kotlin.ranges
        class LongRange { val step: String get() = "ordinary" }
        class ULongRange { val step: Int get() = 17 }
        """
        let calls = """
        fun direct(r: LongRange): String = r.step
        fun safe(r: LongRange?): String? = r?.step
        fun unsigned(r: ULongRange): Int = r.step
        fun unsignedSafe(r: ULongRange?): Int? = r?.step
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            for (owner, result) in [("LongRange", sema.types.stringType), ("ULongRange", sema.types.intType)] {
                let property = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", owner, "step"].map(context.interner.intern)))
                #expect(sema.symbols.isSourceBackedSymbol(property))
                let reads = sema.bindings.identifierSymbols.filter { $0.value == property }
                #expect(reads.count == 2, "\(owner)")
                #expect(Set(reads.keys.compactMap { sema.bindings.exprType(for: $0) }) == Set([result, sema.types.makeNullable(result)]))
            }
        }
        try check(semaContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("WideStepProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "WideStepProject", inputs: [input], outputPath: library.path,
                emit: .library, target: defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.LongRange
            import kotlin.ranges.ULongRange
            """ + "\n" + calls) { input in
            let context = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }
}
