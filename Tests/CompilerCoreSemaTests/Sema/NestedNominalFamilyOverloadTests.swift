@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedNominalFamilyOverloadTests {
    @Test
    func genericFactoryResultFamilyEliminatesIncompatibleExpectations() throws {
        let ctx = try semaContext(from: """
        fun <T> genericFactory(): Array<T> = null!!
        fun <T> MutableCollection<in T>.bulk(elements: Array<out T>): Boolean = true
        fun <T> MutableCollection<in T>.bulk(elements: Iterable<T>): Boolean = false
        fun <T> MutableCollection<in T>.bulk(elements: Sequence<T>): Boolean = false
        fun inferred(c: MutableCollection<Int>): Boolean = c.bulk(genericFactory())
        fun explicit(c: MutableCollection<Int>): Boolean = c.bulk(genericFactory<Int>())
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "bulk", in: ast, interner: ctx.interner)
        #expect(calls.count == 2)
        let array = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Array"].map(ctx.interner.intern)))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.parameterTypes.first)
            let parameterClass = try #require(resolveClassType(parameter, sema: sema))
            #expect(parameterClass.classSymbol == array)
            #expect(binding.substitutedTypeArguments == [sema.types.intType])
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call),
                  let nested = args.first?.expr
            else {
                Issue.record("Expected nested generic factory argument")
                continue
            }
            let nestedBinding = try #require(sema.bindings.callBinding(for: nested))
            #expect(nestedBinding.substitutedTypeArguments == [sema.types.intType])
        }
    }

    @Test
    func nominalSubtypeAndAliasStayApplicable() throws {
        _ = try semaContext(from: """
        interface Parent<T>
        class Child<T> : Parent<T>
        class Other<T>
        class Receiver
        typealias ParentAlias<T> = Parent<T>
        fun <T> childFactory(): Child<T> = null!!
        fun Receiver.choose(value: ParentAlias<String>): String = "parent"
        fun Receiver.choose(value: Other<String>): String = "other"
        fun inferred(r: Receiver): String = r.choose(childFactory())
        fun explicit(r: Receiver): String = r.choose(childFactory<String>())
        """, includeStdlib: false)
    }

    @Test
    func sameNominalFamilyAndUncertainNestedDeclarationRemainAmbiguous() throws {
        _ = try semaContext(from: """
        class Receiver
        fun <T> genericFactory(): Array<T> = null!!
        fun Receiver.choose(value: Array<Int>): String = "int"
        fun Receiver.choose(value: Array<String>): String = "string"
        fun ambiguous(r: Receiver) = r.choose(genericFactory())
        """, expecting: [.error("KSWIFTK-SEMA-0003"), .error("KSWIFTK-SEMA-INFER")], includeStdlib: false)
        _ = try semaContext(from: """
        class A<T>
        class B<T>
        class Receiver
        fun <T> genericFactory(x: Int = 0): A<T> = null!!
        fun <T> genericFactory(x: String = ""): B<T> = null!!
        fun Receiver.choose(value: A<Int>): String = "a"
        fun Receiver.choose(value: B<Int>): String = "b"
        fun ambiguous(r: Receiver) = r.choose(genericFactory())
        """, expecting: [.error("KSWIFTK-SEMA-0003"), .error("KSWIFTK-SEMA-INFER")], includeStdlib: false)
    }
}
