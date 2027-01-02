@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeMapArgumentShapeTests {
    @Test(arguments: [
        "fun bad() = (1L..8L).map(action = { n -> n })",
        "fun bad() = ('a'..'z').map(other = { n -> n })",
        "fun bad() = (1..8).map(operation = { n -> n })",
        "fun mapper(n: Long): Long = n; fun bad() = (1L..8L).map(callback = ::mapper)",
        "fun bad() = ('a'..'z')?.map(other = { n -> n })",
        "fun bad(fs: Array<(Long) -> Long>) = (1L..8L).map(*fs)",
        "fun bad() = (1L..8L).map()",
        "fun bad() = ('a'..'z').map(transform = { it }, transform = { it })",
        "fun bad() = (1u..8u).map(transform = { it })",
        "fun bad() = (1uL..8uL).map(transform = { it })",
    ])
    func wrongLabelsSpreadAndUnsupportedShapesRequireDeclarations(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(source): \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024", "\(source): \(errors)")
    }

    @Test
    func namedAndTrailingTransformsKeepExistingCallableCarrier() throws {
        let ctx = try kirContext(from: """
            fun longNamed(): List<Long> = (1L..8L).map(transform = { n -> n })
            fun charNamed(): List<Char> = ('a'..'z').map(transform = { n -> n })
            fun intNamed(): List<Int> = (1..8).map(transform = { n -> n })
            fun mapper(n: Long): Long = n
            fun referenceNamed(): List<Long> = (1L..8L).map(transform = ::mapper)
            fun trailing(): List<Int> = (1..8).map { n -> n }
            """, includeStdlib: false)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for (name, link) in [
            ("longNamed", "__kk_long_range_map"),
            ("charNamed", "__kk_range_map"), ("intNamed", "__kk_range_map"),
            ("referenceNamed", "__kk_long_range_map"), ("trailing", "__kk_range_map"),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            #expect(body.filter {
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == link && args.count == 3 && canThrow
            }.count == 1, "\(name)")
        }
        // The broader bare safe-call ABI migration is independent. Keep its
        // existing valid nullable Sema result, not an unsupported KIR claim.
        let safe = try semaContext(from: """
            fun safe(): List<Char>? = ('a'..'z')?.map(transform = { n -> n })
            """, includeStdlib: false)
        let ast = try #require(safe.ast)
        let sema = try #require(safe.sema)
        let calls = ast.arena.exprs.indices.compactMap { index -> TypeID? in
            guard case .safeMemberCall = ast.arena.exprs[index] else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy { sema.types.nullability(of: $0) == .nullable })
    }

    @Test
    func sourceAndArtifactAlternateLabelsRemainOrdinary() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun map(marker: String): String = marker }
            class CharRange
            fun CharRange.map(other: (Char) -> String): String = other('a')
            """
        let calls = """
            fun member(r: LongRange): String = r.map(marker = "ok")
            fun extensionCall(r: CharRange): String = r.map(other = { "ok" })
            fun safeMember(r: LongRange?): String? = r?.map(marker = "ok")
            fun safeExtension(r: CharRange?): String? = r?.map(other = { "ok" })
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "map"].map(ctx.interner.intern)))
            let ext = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "map"].map(ctx.interner.intern)))
            let ast = try #require(ctx.ast)
            let map = ctx.interner.intern("map")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard name == map else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 4)
            #expect(selected.filter { $0 == member }.count == 2)
            #expect(selected.filter { $0 == ext }.count == 2)
            #expect(sema.symbols.isSourceBackedSymbol(member) && sema.symbols.isSourceBackedSymbol(ext))
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeMapProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeMapProject", inputs: [input], outputPath: library.path,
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
            import kotlin.ranges.map
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
