@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CovariantFactoryCallbackInferenceTests {
    private static let factories = """
        class Holder<out T>(val value: T)
        class Invariant<T>(val value: T)

        fun <T : Any> make(seed: T, next: (T) -> T?): Holder<T> =
            Holder(next(seed) ?: seed)
        fun make(seed: Int, offset: Int): Holder<Int> = Holder(seed + offset)
        fun <T : Any> fixed(seed: T, next: (T) -> T?): Invariant<T> =
            Invariant(next(seed) ?: seed)
        fun <T : Any> nullable(seed: T?, next: (T) -> T?): Holder<T?> = Holder(seed)
        """

    @Test
    func covariantResultDoesNotWidenCallbackInput() throws {
        _ = try semaContext(from: """
            \(Self.factories)

            fun body(seed: Int) {
                val literal: Holder<Any> = make(1) { it + 1 }
                val local: Holder<Any> = make(seed) { it + 1 }
                val longLiteral: Holder<Any> = make(1L) { it + 1 }
                val number: Holder<Number> = make(1) { it + 1 }
            }
            """, includeStdlib: false)
    }

    @Test
    func incompatibleProducerOverloadDoesNotWidenSeededCallback() throws {
        _ = try semaContext(from: """
            class Holder<out T>(val value: T)

            fun <T : Any> build(seed: T?, next: (T) -> T?): Holder<T> =
                Holder(next(seed!!) ?: seed)
            fun <T : Any> build(seedFunction: () -> T?, next: (T) -> T?): Holder<T> =
                build(seedFunction(), next)

            fun body(seed: Int) {
                val literal: Holder<Any> = build(1) { it + 1 }
                val local: Holder<Any> = build(seed) { it + 1 }
                val long: Holder<Any> = build(1L) { it + 1 }
                val explicit: Holder<Any> = build<Int>(1) { it + 1 }
                val contextual: Holder<Long> = build(1) { it + 1 }
                val producer: Holder<Int> = build(seedFunction = { 1 }) { it + 1 }
            }
            """, includeStdlib: false)
    }

    @Test
    func contextualResultStillInformsOtherArguments() throws {
        _ = try semaContext(from: """
            \(Self.factories)

            fun body(nullableSeed: Int?) {
                val invariant: Invariant<Any> = fixed(1) { value: Any -> value }
                val contextualLong: Holder<Long> = make(1) { it + 1 }
                val explicitLong: Holder<Any> = make<Long>(1) { it + 1 }
                val otherOverload: Holder<Any> = make(1, 2)
                val nullableResult: Holder<Int?> = nullable(nullableSeed) { it + 1 }
                val nullSeed: Holder<Int?> = nullable(null) { value: Int -> value + 1 }
            }
            """, includeStdlib: false)
    }

    @Test
    func incompatibleExpectedResultStillReportsError() throws {
        _ = try semaContext(from: """
            \(Self.factories)

            fun impossible(): Holder<String> = make(1) { it + 1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
    }
}
