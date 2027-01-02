@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeCountSliceBootstrapTests {
    @Test
    func supportedDeclarationlessCountsRetainTheirCarrier() throws {
        let ctx = try kirContext(from: """
            fun first(): List<Long> = (1L..3L).take(n = 2)
            fun second(): List<Long> = (1L..3L).drop(1)
            fun third(): List<Char> = ('a'..'c').take(2)
            fun fourth(): List<Char> = ('a'..'c').drop(n = 1)
            fun storedLong(n: Int): List<Long> { val r = 3L..1L; return r.take(n) }
            fun storedChar(n: Int): List<Char> { val r = 'a'..'c'; return r.drop(n = n) }
            fun negative(): List<Long> = (1L..3L).take(-1)
            fun oversized(): List<Char> = ('a'..'c').drop(200)
            fun bottom(n: Nothing): List<Long> = (1L..3L).take(n)
            fun longChunks(n: Int): List<List<Long>> = (1L..8L).chunked(n)
            fun charChunks(): List<List<Char>> = ('a'..'z').chunked(size = 2)
            fun steppedChunks(): List<List<Long>> = (1L..8L step 2L).chunked(2)
            fun bottomChunks(n: Nothing): List<List<Char>> = ('a'..'z').chunked(n)
            """)
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, link) in [
            ("first", "__kk_long_range_take"), ("second", "__kk_long_range_drop"),
            ("third", "__kk_char_range_take"), ("fourth", "__kk_char_range_drop"),
            ("storedLong", "__kk_long_range_take"), ("storedChar", "__kk_char_range_drop"),
            ("negative", "__kk_long_range_take"), ("oversized", "__kk_char_range_drop"),
            ("bottom", "__kk_long_range_take"),
            ("longChunks", "__kk_range_chunked"), ("charChunks", "__kk_range_chunked"),
            ("steppedChunks", "__kk_range_chunked"), ("bottomChunks", "__kk_range_chunked")
        ] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            #expect(function.body.filter {
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == link && args.count == 2 && canThrow
            }.count == 1, "\(name)")
        }
    }

    @Test(arguments: [
        "fun bad(): List<Long> = (1L..3L).take(wrong = 2)",
        "fun bad(): List<Long> = (1L..3L).drop(other = 1)",
        "fun bad(): List<Char> = ('a'..'c').take(count = 2)",
        "fun bad(): List<Char> = ('a'..'c').drop(nope = 1)",
        "fun bad(): List<Long> = (1L..3L).take(\"bad\")",
        "fun bad(): List<Long> = (1L..3L).drop(1L)",
        "fun bad(): List<Char> = ('a'..'c').take(null)",
        "fun bad(n: Int?): List<Char> = ('a'..'c').drop(n)",
        "fun bad(n: Byte): List<Long> = (1L..3L).take(n)",
        "fun bad(n: Short): List<Char> = ('a'..'c').drop(n)",
        "fun bad(): List<Long> = (1L..3L).take()",
        "fun bad(): List<Long> = (1L..3L).drop(1, 2)",
        "fun bad(xs: IntArray): List<Char> = ('a'..'c').take(*xs)",
        "fun bad(): List<Char> = ('a'..'c').drop(n = 1, n = 2)",
        "fun bad(): List<Long>? = (1L..3L)?.take(wrong = 2)",
        "fun bad(): List<Char>? = ('a'..'c')?.drop(\"bad\")",
        // Existing declarationless Int and unsigned slices must not appear
        // merely because a count conforms to the retained ABI.
        "fun bad(): List<Int> = (1..3).take(n = 2)",
        "fun bad(): List<UInt> = (1u..3u).drop(1)",
        "fun bad() = (1L..8L).chunked(other = 2)",
        "fun bad() = ('a'..'z').chunked(other = 2)",
        "fun bad(v: String) = (1L..8L).chunked(v)",
        "fun bad(v: String) = ('a'..'z').chunked(v)",
        "fun bad(v: Long) = (1L..8L).chunked(v)",
        "fun bad(v: Short) = ('a'..'z').chunked(v)",
        "fun bad(v: Int?) = (1L..8L).chunked(v)",
        "fun bad(v: IntArray) = ('a'..'z').chunked(*v)",
        "fun bad() = (1L..8L).chunked()",
        "fun bad() = ('a'..'z').chunked(2, 3)",
        "fun bad() = (1L..8L)?.chunked(other = 2)",
        "fun bad(v: Int?) = ('a'..'z')?.chunked(v)",
        "fun bad() = (1..8).chunked(2)",
        "fun bad() = (1u..8u).chunked(2)",
        "fun bad() = (1uL..8uL).chunked(2)"
    ])
    func invalidOrUnsupportedCountsAreNotAdmitted(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(source): \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024", "\(source): \(errors)")
    }

    @Test
    func validSafeSemaCountTypeRemainsNullable() throws {
        let ctx = try semaContext(from: """
            fun first(): List<Long>? = (1L..3L)?.take(n = 2)
            fun second(): List<Char>? = ('a'..'c')?.drop(1)
            fun longChunks(): List<List<Long>>? = (1L..8L)?.chunked(size = 2)
            fun charChunks(): List<List<Char>>? = ('a'..'z')?.chunked(2)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let resultTypes = ast.arena.exprs.indices.compactMap { index -> TypeID? in
            guard case .safeMemberCall = ast.arena.exprs[index] else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
        #expect(resultTypes.count == 4)
        #expect(resultTypes.allSatisfy { sema.types.nullability(of: $0) == .nullable })
    }

    private static let declarations = """
        package kotlin.ranges
        class LongRange {
            fun take(count: String): String = count
            fun chunked(count: String): String = count
        }
        class CharRange
        fun CharRange.drop(other: String): String = other
        fun CharRange.chunked(other: String): String = other
        """

    private static let calls = """
        fun member(r: LongRange): String = r.take(count = "ok")
        fun extensionCall(r: CharRange): String = r.drop(other = "ok")
        fun safeMember(r: LongRange?): String? = r?.take(count = "ok")
        fun safeExtension(r: CharRange?): String? = r?.drop(other = "ok")
        fun chunkMember(r: LongRange): String = r.chunked(count = "ok")
        fun chunkExtension(r: CharRange): String = r.chunked(other = "ok")
        fun safeChunkMember(r: LongRange?): String? = r?.chunked(count = "ok")
        fun safeChunkExtension(r: CharRange?): String? = r?.chunked(other = "ok")
        """

    @Test
    func ordinarySourceAndProjectDeclarationsOwnAlternateArguments() throws {
        let source = try kirContext(from: Self.declarations + "\n" + Self.calls)
        try checkOrdinaryCalls(source)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeCountProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeCountProject", inputs: [input], outputPath: library.path,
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
            import kotlin.ranges.drop
            import kotlin.ranges.chunked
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
        let take = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "take"].map(interner.intern)))
        let drop = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "drop"].map(interner.intern)))
        let chunkMember = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "chunked"].map(interner.intern)))
        let chunkExtension = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "chunked"].map(interner.intern)))
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, target) in [("member", take), ("extensionCall", drop),
                               ("safeMember", take), ("safeExtension", drop),
                               ("chunkMember", chunkMember), ("chunkExtension", chunkExtension),
                               ("safeChunkMember", chunkMember), ("safeChunkExtension", chunkExtension)] {
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            #expect(function.body.contains {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                return symbol == target && args.count == 2
            }, "\(name)")
        }
    }
}
