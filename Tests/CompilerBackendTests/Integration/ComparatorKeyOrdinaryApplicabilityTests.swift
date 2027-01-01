import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

// Ordinary comparator overload applicability across authored source and fresh artifacts.
@Suite(.serialized)
struct ComparatorKeyOrdinaryApplicabilityTests {
    @Test(arguments: ["source", "factoryFirst", "nominalFirst"])
    func comparatorKeyMatrix(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func write(_ name: String, _ source: String) throws -> String {
            let path = directory.appendingPathComponent(name)
            try source.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }
        func context(_ inputs: [String], emit: EmitMode = .kirDump,
                     output: String = "/unused", search: [String] = []) throws -> CompilationContext {
            let ctx = CompilationContext(options: CompilerOptions(moduleName: emit == .library ? "Provider" : "Consumer",
                inputs: inputs, outputPath: output, emit: emit, searchPaths: search, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            for phase: CompilerPhase in [LoadSourcesPhase(), LexPhase(), ParsePhase(), BuildASTPhase(), SemaPhase()] {
                try phase.run(ctx)
            }
            return ctx
        }
        func produce(_ inputs: [String], output: String) throws {
            let ctx = try context(inputs, emit: .library, output: output)
            try #require(!ctx.diagnostics.hasError)
            try BuildKIRPhase().run(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError)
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
            public fun <T, K> compareByDescending(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> = null!!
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
        struct Row {
            let name: String
            let declaration: String
            let valid: Bool
            let expectedMap: [Int: Int]
        }
        let rows: [Row] = [
            Row(name: "explicit", declaration: "fun test(c: Comparator<Int>): Comparator<Row> = compareBy<Row,Int>(c) { it.key }", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "inferred", declaration: "fun test(c: Comparator<Int>): Comparator<Row> = compareBy(c) { row: Row -> row.key }", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "implicitInferred", declaration: "fun test(c: Comparator<Int>): Comparator<Row> = compareBy(c) { it.key }", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "contra", declaration: "fun test(c: Comparator<Any>): Comparator<Row> = compareBy<Row,Int>(c) { it.key }", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "named", declaration: "fun test(c: Comparator<Int>): Comparator<Row> = compareBy<Row,Int>(selector = { it.key }, comparator = c)", valid: true, expectedMap: [0: 1, 1: 0]),
            Row(name: "descending", declaration: "fun test(c: Comparator<Int>): Comparator<Row> = compareByDescending<Row,Int>(c) { it.key }", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "generic", declaration: "fun <K> test(c: Comparator<K>, f: (Row) -> K): Comparator<Row> = compareBy(c, f)", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "contextualFactory", declaration: "fun <T> localFactory(): Comparator<T> = Comparator { _, _ -> 0 }\nfun test(): Comparator<Row> = compareBy<Row,Int>(localFactory()) { it.key }", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "lexical", declaration: "fun test(c: String): String {\n    fun <T,K> compareBy(comparator: String, selector: (T) -> K): String = comparator\n    return compareBy<Row,Int>(c) { it.key }\n}", valid: true, expectedMap: [0: 0, 1: 1]),
            Row(name: "wrongFactory", declaration: "fun test(): Comparator<Row> = compareBy<Row,Int>(kotlin.Comparator(\"wrong\")) { it.key }", valid: false, expectedMap: [:]),
            Row(name: "wrongString", declaration: "fun test(c: String): Comparator<Row> = compareBy<Row,Int>(c) { it.key }", valid: false, expectedMap: [:]),
            Row(name: "wrongScalar", declaration: "fun test(c: Int): Comparator<Row> = compareBy<Row,Int>(c) { it.key }", valid: false, expectedMap: [:]),
            Row(name: "wrongNarrow", declaration: "fun test(c: Comparator<String>): Comparator<Row> = compareBy<Row,Int>(c) { it.key }", valid: false, expectedMap: [:]),
            Row(name: "wrongNullable", declaration: "fun test(c: Comparator<Int>?): Comparator<Row> = compareBy<Row,Int>(c) { it.key }", valid: false, expectedMap: [:]),
            Row(name: "wrongLabel", declaration: "fun test(c: Comparator<Int>): Comparator<Row> = compareBy<Row,Int>(wrong = c, selector = { it.key })", valid: false, expectedMap: [:]),
            Row(name: "wrongDescending", declaration: "fun test(c: String): Comparator<Row> = compareByDescending<Row,Int>(c) { it.key }", valid: false, expectedMap: [:]),
        ]
        for row in rows {
            let source = "import kotlin.comparisons.*\nclass Row(val key: Int)\n" + row.declaration + "\n"
            let path = try write(row.name + ".kt", source)
            let ctx = try context(search.isEmpty ? providers + [path] : [path], search: search)
            let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            print("KEY_MATRIX", mode, row.name, "expectedValid", row.valid, "diagnostics",
                  diagnostics.map { "\($0.code):\($0.primaryRange?.start.offset ?? -1)-\($0.primaryRange?.end.offset ?? -1)" })
            guard let sema = ctx.sema, let ast = ctx.ast else {
                Issue.record("Missing Sema for \(mode)/\(row.name)")
                continue
            }
            let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                      case let .call(callee, _, _, _)? = ast.arena.expr(id),
                      case let .nameRef(name, _)? = ast.arena.expr(callee),
                      ["compareBy", "compareByDescending"].contains(ctx.interner.resolve(name))
                else { return nil }
                return id
            }
            guard calls.count == 1 else {
                Issue.record("Expected one actual comparison call for \(mode)/\(row.name), got \(calls.count)")
                continue
            }
            let id = calls[0]
            let binding = sema.bindings.callBinding(for: id)
            let selected = binding.flatMap { sema.symbols.symbol($0.chosenCallee) }
            let owner = selected.map { $0.fqName.map(ctx.interner.resolve).joined(separator: ".") } ?? "nil"
            let result = sema.bindings.exprType(for: id)
            print("KEY_BIND", mode, row.name, owner, result.map(sema.types.renderType) ?? "nil",
                  binding?.parameterMapping.sorted { $0.key < $1.key } as Any,
                  binding?.substitutedTypeArguments.map(sema.types.renderType) as Any,
                  "target", String(describing: sema.bindings.callableTarget(for: id)))
            if !row.valid {
                #expect(!diagnostics.isEmpty, "\(mode)/\(row.name)")
                #expect(binding == nil, "\(mode)/\(row.name)")
                #expect(sema.bindings.callableTarget(for: id) == nil)
                continue
            }
            #expect(diagnostics.isEmpty, "\(mode)/\(row.name)")
            guard let binding, let selected else {
                Issue.record("Valid row has no chosen callee: \(mode)/\(row.name)")
                continue
            }
            #expect(binding.parameterMapping == row.expectedMap)
            #expect(sema.bindings.callableTarget(for: id) == .symbol(binding.chosenCallee))
            if row.name == "lexical" {
                #expect(!selected.fqName.map(ctx.interner.resolve).starts(with: ["kotlin", "comparisons"]))
                #expect(result == sema.types.stringType)
            } else {
                #expect(owner == "kotlin.comparisons." + (row.name == "descending" ? "compareByDescending" : "compareBy"))
                guard let result, case let .classType(kind) = sema.types.kind(of: result),
                      let nominal = sema.symbols.lookupAll(fqName: ["kotlin", "Comparator"].map(ctx.interner.intern)).first(where: {
                          sema.symbols.symbol($0)?.kind == .interface
                      }),
                      let rowClass = sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Row")])
                else { Issue.record("Missing canonical result for \(mode)/\(row.name)"); continue }
                #expect(kind.classSymbol == nominal)
                #expect(kind.nullability == .nonNull)
                let rowType = sema.types.make(.classType(ClassType(classSymbol: rowClass, args: [], nullability: .nonNull)))
                #expect(kind.args == [.invariant(rowType)])
                if row.name != "generic" {
                    #expect(binding.substitutedTypeArguments == [rowType, sema.types.intType])
                } else {
                    #expect(binding.substitutedTypeArguments.first == rowType)
                    if let key = binding.substitutedTypeArguments.last, case .typeParam = sema.types.kind(of: key) {
                        #expect(true)
                    } else { Issue.record("Generic key must retain type parameter authority") }
                }
            }
        }
    }
}
