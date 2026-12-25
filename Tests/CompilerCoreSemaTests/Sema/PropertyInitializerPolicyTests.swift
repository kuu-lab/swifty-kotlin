@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct PropertyInitializationLeanTests {
    @Test func ordinaryExtensionInitializersHaveNoBackingField() throws {
        let source = """
        class Box
        val Box.top: Int = 1
        var Box.write: Int = 2
        class Holder {
            val Box.member: Int = 3
            var Box.rw: Int = 4
        }
        """
        let code = "KSWIFTK-SEMA-EXTENSION-PROPERTY-INITIALIZER"
        let ctx = try semaContext(
            from: source,
            expecting: [.error(code, containing: "no backing field", count: 4)],
            includeStdlib: false
        )
        let diagnostics = ctx.errorDiagnostics.filter { $0.code == code }
        #expect(diagnostics.count == 4)
        let bytes = Array(source.utf8)
        let ranges = try diagnostics.map { try #require($0.primaryRange) }
        #expect(ranges.map {
            String(decoding: bytes[$0.start.offset..<$0.end.offset], as: UTF8.self)
        } == ["1", "2", "3", "4"])
    }

    @Test func ordinaryComputedExtensionsAndStoredCompanionExtensionsRemainValid() throws {
        _ = try semaContext(from: """
        class Box
        val Box.read: Int get() = 1
        class Holder {
            var stored = 3
            var Box.rw: Int get() = stored
                set(value) { stored = value }
        }
        interface Face { val Box.abstractValue: Int }
        abstract class Abstract { abstract val Box.abstractValue: Int }
        companion val Box.stored: Int = 7
        @Suppress("EXTENSION_PROPERTY_WITH_BACKING_FIELD")
        val Box.suppressed: Int = 8
        """, includeStdlib: false)
    }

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
