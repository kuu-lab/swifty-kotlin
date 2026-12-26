@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ExtensionLambdaReceiverSpecificityTests {
    @Test
    func annotatedGenericSelectorKeepsViableWiderReceiverUntilLambdaRefinement() throws {
        let ctx = try semaContext(from: """
            open class Base
            class Child: Base()
            class Box<T>(val value:T)
            class Bag<T>(val value:T)
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <R> Base.choose(value: (Int)->Box<R>): R = value(1).value
            fun <R> Child.choose(value: (Int)->Bag<R>): R = value(1).value
            fun check(x: Child): String = x.choose { Box("ok") }
            fun control(x: Child): Int = x.choose { Bag(2) }
            fun named(x: Child): String = x.choose(value = { Box("named") })
            fun safe(x: Child?): String? = x?.choose { Box("safe") }
            fun typed(x: Child, value: (Int) -> Box<String>): String = x.choose(value)

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <R> Base.same(value: (Int)->Box<R>): String = "base"
            fun <R> Child.same(value: (Int)->Box<R>): Int = 2
            fun sameControl(x: Child): Int = x.same { Box("ok") }
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Base", "Child", "Base", "Base", "Base", "Child"])
    }

    @Test
    func collectionReceiverOverloadsUseOrdinarySpecificityAndLambdaRefinement() throws {
        let ctx = try semaContext(from: """
            class Box<T>(val value:T)
            class Bag<T>(val value:T)
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T,R> Iterable<T>.choose(value: (Int)->Box<R>): R = value(1).value
            fun <T,R> Collection<T>.choose(value: (Int)->Bag<R>): R = value(1).value
            fun check(x: Collection<Int>): String = x.choose { Box("ok") }
            fun control(x: Collection<Int>): Int = x.choose { Bag(2) }
            fun list(x: List<Int>): String = x.choose { Box("list") }
            fun iterable(x: Iterable<Int>): String = x.choose { Box("iterable") }
            fun <T> Iterable<T>.same(value: Int): String = "iterable"
            fun <T> Collection<T>.same(value: Int): Int = value
            fun sameCollection(x: Collection<Int>): Int = x.same(1)
            fun sameList(x: List<Int>): Int = x.same(2)
            fun sameIterable(x: Iterable<Int>): String = x.same(1)
            fun typed(x: Collection<Int>, value: (Int)->Box<String>): String = x.choose(value)
            fun safe(x: Collection<Int>?): String? = x?.choose { Box("safe") }
            fun named(x: Collection<Int>): String = x.choose(value={Box("named")})
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Iterable", "Collection", "Iterable", "Iterable", "Collection", "Collection", "Iterable", "Iterable", "Iterable", "Iterable"])
    }

    @Test
    func annotatedFixedSelectorKeepsUnrelatedResultsUntilRefinement() throws {
        let ctx = try semaContext(from: """
            open class Base
            class Child: Base()
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun Base.choose(value: (Int)->String): String = value(1)
            fun Child.choose(value: (Int)->Int): Int = value(1)
            fun check(x: Child): String = x.choose { "ok" }
            fun control(x: Child): Int = x.choose { 2 }
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> Iterable<T>.choose(value: (Int)->String): String = value(1)
            fun <T> Collection<T>.choose(value: (Int)->Int): Int = value(1)
            fun collection(x: Collection<Int>): String = x.choose { "c" }
            fun list(x: List<Int>): Int = x.choose { 3 }
            fun safe(x: List<Int>?): String? = x?.choose { "safe" }
            fun named(x: Child): String = x.choose(value={ "named" })
            fun typed(x: Child, value: (Int)->String): String = x.choose(value)
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun Base.same(value: (Int)->Any): String = "base"
            fun Child.same(value: (Int)->Int): Int = value(1)
            fun related(x: Child): Int = x.same { 4 }
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Base", "Child", "Iterable", "Collection", "Iterable", "Base", "Base", "Child"])
    }

    @Test(arguments: [
        """
        open class Base
        class Child: Base()
        fun Base.choose(value: (Int)->String): String = value(1)
        fun Child.choose(value: (Int)->Int): Int = value(1)
        fun check(x: Child): String = x.choose { "ok" }
        fun control(x: Child): Int = x.choose { 2 }
        """,
        """
        open class Base
        class Child: Base()
        class Box<T>(val value:T)
        class Bag<T>(val value:T)
        fun <R> Base.choose(value: (Int)->Box<R>): R = value(1).value
        fun <R> Child.choose(value: (Int)->Bag<R>): R = value(1).value
        fun check(x: Child): String = x.choose { Box("ok") }
        fun control(x: Child): Int = x.choose { Bag(2) }
        """,
    ])
    func unrelatedUnannotatedLambdaResultsRemainAmbiguous(source: String) throws {
        let ctx = try semaContext(
            from: source, expecting: [.error("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 2)
    }

    @Test
    func unannotatedRelatedResultStillSelectsNarrowerReceiver() throws {
        let ctx = try semaContext(from: """
            open class Base
            class Child: Base()
            fun Base.choose(value: (Int)->Any): String = "base"
            fun Child.choose(value: (Int)->Int): Int = value(1)
            fun check(x: Child): Int = x.choose { 3 }
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Child"])
    }

    private func selectedExtensionReceiverNames(_ ctx: CompilationContext) throws -> [String] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expr = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(expr) {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                let spelling = ctx.interner.resolve(name)
                return spelling == "choose" || spelling == "same" ? expr : nil
            default:
                return nil
            }
        }
        let owners = try calls.map { expr in
            let binding = try #require(sema.bindings.callBinding(for: expr))
            let receiver = try #require(sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the selected extension receiver to be nominal")
                return ""
            }
            return ctx.interner.resolve(try #require(sema.symbols.symbol(owner.classSymbol)?.name))
        }
        return owners
    }

}
