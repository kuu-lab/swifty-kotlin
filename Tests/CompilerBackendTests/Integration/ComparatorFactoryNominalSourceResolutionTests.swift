import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ComparatorFactoryNominalSourceResolutionTests {
    @Test(arguments: ["source", "factoryFirst", "nominalFirst"])
    func comparatorResultsUseTheInterfaceNotTheFactory(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        func write(_ name: String, _ source: String) throws -> String {
            let path = directory.appendingPathComponent(name)
            try source.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }

        func context(
            _ inputs: [String], emit: EmitMode = .kirDump,
            output: String = "/unused", search: [String] = []
        ) throws -> CompilationContext {
            let ctx = CompilationContext(
                options: CompilerOptions(moduleName: emit == .library ? "Provider" : "Consumer",
                    inputs: inputs, outputPath: output, emit: emit, searchPaths: search,
                    target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            for phase: CompilerPhase in [LoadSourcesPhase(), LexPhase(), ParsePhase(), BuildASTPhase(), SemaPhase()] {
                try phase.run(ctx)
            }
            return ctx
        }

        func produce(_ inputs: [String], output: String) throws {
            let producer = try context(inputs, emit: .library, output: output)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try BuildKIRPhase().run(producer)
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try #require(FileManager.default.fileExists(atPath: output + "/manifest.json"))
        }
        let factory = try write("Factory.kt", """
            package kotlin
            fun Comparator(token: String): String = "factory:" + token
            """)
        let nominal = try write("Nominal.kt", """
            package kotlin
            fun interface Comparator<in T> {
                fun compare(a: T, b: T): Int
            }
            """)
        let comparisons = try write("Comparisons.kt", """
            package kotlin.comparisons
            public fun <T> compareBy(selector: (T) -> Comparable<*>?): Comparator<T> = null!!
            public fun <T> compareBy(selector1: (T) -> Comparable<*>?, selector2: (T) -> Comparable<*>?): Comparator<T> = null!!
            public fun <T> compareBy(selector1: (T) -> Comparable<*>?, selector2: (T) -> Comparable<*>?, selector3: (T) -> Comparable<*>?): Comparator<T> = null!!
            public fun <T> compareBy(vararg selectors: (T) -> Comparable<*>?): Comparator<T> = null!!
            public fun <T, K> compareBy(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> = null!!
            public fun <T> compareByDescending(selector: (T) -> Comparable<*>?): Comparator<T> = null!!
            public fun <T, K> compareByDescending(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> = null!!
            public fun <T : Comparable<T>> naturalOrder(): Comparator<T> = null!!
            public fun <T : Comparable<T>> reverseOrder(): Comparator<T> = null!!
            public fun <T, K> compareValuesBy(a: T, b: T, comparator: Comparator<in K>, selector: (T) -> K): Int = 0
            """)
        let consumer = try write("Consumer.kt", """
            import kotlin.comparisons.*
            fun single(): Comparator<Int> = compareBy<Int>{ it }
            fun multiple(): Comparator<Int> = compareBy<Int>({ it }, { -it })
            fun triple(): Comparator<Int> = compareBy<Int>({ it }, { -it }, { it + 1 })
            fun packed(): Comparator<Int> = compareBy<Int>({ it }, { -it }, { it + 1 }, { it - 1 })
            fun keyed(c: Comparator<Int>): Comparator<Int> = compareBy<Int,Int>(c) { it + 1 }
            fun descending(): Comparator<Int> = compareByDescending<Int>{ it }
            fun natural(): Comparator<Int> = naturalOrder<Int>()
            fun reverse(): Comparator<Int> = reverseOrder<Int>()
            fun values(c: Comparator<Int>): Int = compareValuesBy(1, 2, c) { it }
            fun ordinary(): String = kotlin.Comparator("token")
            """)
        let wrongResult = try write("WrongResult.kt", """
            fun wrongResult(): Comparator<Int> = kotlin.Comparator("wrong")
            """)

        let providers = [factory, nominal, comparisons]
        let search: [String]
        if mode == "source" {
            search = []
        } else {
            let factoryArtifact = directory.appendingPathComponent("Factory.kklib").path
            let comparatorArtifact = directory.appendingPathComponent("Comparators.kklib").path
            try produce([factory], output: factoryArtifact)
            try produce([nominal, comparisons], output: comparatorArtifact)
            search = mode == "factoryFirst" ? [factoryArtifact, comparatorArtifact] : [comparatorArtifact, factoryArtifact]
        }
        let ctx = try context(search.isEmpty ? providers + [consumer] : [consumer], search: search)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fqName = ["kotlin", "Comparator"].map(ctx.interner.intern)
        let rows = sema.symbols.lookupAll(fqName: fqName)
        let owner = try #require(rows.first { sema.symbols.symbol($0)?.kind == .interface })
        let factoryOwner = try #require(rows.first { sema.symbols.symbol($0)?.kind == .function })
        #expect(rows.first == (mode == "factoryFirst" ? factoryOwner : owner))
        #expect(sema.symbols.functionSignature(for: factoryOwner)?.returnType == sema.types.stringType)

        let expressions = ast.arena.exprs.indices.compactMap { index -> (ExprID, String, Int)? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == consumer else {
                return nil
            }
            switch ast.arena.expr(id) {
            case let .call(callee, _, _, _)?:
                guard case let .nameRef(name, _)? = ast.arena.expr(callee) else { return nil }
                return (id, ctx.interner.resolve(name), range.start.offset)
            case let .memberCall(_, name, _, _, _)?:
                return (id, ctx.interner.resolve(name), range.start.offset)
            default:
                return nil
            }
        }.filter { ["compareBy", "compareByDescending", "naturalOrder", "reverseOrder", "compareValuesBy", "Comparator"].contains($0.1) }
            .sorted { $0.2 < $1.2 }
        let expectedNames = ["compareBy", "compareBy", "compareBy", "compareBy", "compareBy",
                             "compareByDescending", "naturalOrder", "reverseOrder", "compareValuesBy", "Comparator"]
        let expectedMaps: [[Int: Int]] = [[0: 0], [0: 0, 1: 1], [0: 0, 1: 1, 2: 2],
            [0: 0, 1: 0, 2: 0, 3: 0], [0: 0, 1: 1], [0: 0], [:], [:],
            [0: 0, 1: 1, 2: 2, 3: 3], [0: 0]]
        try #require(expressions.map { $0.1 } == expectedNames)
        let expectedResult = sema.types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(sema.types.intType)], nullability: .nonNull
        )))
        for (index, expression) in expressions.enumerated() {
            let (id, name, _) = expression
            let type = sema.bindings.exprType(for: id)
            if name == "Comparator" {
                #expect(type == sema.types.stringType)
            } else if name == "compareValuesBy" {
                #expect(type == sema.types.intType)
            } else {
                #expect(type == expectedResult)
            }
            guard let binding = sema.bindings.callBinding(for: id),
                  let selected = sema.symbols.symbol(binding.chosenCallee) else {
                Issue.record("Expected selected declaration for \(name) at row \(index)")
                continue
            }
            let expectedPath = name == "Comparator" ? ["kotlin", "Comparator"] : ["kotlin", "comparisons", name]
            #expect(selected.fqName.map(ctx.interner.resolve) == expectedPath)
            #expect(binding.parameterMapping == expectedMaps[index])
            #expect(sema.bindings.callableTarget(for: id) == .symbol(binding.chosenCallee))
            if name == "Comparator" { #expect(binding.chosenCallee == factoryOwner) }
        }
        let negative = try context(search.isEmpty ? providers + [wrongResult] : [wrongResult], search: search)
        let errors = negative.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.count == 1)
        #expect(errors.first?.code == "KSWIFTK-SEMA-0469")
        #expect(errors.first?.primaryRange?.start.offset == 0)
        #expect(errors.first?.primaryRange?.end.offset == 63)

        let badKeys = try write("BadKeys.kt", """
            import kotlin.comparisons.*
            fun wrongKey(): Comparator<Int> = compareBy<Int, Int>(kotlin.Comparator("wrong")) { it }
            fun descending(): Comparator<Int> = compareByDescending<Int, Int>(kotlin.Comparator("bad")) { it }
            fun scalar(): Comparator<Int> = compareBy<Int, Int>(2) { it }
            fun absent(): Comparator<Int> = compareBy<Int, Int>(null) { it }
            fun narrow(c: Comparator<Int>): Comparator<Int> = compareBy<Int, Any>(c) { it }
            fun nullable(c: Comparator<Int>?): Comparator<Int> = compareBy<Int, Int>(c) { it }
            fun label(c: Comparator<Int>): Comparator<Int> = compareBy<Int, Int>(other = c) { it }
            fun inferred(): Comparator<Int> = compareBy(kotlin.Comparator("wrong")) { it }
            """)
        let rejected = try context(search.isEmpty ? providers + [badKeys] : [badKeys], search: search)
        let rejectedSema = try #require(rejected.sema)
        let badCalls = try comparisonCalls(in: rejected, path: badKeys)
        try #require(badCalls.count == 8)
        #expect(rejected.errorDiagnostics.count == badCalls.count, "\(rejected.errorDiagnostics)")
        for (index, call) in badCalls.enumerated() {
            let range = try #require(rejected.ast?.arena.exprRange(call))
            let code = switch index {
            case 4: "KSWIFTK-TYPE-0001"
            case 6: "KSWIFTK-SEMA-0002"
            default: "KSWIFTK-SEMA-0473"
            }
            #expect(rejected.errorDiagnostics.contains { $0.code == code && $0.primaryRange == range }, "\(mode) \(index)")
            #expect(rejectedSema.bindings.callBinding(for: call) == nil)
            #expect(rejectedSema.bindings.callableTarget(for: call) == nil)
            #expect(rejectedSema.bindings.exprType(for: call) == rejectedSema.types.errorType)
        }

        let keys = try write("Keys.kt", """
            import kotlin.comparisons.*
            class Rank : Comparator<Int> { override fun compare(a: Int, b: Int): Int = a - b }
            fun <T> supply(): Comparator<T> = null!!
            fun child(c: Rank): Comparator<Int> = compareBy<Int, Int>(c) { it }
            fun broad(c: Comparator<Any>): Comparator<Int> = compareBy<Int, Int>(c) { it }
            fun projected(c: Comparator<in Int>): Comparator<Int> = compareBy<Int, Int>(c) { it }
            fun generic(): Comparator<Int> = compareBy<Int, Int>(supply()) { it }
            fun inferred(c: Comparator<Int>): Comparator<Int> = compareBy(c) { it }
            fun descending(c: Comparator<Int>): Comparator<Int> = compareByDescending(c) { it }
            fun sam(): Comparator<Int> = compareBy<Int, Int>({ a, b -> a - b }) { it }
            fun reverse(c: Comparator<Int>): Comparator<Int> = compareBy<Int, Int>(selector = { it }, comparator = c)
            fun nullableKey(c: Comparator<Int?>): Comparator<Int?> = compareBy<Int?, Int?>(c) { it }
            fun descendingSAM(): Comparator<Int> = compareByDescending<Int, Int>({ a, b -> a - b }) { it }
            """)
        let accepted = try context(search.isEmpty ? providers + [keys] : [keys], search: search)
        try #require(accepted.errorDiagnostics.isEmpty, "\(accepted.errorDiagnostics)")
        let keySema = try #require(accepted.sema)
        let calls = try comparisonCalls(in: accepted, path: keys)
        try #require(calls.count == 10)
        for (index, call) in calls.enumerated() {
            let binding = try #require(keySema.bindings.callBinding(for: call))
            let selected = try #require(keySema.symbols.symbol(binding.chosenCallee))
            let name = index == 5 || index == 9 ? "compareByDescending" : "compareBy"
            #expect(selected.fqName.map(accepted.interner.resolve) == ["kotlin", "comparisons", name])
            #expect(selected.flags.contains(.importedLibrary) == !search.isEmpty)
            #expect(binding.parameterMapping == (index == 7 ? [0: 1, 1: 0] : [0: 0, 1: 1]))
            let t = index == 8 ? keySema.types.makeNullable(keySema.types.intType) : keySema.types.intType
            #expect(binding.substitutedTypeArguments == [t, t], "\(mode) \(index)")
            #expect(keySema.bindings.callableTarget(for: call) == .symbol(binding.chosenCallee))
        }

        for (name, declaration) in [
            ("badArity", "fun test(): Comparator<Int> = compareBy<Int, Int>({ it }, { it })"),
            ("badLambda", "fun test(): Comparator<Int> = compareBy<Int>({ a, b -> a - b }, { it })"),
        ] {
            let invalid = try write(name + ".kt", "import kotlin.comparisons.*\n" + declaration)
            let failed = try context(search.isEmpty ? providers + [invalid] : [invalid], search: search)
            let failedSema = try #require(failed.sema)
            let calls = try comparisonCalls(in: failed, path: invalid)
            try #require(calls.count == 1)
            let call = try #require(calls.first)
            let range = try #require(failed.ast?.arena.exprRange(call))
            #expect(failed.errorDiagnostics.contains { diagnostic in
                guard let primary = diagnostic.primaryRange else { return false }
                return primary.start.file == range.start.file &&
                    primary.start.offset >= range.start.offset && primary.end.offset <= range.end.offset
            }, "\(mode) \(name): \(failed.errorDiagnostics)")
            #expect(failedSema.bindings.callBinding(for: call) == nil)
            #expect(failedSema.bindings.callableTarget(for: call) == nil)
            #expect(failedSema.bindings.exprType(for: call) == failedSema.types.errorType)
        }

        let local = try write("Local.kt", """
            package sample
            import kotlin.comparisons.*
            fun <T, K> compareBy(key: String, selector: (T) -> K): String = key
            fun lexical(): String = compareBy<Int, Int>("local") { it }
            """)
        let lexical = try context(search.isEmpty ? providers + [local] : [local], search: search)
        try #require(lexical.errorDiagnostics.isEmpty, "\(lexical.errorDiagnostics)")
        let localCall = try #require(comparisonCalls(in: lexical, path: local).first)
        let localSema = try #require(lexical.sema)
        let lexicalBinding = try #require(localSema.bindings.callBinding(for: localCall))
        #expect(localSema.symbols.symbol(lexicalBinding.chosenCallee)?.fqName.map(lexical.interner.resolve) == ["sample", "compareBy"])
        #expect(localSema.bindings.exprType(for: localCall) == localSema.types.stringType)

        // The context selection is ordinary receiverless overload logic,
        // not a comparator-name rule. Positional, reversed labels and an
        // unrelated one-type-argument structural function overload all bind
        // through the same resolver.
        let ordinary = try write("OrdinarySAM.kt", """
            package sample
            fun interface Reducer<K> { fun reduce(a: K, b: K): K }
            fun <T> route(first: (T) -> T, second: (T) -> T): Int = 1
            fun <T, K> route(reducer: Reducer<K>, selector: (T) -> K): Int = 2
            fun positional(): Int = route<Int, Int>({ a, b -> a - b }) { it }
            fun reversed(): Int = route<Int, Int>(selector = { it }, reducer = { a, b -> a - b })
            fun ordinary(): Int = route<Int>({ it }, { it })
            """)
        let ordinaryContext = try context(search.isEmpty ? providers + [ordinary] : [ordinary], search: search)
        try #require(ordinaryContext.errorDiagnostics.isEmpty, "\(ordinaryContext.errorDiagnostics)")
        let ordinarySema = try #require(ordinaryContext.sema)
        let ordinaryAST = try #require(ordinaryContext.ast)
        let ordinaryCalls = allExprIDs(in: ordinaryAST, path: ordinary, ctx: ordinaryContext) { _, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ordinaryAST.arena.expr(callee) else { return false }
            return ordinaryContext.interner.resolve(name) == "route"
        }.sorted {
            (ordinaryAST.arena.exprRange($0)?.start.offset ?? -1) < (ordinaryAST.arena.exprRange($1)?.start.offset ?? -1)
        }
        try #require(ordinaryCalls.count == 3)
        for (index, call) in ordinaryCalls.enumerated() {
            let binding = try #require(ordinarySema.bindings.callBinding(for: call))
            let selected = try #require(ordinarySema.symbols.symbol(binding.chosenCallee))
            #expect(selected.fqName.map(ordinaryContext.interner.resolve) == ["sample", "route"])
            #expect(binding.parameterMapping == (index == 1 ? [0: 1, 1: 0] : [0: 0, 1: 1]))
            #expect(binding.substitutedTypeArguments == (index == 2
                ? [ordinarySema.types.intType] : [ordinarySema.types.intType, ordinarySema.types.intType]))
            #expect(ordinarySema.bindings.callableTarget(for: call) == .symbol(binding.chosenCallee))
            #expect(ordinarySema.bindings.exprType(for: call) == ordinarySema.types.intType)
        }
    }

    private func comparisonCalls(in ctx: CompilationContext, path: String) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
            return ["compareBy", "compareByDescending"].contains(ctx.interner.resolve(name))
        }.sorted {
            (ast.arena.exprRange($0)?.start.offset ?? -1) < (ast.arena.exprRange($1)?.start.offset ?? -1)
        }
    }
}

