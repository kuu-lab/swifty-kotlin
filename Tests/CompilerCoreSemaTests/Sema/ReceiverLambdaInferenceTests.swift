@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct ReceiverLambdaInferenceTests {
    private let declarations = """
        class Payload { fun marker(): Int = 1 }
        class Box<T>(val value: T) {
            fun <R> transform(f: (T) -> R): R = f(value)
        }
        fun <T, R> Box<T>.convert(f: (T) -> R): R = f(value)
        fun <T, R> Box<Box<T>>.convert(f: (T) -> R): R = f(value.value)
        """

    @Test
    func ignoresExtensionWhoseNestedReceiverDoesNotMatch() throws {
        let source = declarations + "\nfun test(box: Box<Payload>) = box.convert { it.marker() }"
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func declaredMemberSuppliesLambdaInput() throws {
        let source = declarations + "\nfun test(box: Box<Payload>): Int = box.transform { it.marker() }"
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func rejectsIncompatibleLambdaInput() throws {
        let source = declarations + "\nfun test(box: Box<Payload>) = box.convert { value: Int -> value }"
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
    }

    @Test
    func jointlyInfersRepeatedCovariantReceiverArguments() throws {
        let source = """
            open class Base { fun marker(): Int = 1 }
            class Left : Base()
            class Right : Base()
            class Product<out A, out B>(val first: A, val second: B)
            fun <T, R> Product<T, T>.inspectBoth(f: (T) -> R): R = f(first)
            fun test(product: Product<Left, Right>): Int = product.inspectBoth { it.marker() }
            """
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func jointlyInfersReceiverAndValueArgument() throws {
        let source = """
            open class Base { fun marker(): Int = 1 }
            class Left : Base()
            class Right : Base()
            class Holder<out T>(val value: T)
            fun <T, R> Holder<T>.inspectWith(other: T, f: (T) -> R): R = f(value)
            fun test(value: Holder<Left>, right: Right): Int = value.inspectWith(right) { it.marker() }
            """
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func usesTheSameReceiverBindingInLambdaParametersAndReturn() throws {
        let source = """
            open class Base
            class Left : Base()
            class Right : Base()
            class Product<out A, out B>(val first: A, val second: B)
            fun <T> Product<T, T>.inspectIdentity(f: (T) -> T): T = f(first)
            """
        _ = try semaContext(
            from: source + "\nfun test(product: Product<Left, Right>): Base = product.inspectIdentity { it }",
            includeStdlib: false
        )
        _ = try semaContext(
            from: source + """
                \nfun test(product: Product<Left, Right>): Any = product.inspectIdentity { "unrelated" }
                """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
    }

    @Test
    func propagatesReceiverTypeArgumentsThroughOrdinaryCalls() throws {
        let source = """
            // Local stand-ins keep this a pure Sema test, independent of the
            // bundled stdlib's synthetic stubs and name-based fallbacks.
            class Payload { fun marker(): Int = 1 }
            class Mapping<K, V>(val entry: Entry<K, V>) {
                class Entry<K, V>(val key: K, val value: V)
            }
            class Flow<out T>(val value: T)
            class Pair<A, B>(val first: A, val second: B)
            fun <Element, R> Iterable<Element>.reviewElements(f: (Element) -> R): R = f(iterator().next())
            fun <K, V, R> Mapping<K, V>.reviewEntries(f: (Mapping.Entry<K, V>) -> R): R = f(entry)
            fun <A, B, R> Flow<Pair<A, B>>.reviewFlow(f: (Pair<A, B>) -> R): R = f(value)
            class Nested<T>(val value: List<T>) {
                fun <R> reviewMembers(f: (List<T>) -> R): R = f(value)
            }
            fun nested(values: List<List<Int>>): Int = values.reviewElements { it[0] + 1 }
            fun nullable(values: List<String?>): Int = values.reviewElements { it?.length ?: 0 }
            fun entries(values: Mapping<String, Payload>): Int =
                values.reviewEntries { it.key.length + it.value.marker() }
            fun flow(values: Flow<Pair<String, Int>>): Int =
                values.reviewFlow { it.first.length + it.second }
            fun member(values: Nested<List<Int>>): Int =
                values.reviewMembers { it[0][0] + 1 }
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let lambdaIDs = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { _, expr in
            if case .lambdaLiteral = expr { return true }
            return false
        }
        let inputTypes = lambdaIDs.compactMap { id -> TypeID? in
            guard let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function.params.first
        }
        #expect(inputTypes.count == 5)
        #expect(inputTypes.contains(sema.types.makeNullable(sema.types.stringType)))
    }
}
