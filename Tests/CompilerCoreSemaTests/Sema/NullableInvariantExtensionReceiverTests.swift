@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableInvariantExtensionReceiverTests {
    private static let declarations = """
    class Cell<T>(val value: T)
    fun <T : Any> Cell<T?>.read(): T? = value
    """

    @Test(arguments: [
        "fun use(cell: Cell<String>): String? = cell.read()",
        "fun use(cell: Cell<out String>): String? = cell.read()",
        "fun use(cell: Cell<out String?>): String? = cell.read()",
        "fun use(cell: Cell<in String>): Any? = cell.read()",
        "fun use(cell: Cell<*>): Any? = cell.read()",
        "fun use(cell: Cell<out Nothing?>): Nothing? = cell.read()",
    ])
    func invariantNullableSlotRequiresNullInEveryPossibleArgument(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test
    func knownNullableArgumentsAndDeclaredCovarianceStillResolve() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun invariant(cell: Cell<String?>): String? = cell.read()
        fun contravariant(cell: Cell<in String?>): Any? = cell.read()
        fun <U : Any> generic(cell: Cell<U?>): U? = cell.read()

        fun <T : Any> Cell<out T?>.projected(): T? = value
        fun projected(cell: Cell<out String?>): String? = cell.projected()
        fun lexical(cell: Cell<out String?>): String? {
            fun Cell<out String?>.read(): String? = value
            return cell.read()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}
