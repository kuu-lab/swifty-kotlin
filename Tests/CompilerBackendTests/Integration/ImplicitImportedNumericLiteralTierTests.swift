import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ImplicitImportedNumericLiteralTierTests {
    private func context(_ inputs: [String], emit: EmitMode = .kirDump,
                         output: String = "/unused", search: [String] = []) throws -> CompilationContext {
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

    private func withFixture(_ definitions: [String], imported: Bool,
                             body: ([String], [String], URL) throws -> Void) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var providers: [String] = []
        for (index, source) in definitions.enumerated() {
            let file = directory.appendingPathComponent("Provider\(index).kt")
            try source.write(to: file, atomically: true, encoding: .utf8)
            providers.append(file.path)
        }
        if imported {
            let artifact = directory.appendingPathComponent("Provider.kklib").path
            let producer = try context(providers, emit: .library, output: artifact)
            try #require(!producer.diagnostics.hasError)
            try BuildKIRPhase().run(producer)
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: artifact + "/manifest.json"))
            try body([], [artifact], directory)
        } else {
            try body(providers, [], directory)
        }
    }

    private func consume(_ source: String, providers: [String], search: [String], directory: URL)
        throws -> (CompilationContext, [ExprID]) {
        let file = directory.appendingPathComponent("Consumer.kt")
        try source.write(to: file, atomically: true, encoding: .utf8)
        let ctx = try context(providers + [file.path], search: search)
        let ast = try #require(ctx.ast)
        let names: Set<String> = ["pick", "bounded", "wide", "alias"]
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, Int)? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == file.path else { return nil }
            let name: InternedString
            switch ast.arena.expr(id) {
            case let .call(callee, _, _, _):
                guard case let .nameRef(n, _) = ast.arena.expr(callee) else { return nil }
                name = n
            case let .memberCall(_, n, _, _, _):
                name = n
            default:
                return nil
            }
            guard names.contains(ctx.interner.resolve(name)) else { return nil }
            return (id, range.start.offset)
        }.sorted { $0.1 < $1.1 }.map(\.0)
        return (ctx, calls)
    }

    private func expectBindings(_ ctx: CompilationContext, calls: [ExprID],
        rows: [(String, String, TypeID, TypeID?)]) throws {
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        try #require(calls.count == rows.count)
        for (id, row) in zip(calls, rows) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if row.0 == "local" {
                #expect(selected.flags.contains(.localFunction))
                #expect(ctx.interner.resolve(selected.name) == row.1)
            } else {
                #expect(selected.fqName.map(ctx.interner.resolve) == [row.0, row.1])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            }
            #expect(signature.receiverType == (row.0 == "foreign" ? sema.types.stringType : nil))
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments == (row.3.map { [$0] } ?? []))
            #expect(signature.returnType == sema.types.longType)
            #expect(sema.bindings.exprType(for: id) == sema.types.longType)
            let args: [CallArgument]
            switch ast.arena.expr(id) {
            case let .call(_, _, values, _), let .memberCall(_, _, _, values, _): args = values
            default: Issue.record("Expected call"); continue
            }
            try #require(args.count == 1)
            #expect(sema.bindings.exprType(for: args[0].expr) == row.2)
        }
    }

    private var provider: String {
        """
        package foreign
        fun <T> String.pick(value:T): Long = 32L
        fun <T: CharSequence> String.bounded(value:T): Long = 33L
        fun <T: Long> String.wide(value:T): Long = 34L
        fun <T> String.defaulted(value:T, extra:Long=35L): Long = extra
        """
    }

    @Test(arguments: [false, true])
    func deferredNumericLiteralUsesOrdinaryImportedTier(imported: Bool) throws {
        try withFixture([provider], imported: imported) { providers, search, directory in
            let (ctx, calls) = try consume(
                """
                package consumer
                import foreign.pick
                import foreign.bounded
                import foreign.wide
                import foreign.defaulted as alias
                fun pick(value:Int):Long=100L
                fun pick(value:Long):Long=101L
                fun bounded(value:Int):Long=102L
                fun wide(value:Int):Long=103L
                fun alias(value:Int):Long=104L
                fun String.intLiteral():Long=pick(16)
                fun String.negativeLiteral():Long=pick(-16)
                fun String.longLiteral():Long=pick(16L)
                fun String.wideUnsuffixed():Long=pick(2147483648)
                fun String.namedLiteral():Long=pick(value=16)
                fun String.badBound():Long=bounded(16)
                fun String.boundLong():Long=wide(16)
                fun String.defaultAlias():Long=alias(16)
                fun String.localControl():Long {
                 fun pick(value:Int):Long=105L
                 return pick(16)
                }
                fun noReceiver():Long=pick(16)
                fun String.explicitControl():Long=this.pick(16)
                fun main() {
                 val ok = "x".intLiteral()==32L && "x".negativeLiteral()==32L && "x".longLiteral()==32L &&
                    "x".wideUnsuffixed()==32L && "x".namedLiteral()==32L && "x".badBound()==102L &&
                    "x".boundLong()==34L && "x".defaultAlias()==35L && "x".localControl()==105L &&
                    noReceiver()==100L && "x".explicitControl()==32L
                 val n=1/(if(ok)1 else 0); if(n!=1)return
                }
                """, providers: providers, search: search, directory: directory
            )
            let types = try #require(ctx.sema).types
            let int = types.intType
            let long = types.longType
            try expectBindings(ctx, calls: calls, rows: [
                ("foreign", "pick", int, int), ("foreign", "pick", int, int),
                ("foreign", "pick", long, long), ("foreign", "pick", long, long),
                ("foreign", "pick", int, int), ("consumer", "bounded", int, nil),
                ("foreign", "wide", long, long), ("foreign", "defaulted", int, int),
                ("local", "pick", int, nil), ("consumer", "pick", int, nil),
                ("foreign", "pick", int, int),
            ])
            let (controls, controlCalls) = try consume(
                """
                package consumer
                import foreign.pick
                import foreign.bounded
                import foreign.wide
                import foreign.defaulted as alias
                fun pick(value:Boolean):Long=100L
                fun bounded(value:Int):Long=102L
                fun wide(value:Int):Long=103L
                fun alias(marker:Int):Long=104L
                fun String.unknownLabel():Long=alias(marker=16)
                fun String.badBound():Long=bounded(16)
                fun String.noReceiverLocal():Long {
                 fun pick(value:Int):Long=105L
                 return pick(16)
                }
                fun String.goodBound():Long=wide(16)
                fun main(){
                 val ok="x".unknownLabel()==104L && "x".badBound()==102L &&
                 "x".noReceiverLocal()==105L && "x".goodBound()==34L
                 val n=1/(if(ok)1 else 0); if(n!=1)return
                }
                """, providers: providers, search: search, directory: directory
            )
            let controlTypes = try #require(controls.sema).types
            try expectBindings(controls, calls: controlCalls, rows: [
                ("consumer", "alias", controlTypes.intType, nil),
                ("consumer", "bounded", controlTypes.intType, nil),
                ("local", "pick", controlTypes.intType, nil),
                ("foreign", "wide", controlTypes.longType, controlTypes.longType),
            ])
            let (invalid, invalidCalls) = try consume(
                """
                package consumer
                import foreign.pick
                fun pick(value:Boolean):Long=100L
                fun String.bad():Long=pick(unknown=16)
                """, providers: providers, search: search, directory: directory
            )
            try expectRejection(invalid, calls: invalidCalls, code: "KSWIFTK-SEMA-0002")
        }
    }

    private func expectRejection(_ ctx: CompilationContext, calls: [ExprID], code: String) throws {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(calls.first)
        #expect(calls.count == 1)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == [code])
        #expect(errors.first?.primaryRange == ast.arena.exprRange(call))
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
    }

    @Test(arguments: [false, true])
    func numericLiteralDoesNotHideImportedAmbiguity(imported: Bool) throws {
        try withFixture([
            """
            package left
            fun <T> String.pick(value:T):Long=1L
            """,
            """
            package right
            fun <T> String.pick(value:T):Long=2L
            """,
        ], imported: imported) { providers, search, directory in
            let (ctx, calls) = try consume(
                """
                package consumer
                import left.pick
                import right.pick
                fun pick(value:Int):Long=100L
                fun String.check():Long=pick(16)
                """, providers: providers, search: search, directory: directory
            )
            try expectRejection(ctx, calls: calls, code: "KSWIFTK-SEMA-0003")
        }
    }
}
