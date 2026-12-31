@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableCallablePropertyPrecedenceTests {
    @Test
    func directNullableCallableMemberWithoutExtensionIsRejected() throws {
        let ctx = makeContextFromSource("""
        class Box(val f: () -> Int)
        fun bad(b: Box?): Int = b.f()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(calls(ast: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callableValueCalls[id] == nil)
    }

    @Test
    func applicableNullableExtensionCallablePropertyWinsOverUnsafeMember() throws {
        let ctx = try semaContext(from: """
        class Box(val f: () -> Int)
        val Box?.f: () -> String get() = { "extension" }
        fun direct(b: Box?): String = b.f()
        fun safe(b: Box?): Int? = b?.f()
        fun member(b: Box): Int = b.f()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = calls(ast: ast, interner: ctx.interner)
        #expect(ids.count == 3)
        let direct = try #require(ids.first)
        let property = try #require(sema.bindings.identifierSymbol(for: direct))
        #expect(sema.symbols.extensionPropertyReceiverType(for: property) != nil)
        #expect(sema.bindings.exprType(for: direct) == sema.types.stringType)
        let safe = try #require(ids.dropFirst().first)
        let member = try #require(ids.last)
        #expect(sema.bindings.exprType(for: safe) == sema.types.makeNullable(sema.types.intType))
        #expect(sema.bindings.exprType(for: member) == sema.types.intType)
    }

    @Test
    func nullableTypeParameterBoundCannotInvokeNonnullMemberProperty() throws {
        let ctx = makeContextFromSource("""
        open class Box(val f: () -> Int)
        fun <T: Box?> bad(b: T): Int = b.f()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(calls(ast: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callableValueCalls[id] == nil)
    }

    @Test
    func nullableBoundSelectsExtensionButSafeAndNonNullBoundsKeepMember() throws {
        let ctx = try semaContext(from: """
        open class Box(val f: () -> Int)
        val Box?.f: () -> String get() = { "extension" }
        fun <T: Box?> direct(b: T): String = b.f()
        fun <T: Box?> safe(b: T): Int? = b?.f()
        fun <T: Box> member(b: T): Int = b.f()
        fun <T: Box?> checked(b: T): Int = if (b == null) 0 else b.f()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = calls(ast: ast, interner: ctx.interner)
        #expect(ids.count == 4)
        let direct = try #require(ids.first)
        let property = try #require(sema.bindings.identifierSymbol(for: direct))
        #expect(sema.symbols.extensionPropertyReceiverType(for: property) != nil)
        #expect(sema.bindings.exprType(for: direct) == sema.types.stringType)
        let safe = try #require(ids.dropFirst().first)
        #expect(sema.bindings.exprType(for: safe) == sema.types.makeNullable(sema.types.intType))
        for id in ids.dropFirst(2) {
            #expect(sema.bindings.exprType(for: id) == sema.types.intType)
        }
    }

    private func calls(ast: ASTModule, interner: StringInterner) -> [ExprID] {
        ast.arena.exprs.enumerated().compactMap { index, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                let id = ExprID(rawValue: Int32(index))
                return interner.resolve(name) == "f" && ast.arena.isExplicitCall(id) ? id : nil
            default:
                return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }
}

#if canImport(Testing)
import Foundation

@Suite
struct NullableStructuralInvokeExtensionTests {
    private func makeContext(_ source: String) throws -> CompilationContext {
        let path = "nullable-structural-invoke.kt"
        let ctx = makeCompilationContext(
            inputs: [path], moduleName: "NullableStructuralInvoke", outputPath: "unused.kir",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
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
