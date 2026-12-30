#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

@Suite
struct NullablePrimitiveEqualsResolutionTests {
    private func makeContext(_ source: String) throws -> CompilationContext {
        let path = "nullable-primitive-equals.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "NullablePrimitiveEquals", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(ctx)
        try SemaPhase().run(ctx)
        return ctx
    }

    @Test
    func directNullableEqualsSelectsLexicalExtension() throws {
        let ctx = try makeContext("""
        fun Int?.equals(other: String): Boolean = other == "int"
        fun Long?.equals(other: String): Boolean = other == "long"
        fun intCall(x: Int?): Boolean = x.equals("int")
        fun longCall(x: Long?): Boolean = x.equals(other = "long")
        """)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.snapshot().expressions.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression,
                  ctx.interner.resolve(name) == "equals" else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 2)
        let selected = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        }
        #expect(Set(selected).count == 2)
        for symbol in selected {
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            let receiver = try #require(signature.receiverType)
            #expect(sema.types.nullability(of: receiver) == .nullable)
        }
    }

    @Test
    func nullableEqualsWithoutApplicableExtensionRemainsInvalid() throws {
        let absent = try makeContext("""
        fun invalid(x: Int?): Boolean = x.equals(9)
        """)
        #expect(absent.diagnostics.hasError)
        let wrongArgument = try makeContext("""
        fun Int?.equals(other: String): Boolean = other == "int"
        fun invalid(x: Int?): Boolean = x.equals(9)
        """)
        #expect(wrongArgument.diagnostics.hasError)
    }

    @Test
    func safeAndNonNullableCallsKeepPrimitiveMemberSemantics() throws {
        let ctx = try makeContext("""
        fun Int?.equals(other: String): Boolean = other == "int"
        fun safe(x: Int?): Boolean? = x?.equals("int")
        fun plain(x: Int): Boolean = x.equals(42)
        """)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.snapshot().expressions.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "equals" ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(calls.count == 2)
        let any = try #require(sema.types.anyClassSymbol)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == any)
            #expect(sema.symbols.symbol(chosen)?.name == ctx.interner.intern("equals"))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the selected Any member receiver")
                continue
            }
            #expect(owner.classSymbol == any && owner.nullability == .nonNull)
            #expect(signature.parameterTypes == [sema.types.nullableAnyType])
            #expect(signature.returnType == sema.types.booleanType)
            if case .safeMemberCall = ast.arena.expr(call) {
                #expect(sema.bindings.exprType(for: call) == sema.types.makeNullable(sema.types.booleanType))
            } else {
                #expect(sema.bindings.exprType(for: call) == sema.types.booleanType)
            }
        }
    }
}
#endif
