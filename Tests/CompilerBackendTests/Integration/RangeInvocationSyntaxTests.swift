@testable import CompilerCore
import JVMFrontend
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
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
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


@Suite
struct FloatingRangeInterfaceOwnershipTests {
    @Test(arguments: ["bare", "factorySource", "factoryArtifact", "canonicalSource", "canonicalArtifact"])
    func floatingRangeLookupRequiresAnActualInterface(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let factory = mode.hasPrefix("factory")
        let canonical = mode.hasPrefix("canonical")
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("FloatingRangeOwners.kklib")
        let providerPath = "/virtual/floating-range-owner.kt"
        let factories = """
            package kotlin.ranges
            fun ClosedFloatingPointRange(): String = "closed"
            fun OpenEndRange(): String = "open"
            """
        let provider = canonical ? factories + """

            interface ClosedFloatingPointRange<T> { operator fun contains(value: T): Boolean }
            interface OpenEndRange<T> { operator fun contains(value: T): Boolean }
            """ : (factory ? factories : nil)
        if imported {
            let declaration = try #require(provider)
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "FloatingRangeOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declaration.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/floating-range-consumer.kt"
        let directives = canonical ? """
            package client
            import kotlin.ranges.ClosedFloatingPointRange
            import kotlin.ranges.OpenEndRange
            """ : "package client"
        let literalCalls = """

            fun closed(): Boolean = (1.0..3.0).contains(2.0)
            fun open(): Boolean = (1.0..<3.0).contains(2.0)
            fun inClosed(): Boolean = 2.0 in (1.0..3.0)
            fun inOpen(): Boolean = 2.0 in (1.0..<3.0)
            """
        let ordinaryCalls = """

            fun ordinary(): String = kotlin.ranges.ClosedFloatingPointRange()
            fun ordinaryOpen(): String = kotlin.ranges.OpenEndRange()
            """
        let declaredCalls = """

            fun direct(r: ClosedFloatingPointRange<Double>): Boolean = r.contains(2.0)
            fun safe(r: ClosedFloatingPointRange<Double>?): Boolean? = r?.contains(2.0)
            fun directOpen(r: OpenEndRange<Double>): Boolean = r.contains(2.0)
            fun safeOpen(r: OpenEndRange<Double>?): Boolean? = r?.contains(2.0)
            """
        let source = directives + literalCalls + ((factory || canonical) ? ordinaryCalls : "")
            + (canonical ? declaredCalls : "")
        let inputs = provider != nil && !imported ? [providerPath, path] : [path]
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: inputs,
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        if let provider, !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let names = KnownCompilerNames(interner: interner)
        let driver = TypeCheckDriver(ast: ast, sema: sema, compilationContext: ctx,
            sourceManager: ctx.sourceManager, solver: ConstraintSolver(), resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(), interner: interner, diagnostics: ctx.diagnostics)
        let fqs = [names.kotlinRangesClosedFloatingPointRangeFQName, names.kotlinRangesOpenEndRangeFQName]
        if factory || canonical {
            for fq in fqs {
                let callable = try #require(sema.symbols.lookupAll(fqName: fq).first {
                    sema.symbols.symbol($0)?.kind == .function
                })
                #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == callable }.count == 1)
            }
        }
        var literalCount = 0
        var membershipCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            if sema.bindings.isFloatingPointRangeExpr(id) {
                let lookup = driver.callChecker.floatingPointRangeArgumentType(id,
                    ast: ast, sema: sema, interner: interner)
                if canonical {
                    let fq = fqs[sema.bindings.isOpenFloatingPointRangeExpr(id) ? 1 : 0]
                    let owner = try #require(sema.symbols.lookupNominal(fqName: fq))
                    #expect(sema.symbols.symbol(owner)?.kind == .interface)
                    let expected = sema.types.make(.classType(ClassType(classSymbol: owner,
                        args: [.invariant(sema.types.doubleType)], nullability: .nonNull)))
                    #expect(lookup == expected)
                } else {
                    #expect(lookup == nil)
                }
                literalCount += 1
            }
            let safe: Bool
            switch expr {
            case let .memberCall(_, name, _, _, _) where name == names.contains: safe = false
            case let .safeMemberCall(_, name, _, _, _) where name == names.contains: safe = true
            case .inExpr: safe = false
            default: continue
            }
            #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(sema.types.booleanType) : sema.types.booleanType))
            if canonical {
                let selected = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(selected.chosenCallee))
                #expect(fqs.contains(Array(symbol.fqName.dropLast())))
                #expect(sema.symbols.isSourceBackedSymbol(selected.chosenCallee))
            }
            membershipCount += 1
        }
        #expect(literalCount == 4)
        #expect(membershipCount == (canonical ? 8 : 4))
    }
}
