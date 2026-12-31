import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct NominalFunctionSiblingHintTests {
    @Test(arguments: [false, true])
    func inapplicableNominalSiblingDoesNotPolluteCallbackHint(fresh: Bool) throws {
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
            interface Keyer<in T> { fun compare(a:T,b:T):Int }
            class Row(val key:Int)
            fun <T,K> keyed(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T> keyed(selector:(T)->Comparable<*>?): Keyer<T> = null!!
            fun <T> keyed(first:(T)->Comparable<*>?, second:(T)->Comparable<*>?): Keyer<T> = null!!
            fun <T> keyed(first:(T)->Comparable<*>?, second:(T)->Comparable<*>?, third:(T)->Comparable<*>?): Keyer<T> = null!!
            fun <T> keyed(vararg selectors:(T)->Comparable<*>?): Keyer<T> = null!!
            fun <T,K> keyedNoVararg(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T> keyedNoVararg(first:(T)->Comparable<*>?, second:(T)->Comparable<*>?): Keyer<T> = null!!
            fun <T,K> keyedVararg(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T> keyedVararg(vararg selectors:(T)->Comparable<*>?): Keyer<T> = null!!
            fun <T,K> keyedAny(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T> keyedAny(first:(T)->Any?,second:(T)->Any?): Keyer<T> = null!!
            fun <T,K> keyedNonNullComparable(c: Keyer<in K>, f:(T)->K): Keyer<T> = null!!
            fun <T> keyedNonNullComparable(first:(T)->Comparable<*>,second:(T)->Comparable<*>): Keyer<T> = null!!
            fun interface BinaryKeyer<in T> { fun compare(a:T,b:T):Int }
            fun <T,K> keyedSam(c: BinaryKeyer<in K>, f:(T)->K): BinaryKeyer<T> = null!!
            fun <T> keyedSam(first:(T)->Comparable<*>?,second:(T)->Comparable<*>?):BinaryKeyer<T> = null!!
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
        struct Row { let name: String; let source: String; let valid: Bool; let keyed: Bool }
        let rows = [
            Row(name: "keyed-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyed(c) { row:Row -> row.key }", valid: true, keyed: true),
            Row(name: "keyed-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyed<Row,Int>(c) { it.key }", valid: true, keyed: true),
            Row(name: "keyed-wrong", source: "fun test(c:Keyer<String>):Keyer<Row> = keyed(c) { row:Row -> row.key }", valid: false, keyed: true),
            Row(name: "keyedAny-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedAny(c) { row:Row -> row.key }", valid: true, keyed: true),
            Row(name: "keyedAny-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedAny<Row,Int>(c) { it.key }", valid: true, keyed: true),
            Row(name: "keyedAny-wrong", source: "fun test(c:Keyer<String>):Keyer<Row> = keyedAny(c) { row:Row -> row.key }", valid: false, keyed: true),
            Row(name: "keyedNoVararg-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedNoVararg(c) { row:Row -> row.key }", valid: true, keyed: true),
            Row(name: "keyedNoVararg-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedNoVararg<Row,Int>(c) { it.key }", valid: true, keyed: true),
            Row(name: "keyedNoVararg-wrong", source: "fun test(c:Keyer<String>):Keyer<Row> = keyedNoVararg(c) { row:Row -> row.key }", valid: false, keyed: true),
            Row(name: "keyedNonNullComparable-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedNonNullComparable(c) { row:Row -> row.key }", valid: true, keyed: true),
            Row(name: "keyedNonNullComparable-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedNonNullComparable<Row,Int>(c) { it.key }", valid: true, keyed: true),
            Row(name: "keyedNonNullComparable-wrong", source: "fun test(c:Keyer<String>):Keyer<Row> = keyedNonNullComparable(c) { row:Row -> row.key }", valid: false, keyed: true),
            Row(name: "keyedVararg-annotated", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedVararg(c) { row:Row -> row.key }", valid: true, keyed: true),
            Row(name: "keyedVararg-explicit", source: "fun test(c:Keyer<Int>):Keyer<Row> = keyedVararg<Row,Int>(c) { it.key }", valid: true, keyed: true),
            Row(name: "keyedVararg-wrong", source: "fun test(c:Keyer<String>):Keyer<Row> = keyedVararg(c) { row:Row -> row.key }", valid: false, keyed: true),
            Row(name: "sam-annotated", source: "fun test(c:BinaryKeyer<Int>):BinaryKeyer<Row> = keyedSam(c) { row:Row -> row.key }", valid: true, keyed: true),
            Row(name: "sam-explicit", source: "fun test(c:BinaryKeyer<Int>):BinaryKeyer<Row> = keyedSam<Row,Int>(c) { it.key }", valid: true, keyed: true),
            Row(name: "sam-wrong", source: "fun test(c:BinaryKeyer<String>):BinaryKeyer<Row> = keyedSam(c) { row:Row -> row.key }", valid: false, keyed: true),
            Row(name: "typed-functions", source: "fun test(a:(Row)->Int,b:(Row)->Int):Keyer<Row> = keyed(a,b)", valid: true, keyed: false),
            Row(name: "typed-key-callback", source: "fun test(c:Keyer<Int>,f:(Row)->Int):Keyer<Row> = keyed(c,f)", valid: true, keyed: true),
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
                      ctx.interner.resolve(name).hasPrefix("keyed")
                else { return nil }
                return id
            }
            #expect(calls.count == 1, "\(fresh)/\(row.name)")
            guard calls.count == 1, let id = calls.first else { continue }
            let binding = sema.bindings.callBinding(for: id)
            let result = sema.bindings.exprType(for: id)
            print("NOMINAL_HINT", fresh, row.name, diagnostics.map(\.code),
                  binding?.substitutedTypeArguments.map(sema.types.renderType) as Any,
                  binding?.parameterMapping as Any, result.map(sema.types.renderType) as Any)
            if !row.valid {
                #expect(!diagnostics.isEmpty, "\(fresh)/\(row.name)")
                #expect(binding == nil)
                #expect(result == sema.types.errorType)
                #expect(sema.bindings.callableTarget(for: id) == nil)
                #expect(diagnostics.allSatisfy { $0.primaryRange == ast.arena.exprRange(id) })
                continue
            }
            #expect(diagnostics.isEmpty, "\(fresh)/\(row.name)")
            #expect(binding != nil, "\(fresh)/\(row.name)")
            guard let selected = binding else { continue }
            let rowSymbol = try #require(sema.symbols.lookupNominal(fqName: ["probe", "Row"].map(ctx.interner.intern)))
            let rowType = sema.types.make(.classType(ClassType(classSymbol: rowSymbol, args: [])))
            #expect(selected.substitutedTypeArguments == (row.keyed ? [rowType, sema.types.intType] : [rowType]))
            #expect(selected.parameterMapping == [0: 0, 1: 1])
            #expect(sema.bindings.callableTarget(for: id) == .symbol(selected.chosenCallee))
            let kind = try #require(result)
            guard case let .classType(carrier) = sema.types.kind(of: kind) else {
                Issue.record("Missing nominal return: \(fresh)/\(row.name)")
                continue
            }
            let expectedName = row.name.hasPrefix("sam-") ? "BinaryKeyer" : "Keyer"
            let owner = try #require(sema.symbols.lookupNominal(fqName: ["probe", expectedName].map(ctx.interner.intern)))
            #expect(carrier.classSymbol == owner)
            #expect(carrier.args == [.invariant(rowType)])
        }
    }
}
