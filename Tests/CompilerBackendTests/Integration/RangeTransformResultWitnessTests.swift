@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeTransformResultWitnessTests {
    @Test
    func retainedTransformsUseCheckedCallableResultsAndExistingRuntimeCarrier() throws {
        let context = try kirContext(from: """
            fun indexed(): List<String> = (1L..3L).mapIndexed { i, v -> i.toString() + v.toString() }
            fun nullableIndexed(): List<String?> = (1L..3L).mapIndexed { i, v -> if(i == 0) null else v.toString() }
            fun notNull(): List<String> = (1L..3L).mapNotNull { v -> if(v == 2L) null else v.toString() }
            fun opaqueIndexed(f: (Int, Long) -> String?): List<String?> = (1L..3L).mapIndexed(f)
            fun opaqueNotNull(f: (Long) -> String?): List<String> = (1L..3L).mapNotNull(f)
            fun indexFactory(): (Int, Long) -> String = { i, v -> i.toString() + v.toString() }
            fun factory(): List<String> = (1L..3L).mapIndexed(indexFactory())
            fun text(v: Long): String? = if(v == 2L) null else v.toString()
            fun reference(): List<String> = (1L..3L).mapNotNull(::text)
            fun allNullIndexed(): List<Nothing?> = (1L..3L).mapIndexed { _, _ -> null }
            fun allNullNotNull(): List<Nothing> = (1L..3L).mapNotNull { _ -> null }
            fun plain(): List<String> = (1L..3L).map { v -> v.toString() }
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for (function, link, elementType, isOpaque) in [
            ("indexed", "__kk_range_mapIndexed", sema.types.stringType, false),
            ("nullableIndexed", "__kk_range_mapIndexed", sema.types.makeNullable(sema.types.stringType), false),
            ("notNull", "__kk_range_mapNotNull", sema.types.stringType, false),
            ("opaqueIndexed", "__kk_range_mapIndexed", sema.types.makeNullable(sema.types.stringType), true),
            ("opaqueNotNull", "__kk_range_mapNotNull", sema.types.stringType, true),
            ("factory", "__kk_range_mapIndexed", sema.types.stringType, true),
            ("reference", "__kk_range_mapNotNull", sema.types.stringType, false),
            ("allNullIndexed", "__kk_range_mapIndexed", sema.types.makeNullable(sema.types.nothingType), false),
            ("allNullNotNull", "__kk_range_mapNotNull", sema.types.nothingType, false),
            ("plain", "__kk_long_range_map", sema.types.stringType, false),
        ] {
            let body = try findKIRFunctionBody(named: function, in: kir, interner: context.interner)
            let calls = body.compactMap { instruction -> (args: [KIRExprID], result: KIRExprID?, canThrow: Bool)? in
                guard case let .call(_, callee, args, result, canThrow, _, _, _) = instruction,
                      context.interner.resolve(callee) == link else { return nil }
                return (args, result, canThrow)
            }
            try #require(calls.count == 1, "\(function)")
            let call = try #require(calls.first)
            #expect(call.args.count == 3 && call.canThrow, "\(function)")
            let result = try #require(call.result)
            let type = try #require(kir.arena.exprType(result))
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected List result for \(function)")
                continue
            }
            #expect(nominal.args == [.out(elementType)], "\(function)")
            let links = extractCallees(from: body, interner: context.interner)
            if isOpaque {
                #expect(links.contains("kk_function_value_fn_ptr"))
                #expect(links.contains("kk_function_value_closure_raw"))
            }
            if function == "factory" {
                #expect(links.filter { $0 == "indexFactory" }.count == 1)
            }
        }
        _ = try semaContext(from: """
            fun wrong(): List<String> = (1L..3L).mapIndexed { i,v -> if(i==0) null else v.toString() }
            """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
        _ = try semaContext(from: """
            fun safe(): List<String>? = (1L..3L)?.mapNotNull { v -> if(v==2L) null else v.toString() }
            """, includeStdlib: false)
    }

    @Test(arguments: [
        "fun bad(f:(String, Long)->String) = (1L..3L).mapIndexed(f)",
        "fun bad(f:(Int, String)->String) = (1L..3L).mapIndexed(f)",
        "fun bad(f:(Long)->String) = (1L..3L).mapIndexed(f)",
        "fun bad(f:((Int,Long)->String)?) = (1L..3L).mapIndexed(f)",
        "fun bad(f:(String)->String?) = (1L..3L).mapNotNull(f)",
        "fun bad(f:(Long,Long)->String?) = (1L..3L).mapNotNull(f)",
        "fun bad(f:((Long)->String?)?) = (1L..3L).mapNotNull(f)",
        "fun bad() = (1L..3L).mapNotNull(1)",
    ])
    func incompatibleCallableCannotEnterRangeTransformABI(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func ordinaryGenericDeclaredTransformsRemainSelectedInSourceAndProject() throws {
        let declarations = """
        package kotlin.ranges
        class LongRange {
            fun <R> mapIndexed(callback: (Int, Long) -> R): R = callback(0, 1L)
            fun <R> mapNotNull(callback: (Long) -> R): R = callback(1L)
        }
        """
        let calls = """
        fun indexed(r: LongRange): String = r.mapIndexed(callback = { i, v -> i.toString()+v.toString() })
        fun nullable(r: LongRange): String? = r.mapNotNull(callback = { v -> if(v==1L) null else v.toString() })
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let interner = context.interner
            for (name, result) in [("mapIndexed", sema.types.stringType), ("mapNotNull", sema.types.makeNullable(sema.types.stringType))] {
                let symbol = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", name].map(interner.intern)))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
                let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == symbol }
                #expect(bindings.count == 1, "\(name)")
                #expect(bindings.keys.compactMap { sema.bindings.exprType(for: $0) } == [result])
            }
        }
        try check(semaContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeTransformProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(moduleName: "RangeTransformProject", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.LongRange
            """ + "\n" + calls) { input in
            let context = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }
}
