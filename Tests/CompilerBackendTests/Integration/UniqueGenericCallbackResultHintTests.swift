import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct UniqueGenericCallbackResultHintTests {
    @Test(arguments: [false, true])
    func uniqueOrdinaryInputUsesResultContext(fresh: Bool) throws {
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
        let provider = try write("Provider.kt", """
            package probe
            interface Keyer<in T> { fun compare(a: T, b: T): Int }
            interface InvariantKeyer<T> { fun compare(a: T, b: T): Int }
            interface CovariantKeyer<out T> { fun key(): T }
            class Row(val key: Int)
            fun <T,K> unique(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T,K> keyed(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T> keyed(first:(T)->Int, second:(T)->Int): Keyer<T> = null!!
            fun <T> keyed(vararg selectors:(T)->Int): Keyer<T> = null!!
            fun <T,K> invariant(c: InvariantKeyer<K>, f:(T)->K): InvariantKeyer<T> = null!!
            fun <T,K> covariant(c: CovariantKeyer<K>, f:(T)->K): CovariantKeyer<T> = null!!
            fun <T,K> simple(c: K, f:(T)->K): Keyer<T> = null!!
            """)
        let artifact = directory.appendingPathComponent("Provider.kklib").path
        if fresh {
            let producer = try context([provider], emit: .library, output: artifact)
            try #require(!producer.diagnostics.hasError)
            try BuildKIRPhase().run(producer)
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: artifact + "/manifest.json"))
        }
        struct Row { let name: String; let source: String; let valid: Bool }
        let rows = [
            Row(name: "covariant", source: "fun test(c:CovariantKeyer<Int>):CovariantKeyer<Row> = covariant(c) { row:Row -> row.key }", valid: true),
            Row(name: "invariant", source: "fun test(c:InvariantKeyer<Int>):InvariantKeyer<Row> = invariant(c) { row:Row -> row.key }", valid: true),
            Row(name: "overloaded-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyed(c) { row:Row -> row.key }", valid: true),
            Row(name: "overloaded-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyed<Row,Int>(c) { it.key }", valid: true),
            Row(name: "overloaded-fixed", source: "fun test(c:Keyer<Int>, f:(Row)->Int):Keyer<Row> = keyed(c,f)", valid: true),
            Row(name: "overloaded-implicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyed(c) { it.key }", valid: true),
            Row(name: "simple", source: "fun test():Keyer<Row> = simple(1) { row:Row -> row.key }", valid: true),
            Row(name: "unique-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = unique(c) { row:Row -> row.key }", valid: true),
            Row(name: "unique-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = unique<Row,Int>(c) { it.key }", valid: true),
            Row(name: "unique-fixed", source: "fun test(c:Keyer<Int>, f:(Row)->Int):Keyer<Row> = unique(c,f)", valid: true),
            Row(name: "unique-implicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = unique(c) { it.key }", valid: true),
            Row(name: "unique-name-reorder", source: "fun test(c:Keyer<Int>):Keyer<Row> = unique(f={ row:Row -> row.key },c=c)", valid: true),
            Row(name: "unique-narrow", source: "fun test(c:Keyer<Any>):Keyer<Row> = unique(c) { row:Row -> row.key }", valid: true),
            Row(name: "unique-noexpected", source: "fun test(c:Keyer<Int>) = unique(c) { row:Row -> row.key }", valid: true),
            Row(name: "wrong-overloaded-key", source: "fun test(c:Keyer<String>):Keyer<Row> = keyed(c) { row:Row -> row.key }", valid: false),
            Row(name: "wrong-unique-key", source: "fun test(c:Keyer<String>):Keyer<Row> = unique(c) { row:Row -> row.key }", valid: false),
            Row(name: "wrong-unique-scalar", source: "fun test(c:String):Keyer<Row> = unique(c) { row:Row -> row.key }", valid: false),
            Row(name: "unique-implicit-wider", source: "fun test(c:Keyer<Any>):Keyer<Row> = unique(c) { it.key }", valid: true),
            Row(name: "unique-implicit-wrong", source: "fun test(c:Keyer<String>):Keyer<Row> = unique(c) { it.key }", valid: false),
            Row(name: "unique-implicit-reordered", source: "fun test(c:Keyer<Int>):Keyer<Row> = unique(f={ it.key },c=c)", valid: true),
        ]
        for row in rows {
            let path = try write(row.name + ".kt", "package probe\n" + row.source)
            let ctx = try context(fresh ? [path] : [provider, path], search: fresh ? [artifact] : [])
            let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                      case let .call(callee, _, _, _) = expression,
                      case let .nameRef(name, _)? = ast.arena.expr(callee),
                      ["unique", "keyed", "invariant", "covariant", "simple"].contains(ctx.interner.resolve(name))
                else { return nil }
                return id
            }
            #expect(calls.count == 1, "\(fresh)/\(row.name)")
            guard calls.count == 1, let id = calls.first else { continue }
            let binding = sema.bindings.callBinding(for: id)
            let result = sema.bindings.exprType(for: id)
            print("UNIQUE_HINT", fresh, row.name, diagnostics.map(\.code),
                  binding?.substitutedTypeArguments.map(sema.types.renderType) as Any,
                  binding?.parameterMapping as Any, result.map(sema.types.renderType) as Any)
            if !row.valid {
                #expect(!diagnostics.isEmpty, "\(fresh)/\(row.name)")
                #expect(binding == nil)
                #expect(result == sema.types.errorType)
                #expect(sema.bindings.callableTarget(for: id) == nil)
                #expect(diagnostics.contains { $0.primaryRange == ast.arena.exprRange(id) })
                continue
            }
            #expect(diagnostics.isEmpty, "\(fresh)/\(row.name)")
            #expect(binding != nil, "\(fresh)/\(row.name)")
            guard let selected = binding else { continue }
            let rowSymbol = try #require(sema.symbols.lookupNominal(fqName: ["probe", "Row"].map(ctx.interner.intern)))
            let rowType = sema.types.make(.classType(ClassType(classSymbol: rowSymbol, args: [])))
            #expect(selected.substitutedTypeArguments == [rowType, sema.types.intType])
            #expect(selected.parameterMapping == (row.name.contains("reorder") ? [0: 1, 1: 0] : [0: 0, 1: 1]))
            #expect(sema.bindings.callableTarget(for: id) == .symbol(selected.chosenCallee))
            let kind = try #require(result)
            guard case let .classType(carrier) = sema.types.kind(of: kind) else {
                Issue.record("Missing nominal return: \(fresh)/\(row.name)")
                continue
            }
            let expectedName = row.name == "invariant" ? "InvariantKeyer" : row.name == "covariant" ? "CovariantKeyer" : "Keyer"
            let owner = try #require(sema.symbols.lookupNominal(fqName: ["probe", expectedName].map(ctx.interner.intern)))
            #expect(carrier.classSymbol == owner)
            #expect(carrier.args == [.invariant(rowType)])
        }
    }
}
