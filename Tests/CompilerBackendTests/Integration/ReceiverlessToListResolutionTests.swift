import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ReceiverlessToListResolutionTests {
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

    private func calls(_ ctx: CompilationContext, path: String) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index -> (ExprID, Int)? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == path,
                  case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ["toList", "values"].contains(ctx.interner.resolve(name))
            else { return nil }
            return (id, range.start.offset)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    @Test func receiverlessMissingToListIsUnresolved() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("Missing.kt")
        try """
        package missing
        fun missingZero() = toList()
        fun missingOne() = toList(7)
        """.write(to: input, atomically: true, encoding: .utf8)
        let ctx = try context([input.path])
        let sema = try #require(ctx.sema)
        let badCalls = try calls(ctx, path: input.path)
        try #require(badCalls.count == 2)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(diagnostics.map(\.code) == ["KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0023"])
        let ast = try #require(ctx.ast)
        for call in badCalls {
            let range = try #require(ast.arena.exprRange(call))
            #expect(diagnostics.contains { $0.primaryRange == range })
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        }
    }

    @Test(arguments: [false, true])
    func receiverlessAuthoredToListAndAliasKeepOrdinaryBinding(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = directory.appendingPathComponent("Provider.kt")
        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
        package fixture
        fun toList(): String = "top"
        fun toList(value: Int): Int = value
        """.write(to: provider, atomically: true, encoding: .utf8)
        try """
        package app
        import fixture.toList
        import fixture.toList as values
        fun direct(): String = toList()
        fun directArg(): Int = toList(7)
        fun alias(): String = values()
        fun aliasArg(): Int = values(9)
        fun local(): String {
            fun toList(): String = "local"
            return toList()
        }
        """.write(to: consumer, atomically: true, encoding: .utf8)
        var search: [String] = []
        if imported {
            let artifact = directory.appendingPathComponent("Provider.kklib").path
            let producer = try context([provider.path], emit: .library, output: artifact)
            try #require(!producer.diagnostics.hasError)
            try BuildKIRPhase().run(producer)
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: artifact + "/manifest.json"))
            search = [artifact]
        }
        let ctx = try context(imported ? [consumer.path] : [provider.path, consumer.path], search: search)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let types = sema.types
        let expected: [(TypeID, [TypeID])] = [
            (types.stringType, []), (types.intType, [types.intType]),
            (types.stringType, []), (types.intType, [types.intType]), (types.stringType, []),
        ]
        let actual = try calls(ctx, path: consumer.path)
        try #require(actual.count == expected.count)
        for (index, pair) in zip(actual, expected).enumerated() {
            let (call, row) = pair
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if index < 4 {
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["fixture", "toList"])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            } else {
                #expect(symbol.flags.contains(.localFunction))
                #expect(ctx.interner.resolve(symbol.name) == "toList")
            }
            #expect(signature.receiverType == nil)
            #expect(signature.parameterTypes == row.1)
            #expect(signature.returnType == row.0)
            #expect(sema.bindings.exprType(for: call) == row.0)
            #expect(binding.parameterMapping == (row.1.isEmpty ? [:] : [0: 0]))
        }
    }
}
