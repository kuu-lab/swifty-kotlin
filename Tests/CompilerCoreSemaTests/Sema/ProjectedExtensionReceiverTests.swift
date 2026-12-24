@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ProjectedExtensionReceiverTests {
    private static let declarations = """
    class Box<T>(val value: T)
    fun <T> Box<T>.snapshot(): Box<T> = this
    fun <T> Box<T>?.nullableSnapshot(): Box<T>? = this
    fun <T> Box<T>.accept(value: T): T = value
    fun <T> Box<T>.merge(other: Box<T>): Box<T> = other
    """

    @Test(arguments: [
        "fun use(box: Box<out String>): Box<String> = box.snapshot()",
        "fun use(box: Box<in String>): Box<String> = box.snapshot()",
        "fun use(box: Box<*>): Box<Any?> = box.snapshot()",
        "fun use(box: Box<out String>?): Box<String>? = box.nullableSnapshot()",
        "fun use(box: Box<out String>?): Box<String>? = box?.snapshot()",
    ])
    func invariantResultCannotExposeCapturedReceiverArgument(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"])
    }

    @Test(arguments: [
        "fun use(box: Box<out String>): Any? = box.accept(\"value\")",
        "fun use(box: Box<out String>): Box<String> = box.snapshot<String>()",
    ])
    func outCaptureCannotBeWrittenOrOverriddenByTypeArgument(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test(arguments: [
        "fun use(a: Box<out String>, b: Box<out String>): Box<out String> = a.merge(b.snapshot())",
        "fun use(a: Box<*>, b: Box<*>): Box<*> = a.merge(b.snapshot())",
    ])
    func distinctProjectedReceiversDoNotShareTheirCapture(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test
    func capturesPreserveReadableAndWritableBounds() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun readOut(box: Box<out String>): String = box.snapshot().value
        fun readIn(box: Box<in String>): Any? = box.snapshot().value
        fun readStar(box: Box<*>): Any? = box.snapshot().value
        fun writeIn(box: Box<in String>): Any? = box.accept("value")
        fun keepOut(box: Box<out String>): Box<out String> = box.snapshot()
        fun keepIn(box: Box<in String>): Box<in String> = box.snapshot()
        fun keepStar(box: Box<*>): Box<*> = box.snapshot()
        fun keepNullable(box: Box<out String>?): Box<out String>? = box.nullableSnapshot()
        fun keepInvariant(box: Box<String>): Box<String> = box.snapshot()
        fun <T> readGeneric(box: Box<out T>): T = box.snapshot().value
        fun <T> keepSharedVariable(a: Box<T>, b: Box<T>): Box<T> = a.merge(b.snapshot())
        fun readNullableElement(box: Box<out String?>): String? = box.snapshot().value
        fun <T> Box<out T>.projectedRead(): T = value
        fun useProjectedDeclaration(box: Box<out String>): String = box.projectedRead()

        class Crate<T>(val value: T) { fun read(): T = value }
        fun nominalMethod(crate: Crate<out String>): String = crate.read()

        class Bounded<T : CharSequence>(val payload: T)
        fun <T : CharSequence> Bounded<T>.snapshot(): Bounded<T> = this
        fun boundedStar(box: Bounded<*>): CharSequence = box.snapshot().payload
        fun lexical(box: Box<out String>): String {
            fun Box<out String>.snapshot(): String = value
            return box.snapshot()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}
