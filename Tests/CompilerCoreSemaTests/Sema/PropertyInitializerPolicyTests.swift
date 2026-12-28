@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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
            class Box(flag: Boolean, val primary: Int) {
                val initialized: Int = primary
                val computed: Int get() = initialized
                val common: Int
                val partial: Int
                init {
                    val preserved = computed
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

@Suite
struct ValPropertyInitializationTests {
    // Keep these source strings directly usable by the Kotlin 2.3.10 oracle.
    static let accepted = [
        "class Box { val value: Int; init { TARGET = 1 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1 else TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) { TARGET = 1 } else { TARGET = 2 } } }",
        "class Box(flag: Boolean) { val value: Int; init { when (flag) { true -> TARGET = 1; false -> TARGET = 2 } } }",
        "class Box(flag: Boolean) { val value: Int; init { when { flag -> TARGET = 1; else -> TARGET = 2 } } }",
        "class Box { val value: Int; init { val x = 1 }; init { TARGET = 2 } }",
        "class Box { val value: Int; constructor() { TARGET = 1 } }",
        "class Box { val value: Int; constructor(flag: Boolean) { if (flag) TARGET = 1 else TARGET = 2 } }",
        "class Box { val value: Int; constructor() { TARGET = 1 }; constructor(x: Int) { TARGET = x } }",
        "class Box { val value: Int; constructor() : this(1) {}; constructor(x: Int) { TARGET = x } }",
        "class Box { val value: Int; constructor(x: Int) { TARGET = x }; constructor() : this(1) {} }",
        "class Box { val value: Int; init { TARGET = 1 }; constructor() {} }",
        "open class Base; class Box : Base { val value: Int; constructor() : super() { TARGET = 1 } }",
        "class Box() { val value: Int; init { TARGET = 1 }; constructor(x: Int) : this() {} }",
        "class Box { var value: Int = 0; init { TARGET = 1; TARGET = 2 }; constructor() { TARGET = 3 } }",
        "class Box { val value: Int; val other: Int; init { TARGET = 1; this.other = 2 } }",
        "class Box { val value: Int = 0; init { var value = 1; value = 2 } }",
        "class Box(flag: Boolean, failure: Throwable) { val value: Int; init { if (flag) { TARGET = 1; throw failure }; TARGET = 2 } }",
        "class Box { val value: Int; constructor(flag: Boolean) { if (flag) { TARGET = 1; return }; TARGET = 2 } }",
        "class Box { val value: Int; init { while (true) { TARGET = 1; break } } }",
        "class Box { val value: Int; init { do { TARGET = 1 } while (false) } }",
        "class Box { val value: Int; init { outer@ while (true) { while (true) { TARGET = 1; break@outer }; TARGET = 2 } } }",
        "class Box { val value: Int; init { try {} finally { TARGET = 1 } } }",
        "class Box { val value: Int; init { while (false) { TARGET = 1 }; TARGET = 2 } }",
        "class Box { val value: Int get() = field; init { TARGET = 1 } }",
        "class Box { val value: Int; init { var x = 0; val f = { x = 1 }; TARGET = x } }",
        "fun make() { class Box { val value: Int; init { TARGET = 1 } } }",
        "object Box { val value: Int; init { TARGET = 1 } }",
    ]

    static let rejected = [
        "class Box { val value: Int = 0; init { TARGET = 2 } }",
        "class Box { val value: Int; init { TARGET = 1; TARGET = 2 } }",
        "class Box { val value: Int; init { TARGET = 1 }; init { TARGET = 2 } }",
        "class Box(val value: Int) { init { TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1; TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1 else TARGET = 2; TARGET = 3 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) { TARGET = 1; TARGET = 2 } else TARGET = 3 } }",
        "class Box(flag: Boolean) { val value: Int; init { when (flag) { true -> TARGET = 1; false -> TARGET = 2 }; TARGET = 3 } }",
        "class Box(flag: Boolean) { val value: Int; init { if (flag) TARGET = 1 }; init { TARGET = 2 } }",
        "class Box { val value: Int = 0; constructor() { TARGET = 1 } }",
        "class Box { val value: Int; constructor() { TARGET = 1; TARGET = 2 } }",
        "class Box { val value: Int; init { TARGET = 1 }; constructor() { TARGET = 2 } }",
        "class Box() { val value: Int; init { TARGET = 1 }; constructor(x: Int) : this() { TARGET = x } }",
        "class Box { val value: Int; constructor() : this(1) { TARGET = 2 }; constructor(x: Int) { TARGET = x } }",
        "class Box { val value: Int; constructor(x: Int) { TARGET = x }; constructor() : this(1) { TARGET = 2 } }",
        "class Box { val value: Int; constructor() : this(1) { TARGET = 2 }; constructor(x: Int) : this(x, true) {}; constructor(x: Int, flag: Boolean) { TARGET = x } }",
        "class Box { val value: Int; constructor() : this(true) { TARGET = 2 }; constructor(flag: Boolean) { if (flag) { TARGET = 1; return }; TARGET = 2 } }",
        "class Box(flag: Boolean) { val value: Int; init { while (flag) { TARGET = 1 } } }",
        "class Box(flag: Boolean) { val value: Int; init { do { TARGET = 1 } while (flag) } }",
        "class Box(flag: Boolean) { val value: Int; init { while (flag) { TARGET = 1; break }; TARGET = 2 } }",
        "class Box { val value: Int; init { try { TARGET = 1 } finally { TARGET = 2 } } }",
        "class Box { val value: Int; init { try { TARGET = 1 } catch (e: Throwable) { TARGET = 2 } } }",
        "class Box { val value: Int; init { val f = { TARGET = 1 }; TARGET = 2 } }",
        "class Box { val value: Int; init { fun f() { TARGET = 1 }; TARGET = 2 } }",
        "fun make() { class Box { val value: Int; init { TARGET = 1; TARGET = 2 } } }",
        "class Box { val value: Int; constructor() { TARGET = 1; return; TARGET = 2 } }",
        "class Box(failure: Throwable) { val value: Int = 0; init { throw failure; TARGET = 1 } }",
        "class Box { val value: Int = 0; init { while (false) { TARGET = 1 } } }",
        "class Box { val value: Int get() = 0; init { TARGET = 1 } }",
        "class Box { init { TARGET = 1 }; val value: Int = 2 }",
        "class Box { val value: Int; init { value = 1; this.value = 2 } }",
        "object Box { val value: Int = 0; init { TARGET = 1 } }",
        "fun make() = object { val value: Int; init { value = 1; this.value = 2 } }",
        "class Box { val value: Int get() { val field = 0; return field }; init { TARGET = 1 } }",
    ]

    @Test(arguments: accepted, ["value", "this.value", "this@Box.value"])
    func acceptsInitialization(source: String, target: String) throws {
        try check(source.replacingOccurrences(of: "TARGET", with: target), rejects: false)
    }

    @Test(arguments: rejected, ["value", "this.value", "this@Box.value"])
    func rejectsReassignment(source: String, target: String) throws {
        try check(source.replacingOccurrences(of: "TARGET", with: target), rejects: true)
    }

    @Test
    func nestedLoopsWithoutFieldWritesDoNotRevisitEveryPath() throws {
        var body = ""
        for _ in 0 ..< 22 { body = "while (flag) { \(body) }" }
        try check("class Box(flag: Boolean) { val value: Int = 0; init { \(body) } }", rejects: false)
    }

    @Test
    func nestedFinallyWithoutFieldWritesReusesEquivalentStates() throws {
        var body = ""
        for _ in 0 ..< 22 { body = "try { if (flag) throw failure } finally { \(body) }" }
        try check("class Box(flag: Boolean, failure: Throwable) { val value: Int = 0; init { \(body) } }", rejects: false)
    }

    private func check(_ source: String, rejects: Bool) throws {
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            let errors = ctx.errorDiagnostics
            if rejects {
                #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0014" }, "\(source): \(errors)")
                #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0014" || $0.code == "KSWIFTK-SEMA-0424" }, "\(source): \(errors)")
            } else {
                #expect(errors.isEmpty, "\(source): \(errors)")
            }
        }
    }
}
