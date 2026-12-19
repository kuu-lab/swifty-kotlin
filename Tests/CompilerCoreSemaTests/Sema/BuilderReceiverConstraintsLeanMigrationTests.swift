@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BuilderReceiverConstraintsLeanMigrationTests {

    @Test func memberExtensionReceiverInfersOuterAndInnerTypeArguments() throws {
        let context = try semaContext(from: """
        interface Outcome<out V, out E>
        interface Scope<E> {
            fun <V> Outcome<V, E>.bind(): V
        }
        fun <V, E> binding(block: Scope<E>.() -> V): Outcome<V, E> = null as Outcome<V, E>
        fun parse(): Outcome<Int, String> = null as Outcome<Int, String>
        fun inferred() = binding { parse().bind() + 1 }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let inferred = try #require(sema.symbols.lookup(fqName: [context.interner.intern("inferred")]))
        let signature = try #require(sema.symbols.functionSignature(for: inferred))
        let outcome = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Outcome")]))
        let expected = sema.types.make(.classType(ClassType(
            classSymbol: outcome,
            args: [.invariant(sema.types.intType), .invariant(sema.types.stringType)]
        )))
        #expect(signature.returnType == expected)
    }
}
