@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeFoldBootstrapShapeTests {
    @Test
    func existingLambdaAndReferenceCarriersRemainValid() throws {
        let ctx = try kirContext(from: """
            fun left(acc: Any, element: Long): Any = acc
            fun indexed(index: Int, acc: Any, element: Char): Any = acc
            fun direct(): Any = (1L..3L).fold(0) { a, b -> a }
            fun indexedLambda(): Any = ('a'..'c').foldIndexed("") { i, a, b -> a }
            fun named(): Any = (1L..3L).fold(initial = 0, operation = { a, b -> a })
            fun trailing(): Any = (1L..3L).fold(initial = 0) { a, b -> a }
            fun reference(): Any = (1L..3L).fold(initial = 0, operation = ::left)
            fun indexedReference(): Any = ('a'..'c').foldIndexed(0, ::indexed)
            """)
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, runtime) in [
            ("direct", "__kk_range_fold"), ("indexedLambda", "__kk_range_foldIndexed"),
            ("named", "__kk_range_fold"), ("trailing", "__kk_range_fold"),
            ("reference", "__kk_range_fold"), ("indexedReference", "__kk_range_foldIndexed")
        ] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            #expect(function.body.filter {
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == runtime && args.count == 4 && canThrow
            }.count == 1, "\(name)")
        }
    }

    @Test(arguments: [
        "fun bad(): Any = (1L..3L).fold(0, 1)",
        "fun bad(): Any = ('a'..'c').foldIndexed(0, \"bad\")",
        "fun bad(): Any = (1L..3L).fold(initial = 0, wrong = { a, b -> a })",
        "fun bad(): Any = (1L..3L).fold(wrong = 0, operation = { a, b -> a })",
        "fun bad(): Any = ('a'..'c').foldIndexed(initial = 0, initial = 1)",
        "fun bad(): Any = (1L..3L).fold(operation = 1, initial = 0)",
        "fun bad(op: (Long) -> Any): Any = (1L..3L).fold(0, op)",
        "fun bad(op: (Int, Char) -> Any): Any = ('a'..'c').foldIndexed(0, op)",
        "fun bad(op: ((Any, Long) -> Any)?): Any = (1L..3L).fold(0, op)",
        "fun bad(op: suspend (Any, Long) -> Any): Any = (1L..3L).fold(0, op)",
        "fun bad(op: Any): Any = (1L..3L).fold(0, op)",
        "fun bad(xs: Array<Any>): Any = (1L..3L).fold(0, *xs)",
        "fun bad(xs: Array<Any>): Any = (1L..3L).fold(*xs, { a, b -> a })",
        "fun bad(): Any = (1L..3L).fold(0)",
        "fun bad(): Any = (1L..3L).fold(0, 1, 2)",
        "fun bad(): Any = ('a'..'c').foldIndexed(0)",
        "fun bad(): Any? = (1L..3L)?.fold(0, 1)",
        "fun bad(): Any? = ('a'..'c')?.foldIndexed(0, \"bad\")",
        // Existing declarationless Int/UInt indexed folds are unsupported.
        "fun bad(): Any = (1..3).foldIndexed(0) { i, a, b -> a }",
        "fun bad(): Any = (1u..3u).foldIndexed(0) { i, a, b -> a }"
    ])
    func invalidFoldCallbackShapeIsNotAdmitted(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(source): \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024", "\(source): \(errors)")
    }

    @Test
    func validCallableShapeStillPassesSema() throws {
        // Generic accumulator inference and reordering/opaque callback ABI are
        // independent work. Do not mistake this Sema acceptance for executable
        // compatibility of the older declarationless lowering path.
        try semaContext(from: """
            fun forwarded(op: (Any, Long) -> Any): Any = (1L..3L).fold(0, op)
            fun indexed(op: (Int, Any, Char) -> Any): Any = ('a'..'c').foldIndexed(0, op)
            fun receiverFunction(op: Any.(Long) -> Any): Any = (1L..3L).fold(0, op)
            fun bottom(op: Nothing): Any = (1L..3L).fold(0, op)
            fun reorder(): Any = ('a'..'c').foldIndexed(operation = { i, a, b -> a }, initial = "")
            fun safe(): Any? = (1L..3L)?.fold(0) { a, b -> a }
            fun safeIndexed(): Any? = ('a'..'c')?.foldIndexed(0) { i, a, b -> a }
            fun intWidth(): Any = (1..3).fold(0) { a, b -> a }
            fun uintWidth(): Any = (1u..3u).fold(0) { a, b -> a }
            fun ulongWidth(): Any = (1uL..3uL).fold(0) { a, b -> a }
            """)
    }

    private static let declarations = """
        package kotlin.ranges
        class LongRange {
            fun fold(initialValue: String, operation: Int): String = initialValue
        }
        class CharRange
        fun CharRange.foldIndexed(initialValue: Int, operation: String): String = operation
        """
    private static let calls = """
        fun member(r: LongRange): String = r.fold(initialValue = "ok", operation = 1)
        fun extensionCall(r: CharRange): String = r.foldIndexed(initialValue = 1, operation = "ok")
        """

    @Test
    func sourceAndProjectOverloadsRetainTheirOwnArguments() throws {
        let source = try kirContext(from: Self.declarations + "\n" + Self.calls)
        try checkOrdinaryCalls(source)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeFoldProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeFoldProject", inputs: [input], outputPath: library.path,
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
            import kotlin.ranges.foldIndexed
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkOrdinaryCalls(ctx)
        }
    }

    private func checkOrdinaryCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let fold = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "fold"].map(interner.intern)))
        let indexed = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "foldIndexed"].map(interner.intern)))
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, target) in [("member", fold), ("extensionCall", indexed)] {
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            #expect(function.body.contains {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                return symbol == target && args.count == 3
            }, "\(name)")
        }
    }
}
