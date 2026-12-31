@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ProjectedCallbackReceiverResolutionTests {
    private static let declarations = """
    class Box<T>(val value: T)
    class Cell<T>(var value: T) {
        fun consume(op: (T) -> Int): Int = op(value)
        fun produce(op: () -> T): T = op()
        fun transform(op: (T) -> T): T = op(value)
        fun consumeBox(op: (Box<T>) -> Int): Int = op(Box(value))
        fun consumeNested(op: ((T) -> Int) -> Int): Int = op { 1 }
        fun consumeReceiver(op: T.() -> Int): Int = value.op()
        fun setDirect(arg: T) { value = arg }
    }
    """

    private static let positives = """
    fun covariant(c: Cell<out String>): Int = c.consume { it.length }
    fun covariantValue(c: Cell<out String>, f: (String) -> Int): Int = c.consume(f)
    fun covariantWider(c: Cell<out String>, f: (Any?) -> Int): Int = c.consume(f)
    fun star(c: Cell<*>): Int = c.consume { 3 }
    fun starValue(c: Cell<*>, f: (Any?) -> Int): Int = c.consume(f)
    fun invariant(c: Cell<String>, f: (String) -> Int): Int = c.consume(f)
    fun contravariant(c: Cell<in String>): Int = c.consume { 2 }
    fun extensionCovariant(c: Cell<out String>): Int = c.consumeReceiver { length }
    fun extensionStar(c: Cell<*>): Int = c.consumeReceiver { 1 }
    """

    private static let negatives: [(source: String, member: String, diagnostic: String)] = [
        (#"fun rejected(c: Cell<out String>): String = c.produce { "x" }"#, "produce", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<*>, f: (String) -> Int): Int = c.consume(f)", "consume", "KSWIFTK-TYPE-0001"),
        ("fun rejected(c: Cell<out String>, f: (Int) -> Int): Int = c.consume(f)", "consume", "KSWIFTK-TYPE-0001"),
        ("fun rejected(c: Cell<out String>, f: (Box<String>) -> Int): Int = c.consumeBox(f)", "consumeBox", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<out String>, f: ((String) -> Int) -> Int): Int = c.consumeNested(f)", "consumeNested", "KSWIFTK-SEMA-VAR-OUT"),
        (#"fun rejected(c: Cell<out String>) { c.setDirect("x") }"#, "setDirect", "KSWIFTK-SEMA-VAR-OUT"),
    ]

    private func context(_ source: String, libraries: [String] = []) throws -> CompilationContext {
        let path = "/virtual/projected-callback.kt"
        let ctx = makeCompilationContext(inputs: [path], searchPaths: libraries, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    private func withProvider(_ imported: Bool, body: ([String]) throws -> Void) throws {
        guard imported else { try body([]); return }
        let producer = try context(Self.declarations)
        #expect(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "ProjectedCallbackProvider",
            interner: producer.interner, functionLinkNames: [:], includeNonPublic: true
        )
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"ProjectedCallbackProvider","metadata":"metadata.bin"}"#
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try encoder.serializeCompactIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"))
        try body([directory.path])
    }

    private func calls(named names: Set<String>, in ctx: CompilationContext) throws -> [(ExprID, String, SourceRange)] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  names.contains(ctx.interner.resolve(name))
            else { return nil }
            return (id, ctx.interner.resolve(name), range)
        }.sorted { $0.2.start.offset < $1.2.start.offset }
    }

    @Test(arguments: [false, true])
    func readOnlyCallbacksBindProjectedReceiverMembers(imported: Bool) throws {
        try withProvider(imported) { libraries in
            let source = imported ? Self.positives : Self.declarations + "\n" + Self.positives
            let ctx = try context(source, libraries: libraries)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Cell")]))
            let selected = try calls(named: ["consume", "consumeReceiver"], in: ctx)
            #expect(selected.map { $0.1 } == Array(repeating: "consume", count: 7) + ["consumeReceiver", "consumeReceiver"])
            for (id, name, _) in selected {
                let binding = try #require(sema.bindings.callBinding(for: id))
                #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
                #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == ["Cell", name].map(ctx.interner.intern))
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            }
        }
    }

    @Test(arguments: [false, true])
    func projectedCallbacksStillRejectIncompatibleInputsAndWrites(imported: Bool) throws {
        try withProvider(imported) { libraries in
            for row in Self.negatives {
                let source = imported ? row.source : Self.declarations + "\n" + row.source
                let ctx = try context(source, libraries: libraries)
                let sema = try #require(ctx.sema)
                let selected = try calls(named: [row.member], in: ctx)
                let call = try #require(selected.first)
                #expect(selected.count == 1)
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.count == 1, "\(row.source): \(errors)")
                let diagnostic = try #require(errors.first)
                #expect(diagnostic.code == row.diagnostic)
                let range = try #require(diagnostic.primaryRange)
                #expect(range.start.file == call.2.start.file)
                #expect(range.start.offset >= call.2.start.offset && range.end.offset <= call.2.end.offset)
                #expect(sema.bindings.callBinding(for: call.0) == nil)
                #expect(sema.bindings.exprType(for: call.0) == sema.types.errorType)
            }
        }
    }
}
