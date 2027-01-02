@testable import CompilerCore
import JVMFrontend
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


@Suite
struct CanonicalProgressionResultOwnershipTests {
    @Test(arguments: ["bare", "foreignSource", "foreignArtifact", "factorySource", "factoryArtifact",
                      "canonicalSource", "canonicalArtifact"])
    func declarationlessStepDoesNotInventNominalOwner(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let foreign = mode.hasPrefix("foreign")
        let factory = mode.hasPrefix("factory")
        let canonical = mode.hasPrefix("canonical")
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RangeOwners.kklib")
        let provider: String?
        if foreign {
            provider = "package foreign; class IntRange"
        } else if factory {
            provider = """
            package kotlin.ranges
            fun IntProgression(): String = "factory"
            fun LongProgression(): String = "wide factory"
            """
        } else if canonical {
            provider = """
            package kotlin.ranges
            class IntProgression
            class IntRange
            infix fun IntRange.step(step: Int): IntProgression = IntProgression()
            """
        } else {
            provider = nil
        }
        let providerPath = "/virtual/range-owner.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "RangeOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let declaration = try #require(provider)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declaration.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        func context(_ source: String) -> CompilationContext {
            let path = "/virtual/range-consumer.kt"
            let inputs = provider != nil && !imported ? [providerPath, path] : [path]
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: inputs,
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            if let provider, !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let source: String
        if canonical {
            source = """
            package client
            import kotlin.ranges.IntRange
            import kotlin.ranges.IntProgression
            import kotlin.ranges.step
            fun declared(r: IntRange): IntProgression = r.step(2)
            fun safe(r: IntRange?): IntProgression? = r?.step(2)
            fun direct() = (1..3).step(2)
            fun infix() = (1..3) step 2
            """
        } else {
            source = """
            package client
            fun direct() = (1..3).step(2)
            fun wide() = (1L..3L).step(2L)
            fun char() = ('a'..'c').step(2)
            fun infix() = (1..3) step 2
            fun descending() = 3 downTo 1
            fun wideDescending() = 3L downTo 1L
            """ + (factory ? "\nfun ordinary(): String = kotlin.ranges.IntProgression()\nfun ordinaryWide(): String = kotlin.ranges.LongProgression()" : "")
        }
        let ctx = context(source)
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let canonicalID = sema.symbols.lookupNominal(fqName: names.kotlinRangesPackage + [names.intProgression])
        var calls = 0
        var descendingCalls = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let name: InternedString
            switch expr {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                name = callee
            case .binary(op: .step, lhs: _, rhs: _, range: _):
                name = names.step
            case .binary(op: .downTo, lhs: _, rhs: _, range: _):
                let id = ExprID(rawValue: Int32(index))
                let range = try #require(ast.arena.exprRange(id))
                let sourceText = String(ctx.sourceManager.slice(range))
                #expect(sema.bindings.exprType(for: id) == (sourceText.contains("3L") ? sema.types.longType : sema.types.intType))
                descendingCalls += 1
                continue
            default:
                continue
            }
            guard name == names.step else { continue }
            let id = ExprID(rawValue: Int32(index))
            let range = try #require(ast.arena.exprRange(id))
            let sourceText = String(ctx.sourceManager.slice(range))
            let type = try #require(sema.bindings.exprType(for: id))
            if canonical {
                let owner = try #require(canonicalID)
                #expect(sema.symbols.symbol(owner)?.kind == .class)
                let expected = sema.types.make(.classType(ClassType(classSymbol: owner, args: [],
                    nullability: sourceText.contains("?.") ? .nullable : .nonNull)))
                #expect(type == expected)
                let binding = try #require(sema.bindings.callBinding(for: id))
                let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(selected.fqName == names.kotlinRangesPackage + [names.step])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            } else {
                #expect(type == (sourceText.contains("1L..3L") ? sema.types.longType : sema.types.intType))
            }
            calls += 1
        }
        #expect(calls == 4)
        #expect(descendingCalls == (canonical ? 0 : 2))
        if factory {
            let symbol = try #require(canonicalID)
            #expect(sema.symbols.symbol(symbol)?.kind == .function)
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == symbol }.count == 1)
            let wide = try #require(sema.symbols.lookupNominal(fqName: names.kotlinRangesPackage + [names.longProgression]))
            #expect(sema.symbols.symbol(wide)?.kind == .function)
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == wide }.count == 1)
        }
        if foreign {
            let wrong = context("package client; fun wrong(): foreign.IntRange = (1..3).step(2)")
            try CompilerTestSupport.runSema(wrong)
            #expect(wrong.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0469"])
        }
    }

    @Test(arguments: ["bare", "factorySource", "factoryArtifact", "classSource", "classArtifact"])
    func factoryOnlyRangeNameDoesNotPreventOrdinaryBootstrapLookup(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let factory = mode.hasPrefix("factory")
        let bare = mode == "bare"
        let usesBootstrap = factory || bare
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RangeLookupOwners.kklib")
        let providerPath = "/virtual/range-lookup-owner.kt"
        let provider: String? = bare ? nil : factory ? """
            package kotlin.ranges
            fun IntRange(): String = "factory"
            """ : "package kotlin.ranges; class IntRange"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "RangeLookupOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(try #require(provider).utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/range-lookup-consumer.kt"
        let source = """
            package client
            fun dotted() = (1..3).step(2)
            fun infix() = (1..3) step 2
            fun list() = (1..3).toList()
            """ + (factory ? "\nfun ordinary(): String = kotlin.ranges.IntRange()" : "")
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: provider == nil || imported ? [path] : [providerPath, path],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        if let provider, !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let range = sema.symbols.lookupNominal(fqName: names.kotlinRangesPackage + [names.intRange])
        if bare {
            #expect(range == nil)
        } else {
            let owner = try #require(range)
            #expect(sema.symbols.symbol(owner)?.kind == (factory ? .function : .class))
        }
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == (usesBootstrap ? [] : ["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024"]))
        if factory {
            let owner = try #require(range)
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == owner }.count == 1)
        }
        let listSymbol = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("kotlin"),
            ctx.interner.intern("collections"), names.list]))
        var calls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let isList: Bool
            switch expression {
            case let .memberCall(_, name, _, _, _) where name == names.toList:
                isList = true
            case let .memberCall(_, name, _, _, _) where name == names.step:
                isList = false
            case .binary(op: .step, lhs: _, rhs: _, range: _):
                isList = false
            default:
                continue
            }
            let id = ExprID(rawValue: Int32(index))
            let type = try #require(sema.bindings.exprType(for: id))
            if usesBootstrap, isList {
                guard case let .classType(nominal) = sema.types.kind(of: type) else {
                    Issue.record("Expected retained List<Int> result")
                    continue
                }
                #expect(nominal.classSymbol == listSymbol)
                // The existing declarationless List result carries its element covariantly.
                #expect(nominal.args == [.out(sema.types.intType)])
            } else {
                #expect(type == (usesBootstrap ? sema.types.intType : sema.types.errorType))
            }
            #expect(sema.bindings.callBinding(for: id) == nil)
            calls += 1
        }
        #expect(calls == 3)
    }

}
