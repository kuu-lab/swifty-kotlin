@testable import CompilerCore
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeInvocationSyntaxTests {
    @Test(arguments: [
        "(1..5).toList", "(1..5).sum", "(1..5).count", "(1..5).reversed",
        "(1L..5L).toList", "(1L..5L).sorted", "(1L..5L).sum", "(1L..5L).count",
        "(1L..5L).reversed", "(1L..5L).firstOrNull", "(1L..5L).lastOrNull",
        "('a'..'e').toList", "('a'..'e').sorted", "('a'..'e').count",
        "('a'..'e').reversed", "('a'..'e').firstOrNull", "('a'..'e').lastOrNull",
        "(1u..5u).sum", "(1..5)?.toList", "(1L..5L)?.count",
    ])
    func declarationlessRangeFunctionsRequireInvocation(expression: String) throws {
        _ = try semaContext(from: "fun probe() = \(expression)",
            expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func invocationAndRealRangePropertiesRetainTheirRuntimeCarriers() throws {
        let context = try kirContext(from: """
            fun list() = (1..5).toList()
            fun sum() = (1L..5L).sum()
            fun count() = ('a'..'e').count()
            fun sorted() = (1L..5L).sorted()
            fun reversed() = (1..5).reversed()
            fun firstNullable() = ('a'..'e').firstOrNull()
            fun lastNullable() = (1L..5L).lastOrNull()
            fun first() = (1..5).first
            fun last() = (1..5).last
            fun step() = (1..5).step
            fun start() = (1..5).start
            fun inclusive() = (1..5).endInclusive
            fun exclusive() = (1..5).endExclusive
            fun mapped() = (1L..5L).map { it + 1L }
            """, includeStdlib: false)
        let kir = try #require(context.kir)
        for (name, link) in [
            ("list", "__kk_range_toList"), ("sum", "__kk_range_sum"),
            ("count", "__kk_range_count"), ("sorted", "__kk_long_range_sorted"),
            ("reversed", "__kk_range_reversed"), ("firstNullable", "__kk_range_firstOrNull"),
            ("lastNullable", "__kk_long_range_lastOrNull"), ("first", "__kk_range_first"),
            ("last", "__kk_range_last"), ("step", "__kk_range_step"),
            ("start", "__kk_range_first"), ("inclusive", "__kk_range_last"),
            ("exclusive", "__kk_range_endExclusive"), ("mapped", "__kk_long_range_map"),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: context.interner)
            #expect(extractCallees(from: body, interner: context.interner).contains(link), "\(name)")
        }
        _ = try semaContext(from: """
            fun safeList() = (1..5)?.toList()
            fun safeFirst() = (1..5)?.first
            """, includeStdlib: false)
    }

    @Test
    func ordinaryPropertyAndSameNamedFunctionRemainSelectedInSourceAndProject() throws {
        let declarations = """
        package kotlin.ranges
        class LongRange { val toList: String get() = "ordinary" }
        class CharRange
        val CharRange.firstOrNull: String get() = "property"
        fun LongRange.toList(): Int = 17
        """
        let calls = """
        fun direct(r: LongRange): String = r.toList
        fun directCall(r: LongRange): Int = r.toList()
        fun safe(r: LongRange?): String? = r?.toList
        fun ext(r: CharRange): String = r.firstOrNull
        fun extSafe(r: CharRange?): String? = r?.firstOrNull
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let interner = context.interner
            let property = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "toList"].map(interner.intern)))
            let extensionProperty = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "ranges", "firstOrNull"].map(interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .property
            })
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.isSourceBackedSymbol(extensionProperty))
            let expectedTypes = Set([sema.types.stringType, sema.types.makeNullable(sema.types.stringType)])
            let reads = sema.bindings.identifierSymbols.filter { $0.value == property }
            #expect(reads.count == 2, "member property")
            #expect(Set(reads.keys.compactMap { sema.bindings.exprType(for: $0) }) == expectedTypes)
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: extensionProperty))
            let extensionReads = sema.bindings.extensionPropertyGetterCalls.filter { $0.value.chosenCallee == getter }
            #expect(extensionReads.count == 2, "extension property getter")
            #expect(Set(extensionReads.keys.compactMap { sema.bindings.exprType(for: $0) }) == expectedTypes)
            let function = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "ranges", "toList"].map(interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .function
            })
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == function }.count == 1)
        }
        try check(semaContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeSyntaxProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(moduleName: "RangeSyntaxProject", inputs: [input],
                outputPath: library.path, emit: .library, target: defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.toList
            import kotlin.ranges.firstOrNull
            """ + "\n" + calls) { input in
            let context = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }
}
