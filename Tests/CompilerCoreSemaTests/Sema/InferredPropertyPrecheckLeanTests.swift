@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InferredPropertyPrecheckLeanTests {

    @Test(arguments: [true, false])
    func preservesInferredTypesAcrossFileOrders(consumerFirst: Bool) throws {
        let consumer = """
        package sample

        fun fromExtension(receiver: Receiver): Int = receiver.extensionValue
        fun fromGetter(): Int = getterValue
        fun fromInitializer(): Int = initializedValue
        fun fromDelegate(): Int = delegatedValue
        fun fromNull(): Nothing? = nullValue
        """
        let declarations = """
        package sample

        class Receiver(val number: Int)
        val Receiver.extensionValue get() = this.number
        val getterValue get() = 7
        var initializedValue = 11
            private set
        val delegatedValue by lazy { 13 }
        val nullValue = null

        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(private val value: T) : Lazy<T> {
            override fun getValue(thisRef: Any?, property: Any?): T = value
        }
        fun <T> lazy(initializer: () -> T): Lazy<T> = LazyImpl(initializer())
        """
        let ctx = try semaContext(
            from: consumerFirst ? [consumer, declarations] : [declarations, consumer],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        for (name, expected) in [
            ("extensionValue", sema.types.intType),
            ("getterValue", sema.types.intType),
            ("initializedValue", sema.types.intType),
            ("delegatedValue", sema.types.intType),
            ("nullValue", sema.types.nullableNothingType),
        ] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["sample", name].map(ctx.interner.intern)))
            #expect(sema.symbols.propertyType(for: symbol) == expected, "\(name)")
        }
    }

}
