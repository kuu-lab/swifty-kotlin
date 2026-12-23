@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StructuredProjectedExtensionReceiverTests {
    private static let declarations = """
    open class Cell<T>(val value: T)
    class Derived<T>(value: T) : Cell<T>(value)
    class Pack<T>(val payload: T)
    fun <T> Cell<Pack<T>>.snapshot(): Cell<Pack<T>> = this
    fun <T> Cell<Pack<T>>.read(): T = value.payload
    fun <T> Cell<out Pack<T>>.projectedRead(): T = value.payload
    fun <T> Cell<Pack<out T>>.nestedRead(): T = value.payload
    """

    @Test(arguments: [
        ("fun use(cell: Cell<out Pack<String>>): Cell<Pack<String>> = cell.snapshot()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<out Pack<String>>): String = cell.read()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<out Pack<String>>): String = cell.read<String>()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<in Pack<String>>): String = cell.read()", "KSWIFTK-SEMA-0002"),
        ("fun use(cell: Derived<out Pack<String>>): String = cell.read()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<out Pack<String>>?): String? = cell?.read()", "KSWIFTK-TYPE-0001"),
    ])
    func structuredInvariantReceiverCannotUseProjectionAsEquality(_ declaration: String, _ diagnostic: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == [diagnostic])
    }

    @Test
    func ordinaryAndExplicitlyProjectedReceiversStillResolve() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun <T> ordinary(cell: Cell<Pack<T>>): T = cell.read()
        fun derived(cell: Derived<Pack<String>>): String = cell.read()
        fun projected(cell: Cell<out Pack<String>>): String = cell.projectedRead()
        fun nestedProjected(cell: Cell<Pack<out String>>): String = cell.nestedRead()
        fun independent(a: Cell<Pack<String>>, b: Cell<out Pack<String>>): String =
            a.read() + b.projectedRead()
        fun lexical(cell: Cell<out Pack<String>>): String {
            fun Cell<out Pack<String>>.read(): String = value.payload
            return cell.read()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}
