@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FixedPlatformArgumentConstraintTests {
    private let javaAtomic = "import java.util.concurrent.atomic.AtomicReference\n"

    private func constructorBinding(in ctx: CompilationContext) throws -> CallBinding {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let constructors = sema.bindings.callBindings.compactMap { expr, binding -> CallBinding? in
            guard isUserSourceExpr(expr, in: ctx),
                  case .call = ast.arena.expr(expr),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.kind == .constructor,
                  symbol.fqName.map(ctx.interner.resolve) == [
                      "java", "util", "concurrent", "atomic", "AtomicReference", "<init>"
                  ]
            else { return nil }
            return binding
        }
        #expect(constructors.count == 1)
        return try #require(constructors.first)
    }

    @Test
    func explicitConstructorKeepsFixedTypeWhileAdmittingNull() throws {
        let ctx = try semaContext(from: javaAtomic + """
            fun make() {
                val ref = AtomicReference<Any>(null)
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ctor = try constructorBinding(in: ctx)
        #expect(ctor.substitutedTypeArguments == [sema.types.anyType])
    }

    @Test
    func invariantReceiverAdmitsNullAfterIndependentValidConstruction() throws {
        // This constructor has a non-null argument and must succeed
        // independently; a nullable setter failure cannot be a cascade.
        let ctx = try semaContext(from: javaAtomic + """
            fun use() {
                val ref: AtomicReference<Any> = AtomicReference<Any>("seed")
                ref.set(null)
                val value: Any? = ref.get()
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ctor = try constructorBinding(in: ctx)
        #expect(ctor.substitutedTypeArguments == [sema.types.anyType])
        for name in ["set", "get"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == [
                "java", "util", "concurrent", "atomic", "AtomicReference", name
            ])
            #expect(binding.substitutedTypeArguments == [sema.types.anyType])
            if name == "get" {
                let type = try #require(sema.bindings.exprType(for: call))
                #expect(sema.types.nullability(of: type) == .platformType)
            }
        }
    }

    @Test
    func uninferredFlexibleVariableStillTakesNullableLowerBound() throws {
        let ctx = try semaContext(from: javaAtomic + """
            fun infer() {
                val ref = AtomicReference(null)
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ctor = try constructorBinding(in: ctx)
        #expect(ctor.substitutedTypeArguments == [sema.types.nullableNothingType])
    }

    @Test(arguments: [
        "AtomicReference<String>(42)",
        "kotlin.concurrent.AtomicReference<Any>(null)",
        "Strict<Any>(null)",
    ])
    func fixedIncompatibleOrStrictConstructorStillRejected(expression: String) throws {
        let source = javaAtomic + """
            class Strict<T>(value: T)
            fun invalid() {
                val ref = \(expression)
            }
            """
        let ctx = makeCompilationContext(inputs: ["strict.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "strict.kt", contents: Data(source.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(expression) should remain inapplicable")
    }

    @Test
    func projectedReceiverDoesNotGainWritableConcreteType() throws {
        let source = javaAtomic + """
            fun invalid(ref: AtomicReference<out String>) {
                ref.set("value")
            }
            """
        let ctx = makeCompilationContext(inputs: ["projected.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "projected.kt", contents: Data(source.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "The projected receiver must not become a writable String slot")
    }

    @Test
    func strictReceiverStillRejectsNull() throws {
        let source = """
            class Strict<T>(value: T) {
                fun write(newValue: T): Unit {}
            }
            fun invalid(ref: Strict<Any>) {
                ref.write(null)
            }
            """
        let ctx = makeCompilationContext(inputs: ["strict-receiver.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "strict-receiver.kt", contents: Data(source.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "A fixed Kotlin T is not nullable")
    }
}
