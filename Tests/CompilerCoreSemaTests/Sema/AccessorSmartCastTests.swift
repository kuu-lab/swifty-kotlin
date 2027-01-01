#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AccessorSmartCastTests {
    @Test(arguments: [
        """
        class C(private val n: Int?) {
            val size: Int
                get() { return if (n != null) n else 0 }
        }
        """,
        """
        class C(private val n: Int?) {
            val size: Int
                get() { return if (this.n != null) this.n else 0 }
        }
        """,
        """
        class C(private val n: Int?) {
            var last: Int = 0
                set(value) { if (n != null) field = n }
        }
        """,
        """
        class C(private val n: Int?) {
            val size: () -> Int
                get() { return { if (n != null) n else 0 } }
        }
        """,
        """
        interface Sized { val size: Int }
        fun make(n: Int?): Sized = object : Sized {
            private val held: Int? = n
            override val size: Int
                get() { return if (held != null) held else 0 }
        }
        """,
        """
        class C(private val n: Any?) {
            val size: Int
                get() { return if (n is Int) n else 0 }
        }
        """,
    ])
    func stableMemberIsSmartCastInsideAccessor(source: String) throws {
        let context = try semaContext(from: source)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        """
        class C(private var n: Int?) {
            val size: Int
                get() { return if (n != null) n else 0 }
        }
        """,
        """
        open class C(open val n: Int?) {
            val size: Int
                get() { return if (n != null) n else 0 }
        }
        """,
        """
        class C {
            val n: Int?
                get() { return null }
            val size: Int
                get() { return if (n != null) n else 0 }
        }
        """,
    ])
    func unstableMemberIsNotSmartCastInsideAccessor(source: String) throws {
        let context = try semaContext(from: source, expecting: [.error(atLeast: true)])
        #expect(
            context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" },
            "\(context.diagnostics.diagnostics)"
        )
    }
}
#endif
