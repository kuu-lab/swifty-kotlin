#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

@Suite
struct NullableStructuralInvokeExtensionTests {
    private func makeContext(_ source: String) throws -> CompilationContext {
        let path = "nullable-structural-invoke.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "NullableStructuralInvoke", inputs: [path],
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
    func applicableNullableExtensionBeatsUnsafeStructuralInvocation() throws {
        let ctx = try makeContext("""
        operator fun (() -> Int)?.invoke(s: String): Int = if (this == null) 7 else 8
        operator fun (() -> Int)?.invoke(): Int = 99
        fun direct(f: (() -> Int)?): Int = f.invoke("x")
        fun named(f: (() -> Int)?): Int = f.invoke(s = "x")
        fun directZero(f: (() -> Int)?): Int = f.invoke()
        """)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.snapshot().expressions.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression,
                  ctx.interner.resolve(name) == "invoke" else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 3)
        var arities: [Int] = []
        for call in calls {
            let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(selected))
            #expect(!sema.symbols.isSyntheticStubSymbol(selected))
            let signature = try #require(sema.symbols.functionSignature(for: selected))
            let receiver = try #require(signature.receiverType)
            #expect(sema.types.canHoldNull(receiver))
            #expect(sema.bindings.callableValueCallBinding(for: call) == nil)
            arities.append(signature.parameterTypes.count)
        }
        #expect(arities.sorted() == [0, 1, 1])
    }

    @Test
    func safeNonNullableAndSmartCastKeepStructuralInvocation() throws {
        let ctx = try makeContext("""
        operator fun (() -> Int)?.invoke(): Int = 99
        fun safe(f: (() -> Int)?): Int? = f?.invoke()
        fun plain(f: () -> Int): Int = f.invoke()
        fun smart(f: (() -> Int)?): Int = if (f != null) f.invoke() else -1
        """)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.snapshot().expressions.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "invoke" ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(calls.count == 3)
        for call in calls {
            #expect(sema.bindings.callableValueCallBinding(for: call) != nil)
        }
    }

    @Test
    func nullableInvocationWithoutApplicableExtensionRemainsInvalid() throws {
        let absent = try makeContext("""
        fun rejected(f: (() -> Int)?): Int = f.invoke()
        """)
        #expect(absent.diagnostics.hasError)
        let incompatible = try makeContext("""
        operator fun (() -> Int)?.invoke(s: String): Int = 7
        fun rejected(f: (() -> Int)?): Int = f.invoke(1)
        """)
        #expect(incompatible.diagnostics.hasError)
        let nonNullableReceiver = try makeContext("""
        operator fun (() -> Int).invoke(s: String): Int = 7
        fun rejected(f: (() -> Int)?): Int = f.invoke("x")
        """)
        #expect(nonNullableReceiver.diagnostics.hasError)
    }
}
#endif
