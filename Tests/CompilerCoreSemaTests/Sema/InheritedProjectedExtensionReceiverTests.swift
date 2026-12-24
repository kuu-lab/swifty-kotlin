@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InheritedProjectedExtensionReceiverTests {
    private static let declarations = """
    open class Base<T>(val value: T)
    open class Derived<T>(value: T) : Base<T>(value)
    class Descendant<T>(value: T) : Derived<T>(value)
    class Wrapped<T>(value: T) : Base<Box<T>>(Box(value))
    class Bounded<T : CharSequence>(value: T) : Base<T>(value)
    class Fixed<T>(value: String) : Base<String>(value)
    class Box<T>(val payload: T)
    fun <T> Base<T>.snapshot(): Base<T> = this
    fun <T> Base<T>.accept(value: T): T = value
    fun <T> Base<T>.merge(other: Base<T>): Base<T> = other
    """

    @Test(arguments: [
        "fun use(box: Derived<out String>): Base<String> = box.snapshot()",
        "fun use(box: Derived<in String>): Base<String> = box.snapshot()",
        "fun use(box: Derived<*>): Base<Any?> = box.snapshot()",
        "fun use(box: Derived<out String>?): Base<String>? = box?.snapshot()",
        "fun use(box: Descendant<out String>): Base<String> = box.snapshot()",
        "fun use(box: Wrapped<out String>): Base<Box<String>> = box.snapshot()",
    ])
    func invariantResultCannotEraseCaptureWhileLiftingReceiver(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"])
    }

    @Test(arguments: [
        "fun use(box: Derived<out String>): Base<String> = box.snapshot<String>()",
        "fun use(a: Derived<out String>, b: Derived<out String>): Base<out String> = a.merge(b.snapshot())",
    ])
    func inheritedCaptureIsNotExplicitOrShared(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test
    func liftingPreservesProjectedReadsWritesAndFixedArguments() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun projected(box: Derived<out String>): Base<out String> = box.snapshot()
        fun nullable(box: Derived<out String>?): Base<out String>? = box?.snapshot()
        fun inWrite(box: Derived<in String>): Any? = box.accept("value")
        fun starRead(box: Derived<*>): Any? = box.snapshot().value
        fun boundedRead(box: Bounded<*>): CharSequence = box.snapshot().value
        fun transitiveRead(box: Descendant<out String>): String = box.snapshot().value
        fun nestedRead(box: Wrapped<out String>): String = box.snapshot().value.payload
        fun fixedRead(box: Fixed<*>): Base<String> = box.snapshot()
        fun concrete(box: Derived<String>): Base<String> = box.snapshot()
        fun <T> Base<out T>.projectedRead(): T = value
        fun explicitProjection(box: Derived<out String>): String = box.projectedRead()
        fun lexical(box: Derived<out String>): String {
            fun Derived<out String>.snapshot(): String = value
            return box.snapshot()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}