@Suite(.serialized)
struct ExplicitSAMMappedLambdaContextTests {
    @Test(arguments: [false, true])
    func onlyMappedSAMLambdaUsesUniqueExplicitContext(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("OrdinarySAM.kklib")
        let provider = "/virtual/ordinary-sam-provider.kt"
        let consumer = "/virtual/ordinary-sam-consumer.kt"
        let source = """
        package sample
        fun interface Reducer<K> { fun reduce(a:K,b:K):K }
        fun <T> route(first:(T)->T, second:(T)->T):Int = 1
        fun <T,K> route(reducer:Reducer<K>, selector:(T)->K):Int = 2
        """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [provider], moduleName: "OrdinarySAM", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: provider, contents: Data(source.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        let ctx = CompilerTestSupport.makeCompilationContext(
            inputs: imported ? [consumer] : [provider, consumer],
            searchPaths: imported ? [library.path] : [], includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        if !imported { _ = ctx.sourceManager.addFile(path: provider, contents: Data(source.utf8)) }
        _ = ctx.sourceManager.addFile(path: consumer, contents: Data("""
            package client
            import sample.*
            fun positional():Int = route<Int,Int>({ a,b -> a-b }) { it }
            fun reversed():Int = route<Int,Int>(selector={it},reducer={ a,b -> a-b })
            fun ordinary():Int = route<Int>({it},{it})
            fun fixed(r:Reducer<Int>):Int = route<Int,Int>(r) { it }
            """.utf8))
        try CompilerTestSupport.runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, [CallArgument])? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == consumer,
                  case let .call(callee, _, args, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "route" else { return nil }
            return (id, args)
        }.sorted { ast.arena.exprRange($0.0)!.start.offset < ast.arena.exprRange($1.0)!.start.offset }
        #expect(calls.count == 4)
        for (index, row) in calls.enumerated() {
            let binding = sema.bindings.callBinding(for: row.0)
            #expect(binding != nil)
            guard let binding else { continue }
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(selected.fqName.map(ctx.interner.resolve) == ["sample", "route"])
            #expect(selected.flags.contains(.importedLibrary) == imported)
            #expect(binding.parameterMapping == (index == 1 ? [0: 1, 1: 0] : [0: 0, 1: 1]))
            #expect(binding.substitutedTypeArguments == (index == 2
                ? [sema.types.intType] : [sema.types.intType, sema.types.intType]))
            #expect(sema.bindings.callableTarget(for: row.0) == .symbol(binding.chosenCallee))
            #expect(sema.bindings.exprType(for: row.0) == sema.types.intType)
            for (argIndex, argument) in row.1.enumerated() {
                let isSAM = index < 2 && argIndex == (index == 1 ? 1 : 0)
                #expect(sema.bindings.isSamConversion(argument.expr) == isSAM)
                if isSAM {
                    let type = try #require(sema.bindings.samUnderlyingFunctionType(for: argument.expr))
                    guard case let .functionType(function) = sema.types.kind(of: type) else {
                        Issue.record("Expected ordinary SAM function witness"); continue
                    }
                    #expect(function.params == [sema.types.intType, sema.types.intType])
                    #expect(function.returnType == sema.types.intType)
                }
            }
        }
    }
}
