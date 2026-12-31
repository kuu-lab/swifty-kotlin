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
    }
}
