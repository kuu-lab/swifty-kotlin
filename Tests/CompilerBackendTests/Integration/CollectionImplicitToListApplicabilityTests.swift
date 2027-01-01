import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct CollectionImplicitToListApplicabilityTests {
    @Test(arguments: [false, true])
    func parameterizedToListUsesOrdinaryReceiverApplicability(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        func write(_ name: String, _ source: String) throws -> String {
            let path = directory.appendingPathComponent(name)
            try source.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }

        func context(_ inputs: [String], emit: EmitMode = .kirDump,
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

        let provider = try write("Provider.kt", """
            package example
            fun Collection<Int>.toList(value: String): String = value
            fun Iterable<Int>.toList(value: Int): Int = value + 1
            fun Collection<Int>.toList(value: Long): String = "collection"
            fun Iterable<Int>.toList(value: Long): Int = 7
            fun Collection<String>.toList(): String = "collection-zero"
            fun Iterable<String>.toList(): Int = 7
            """)
        let consumer = try write("Consumer.kt", """
            package example
            fun Collection<Int>.implicitInt(value: Int): Int = toList(value)
            fun Collection<Int>.implicitNamed(value: Int): Int = toList(value = value)
            fun Collection<Int>.implicitString(value: String): String = toList(value)
            fun Collection<Int>.implicitLong(value: Long): String = toList(value)
            fun Iterable<Int>.implicitIterable(value: Int): Int = toList(value)
            fun explicitInt(receiver: Collection<Int>, value: Int): Int = receiver.toList(value)
            fun explicitString(receiver: Collection<Int>, value: String): String = receiver.toList(value)
            fun explicitLong(receiver: Collection<Int>, value: Long): String = receiver.toList(value)
            fun Collection<String>.zeroCollection(): String = toList()
            fun Iterable<String>.zeroIterable(): Int = toList()
            """)
        let invalid = try write("Invalid.kt", """
            package example
            fun wrongExplicit(receiver: Collection<Int>, value: Boolean) = receiver.toList(value)
            fun wrongLabel(receiver: Collection<Int>, value: Int) = receiver.toList(unknown = value)
            """)
        var search: [String] = []
        if imported {
            let artifact = directory.appendingPathComponent("Provider.kklib").path
            let producer = try context([provider], emit: .library, output: artifact)
            try #require(!producer.diagnostics.hasError)
            try BuildKIRPhase().run(producer)
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: artifact + "/manifest.json"))
            search = [artifact]
        }
        func calls(_ ctx: CompilationContext, path: String) throws -> [ExprID] {
            let ast = try #require(ctx.ast)
            return ast.arena.exprs.indices.compactMap { index -> (ExprID, Int)? in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.path(of: range.start.file) == path
                else { return nil }
                switch ast.arena.expr(id) {
                case let .call(callee, _, _, _):
                    guard case let .nameRef(name, _) = ast.arena.expr(callee),
                          ctx.interner.resolve(name) == "toList" else { return nil }
                case let .memberCall(_, name, _, _, _):
                    guard ctx.interner.resolve(name) == "toList" else { return nil }
                default: return nil
                }
                return (id, range.start.offset)
            }.sorted { $0.1 < $1.1 }.map(\.0)
        }
        let ctx = try context(imported ? [consumer] : [provider, consumer], search: search)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let types = sema.types
        let expected: [(String, [TypeID], TypeID)] = [
            ("Iterable", [types.intType], types.intType),
            ("Iterable", [types.intType], types.intType),
            ("Collection", [types.stringType], types.stringType),
            ("Collection", [types.longType], types.stringType),
            ("Iterable", [types.intType], types.intType),
            ("Iterable", [types.intType], types.intType),
            ("Collection", [types.stringType], types.stringType),
            ("Collection", [types.longType], types.stringType),
            ("Collection", [], types.stringType),
            ("Iterable", [], types.intType),
        ]
        let actualCalls = try calls(ctx, path: consumer)
        try #require(actualCalls.count == expected.count)
        for (call, row) in zip(actualCalls, expected) {
            guard let binding = sema.bindings.callBinding(for: call) else {
                Issue.record("Expected ordinary declaration binding")
                continue
            }
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["example", "toList"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            let receiverType = try #require(signature.receiverType)
            guard case let .classType(receiver) = types.kind(of: receiverType) else {
                Issue.record("Expected canonical nominal receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(receiver.classSymbol))
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", row.0])
            #expect(signature.parameterTypes == row.1)
            #expect(signature.returnType == row.2)
            #expect(sema.bindings.exprType(for: call) == row.2)
            #expect(binding.parameterMapping == (row.1.isEmpty ? [:] : [0: 0]))
            #expect(binding.substitutedTypeArguments.isEmpty)
        }

        let rejected = try context(imported ? [invalid] : [provider, invalid], search: search)
        let diagnostics = rejected.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(diagnostics.map(\.code).sorted() == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473"])
        #expect(diagnostics.allSatisfy { $0.primaryRange != nil })
        let badSema = try #require(rejected.sema)
        let badCalls = try calls(rejected, path: invalid)
        #expect(badCalls.count == 2)
        for call in badCalls {
            #expect(badSema.bindings.callBinding(for: call) == nil)
            #expect(badSema.bindings.exprType(for: call) == badSema.types.errorType)
        }
    }
}
