@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct PropertyInitializationLeanTests {
    @Test func reportsInitializationAndExtensionDiagnosticsInSourceOrder() throws {
        let source = """
        internal var stored: Int
        internal var Int.computed: Int
            get() = 1
        """
        let ctx = try semaContext(
            from: source,
            expecting: [
                .error("KSWIFTK-SEMA-0424", containing: "property must be initialized."),
                .error("KSWIFTK-SEMA-0425", containing: "extension property must have accessors or be abstract."),
            ],
            includeStdlib: false
        )

        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.map(\.code) == ["KSWIFTK-SEMA-0424", "KSWIFTK-SEMA-0425"])
        let keywordRange = try #require(diagnostics.first?.primaryRange)
        let declarationRange = try #require(diagnostics.last?.primaryRange)
        let bytes = Array(source.utf8)
        #expect(String(decoding: bytes[keywordRange.start.offset..<keywordRange.end.offset], as: UTF8.self) == "var")
        #expect(declarationRange.start.offset == "internal var stored: Int\n".utf8.count)
        #expect(declarationRange.end.offset == source.utf8.count)
    }

}

@Suite
struct InferredPropertyPrecheckLeanTests {


    @Test func inferredNonNullNothingPropertiesRequireAnExplicitType() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KProperty
        fun bottom(): Nothing = null!!
        fun stop(e: Throwable): Nothing = throw e
        val top = bottom()
        var topVar = bottom()
        val topGetter get() = bottom()
        private val privateTop = bottom()
        class C(e: Throwable) {
          val member = stop(e)
          var memberVar = stop(e)
          val computed get() = bottom()
          private val hidden = stop(e)
        }
        val String.extension get() = bottom()
        fun anonymous(e: Throwable) = object { val item = stop(e) }
        class D { operator fun getValue(thisRef: Any?, prop: KProperty<*>): Nothing = bottom() }
        val delegated by D()
        fun localClass() { class Local { val item = bottom() } }
        """, expecting: [.error("KSWIFTK-SEMA-IMPLICIT-NOTHING-PROPERTY", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-IMPLICIT-NOTHING-PROPERTY" }.count == 12)
    }

    @Test func allowsExplicitNullableLocalAndOverriddenNothingProperties() throws {
        _ = try semaContext(from: """
        fun stop(e: Throwable): Nothing = throw e
        interface I { val x: String }
        class C(private val e: Throwable): I { override val x get() = stop(e) }
        val explicit: Nothing get() = null!!
        val nullable = null
        fun local(e: Throwable) { val a = stop(e) }
        """, includeStdlib: false)
        _ = try semaContext(from: """
        @file:Suppress("IMPLICIT_NOTHING_PROPERTY_TYPE")
        fun bottom(): Nothing = null!!
        val top = bottom()
        class C { val member get() = bottom() }
        """, includeStdlib: false)
    }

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

@Suite
struct ValPropertyInitializationLeanTests {
    @Test
    func distinctLoopLabelsKeepTheirOwnInitializationPaths() throws {
        _ = try semaContext(
            from: """
            class Box(flag: Boolean) {
                val common: Int
                val partial: Int
                init {
                    outer@ while (true) {
                        inner@ while (true) {
                            if (flag) {
                                common = 1
                                break@outer
                            }
                            partial = 2
                            break@inner
                        }
                        common = 3
                        break@outer
                    }
                    val snapshot = common
                    partial = 4
                }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0014", containing: "Val cannot be reassigned")],
            includeStdlib: false
        )
    }

    @Test
    func largeOverlappingBranchesPreservePossibleAndDefiniteFields() throws {
        let properties = (0 ..< 130).map { "val field\($0): Int" }.joined(separator: "\n")
        let firstBranch = (0 ... 64).map { "field\($0) = 1" }.joined(separator: "\n")
        let secondBranch = (64 ..< 130).map { "field\($0) = 2" }.joined(separator: "\n")
        _ = try semaContext(
            from: """
            class Box(flag: Boolean, failure: Throwable) {
                \(properties)
                init {
                    if (flag) {
                        \(firstBranch)
                    } else {
                        \(secondBranch)
                    }
                    val common = field64
                    val partial = field129
                    field129 = 3
                    throw failure
                }
            }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0031", containing: "'field129'"),
                .error("KSWIFTK-SEMA-0014", containing: "Val cannot be reassigned"),
            ],
            includeStdlib: false
        )
    }
}
