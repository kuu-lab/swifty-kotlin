#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

@Suite
struct NullablePrimitiveHashCodeResolutionTests {
    private func makeContext(_ source: String) throws -> CompilationContext {
        let path = "nullable-primitive-hashcode.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "NullablePrimitiveHashCode", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(ctx)
        try SemaPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try BuildKIRPhase().run(ctx)
        return ctx
    }

    private func directHashCalls(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.snapshot().expressions.enumerated().compactMap { index, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression,
                  ctx.interner.resolve(callee) == "hashCode" else { return nil }
            return ExprID(rawValue: Int32(index))
        }
    }

    @Test
    func nullablePrimitiveExtensionsSelectAndLowerOrdinaryDeclarations() throws {
        let ctx = try makeContext("""
        fun Int?.hashCode(): Int = 771
        fun Long?.hashCode(): Int = 772
        fun intCall(x: Int?): Int = x.hashCode()
        fun longCall(x: Long?): Int = x.hashCode()
        """)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let calls = try directHashCalls(ctx)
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
        for name in ["intCall", "longCall"] {
            let function = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      ctx.interner.resolve(function.name) == name else { return nil }
                return function
            }.first)
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol else { return false }
                return selected.contains(symbol)
            })
        }
    }

    @Test
    func nullablePrimitiveWithoutExtensionRetainsAnyFallback() throws {
        let ctx = try makeContext("""
        fun intCall(x: Int?): Int = x.hashCode()
        fun longCall(x: Long?): Int = x.hashCode()
        fun nativeCall(x: Int): Int = x.hashCode()
        fun safeCall(x: Int?): Int? = x?.hashCode()
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let any = try #require(sema.types.anyClassSymbol)
        func requireOrdinaryHashMember(_ call: ExprID) throws {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == any)
            #expect(sema.symbols.symbol(chosen)?.name == ctx.interner.intern("hashCode"))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the selected Any member receiver")
                return
            }
            #expect(owner.classSymbol == any && owner.nullability == .nonNull)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.intType)
        }
        let calls = try directHashCalls(ctx)
        #expect(calls.count == 3)
        let nullableReceivers: Set<TypeID> = [sema.types.makeNullable(sema.types.intType), sema.types.makeNullable(sema.types.longType)]
        var receivers: Set<TypeID> = []
        for call in calls {
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call) else {
                Issue.record("Expected a direct hashCode call")
                continue
            }
            let receiverType = try #require(sema.bindings.exprType(for: receiver))
            receivers.insert(receiverType)
            if nullableReceivers.contains(receiverType) {
                #expect(sema.bindings.callBinding(for: call) == nil)
            } else {
                #expect(receiverType == sema.types.intType)
                try requireOrdinaryHashMember(call)
            }
            #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        }
        #expect(receivers == nullableReceivers.union([sema.types.intType]))
        let safeCalls = ast.arena.snapshot().expressions.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .safeMemberCall(_, callee, _, _, _) = expression,
                  ctx.interner.resolve(callee) == "hashCode" else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(safeCalls.count == 1)
        let safeCall = try #require(safeCalls.first)
        try requireOrdinaryHashMember(safeCall)
        #expect(sema.bindings.exprType(for: safeCall) == sema.types.makeNullable(sema.types.intType))
    }
}
#endif
