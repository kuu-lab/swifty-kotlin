@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedInvariantExtensionReceiverTests {
    private static let declarations = """
    class Cell<T>(val value: T)
    class Pack<T>(val payload: T)
    class Cov<out T>(val payload: T)
    fun <T> Cell<Pack<T>>.invariantRead(): T = value.payload
    fun <T> Cell<Pack<out T>>.projectedRead(): T = value.payload
    fun <T> Cell<Pack<in T>>.consume(sample: T): Any? = value.payload
    fun <T> Cell<Cov<T>>.covariantRead(): T = value.payload
    """

    @Test(arguments: [
        "fun use(cell: Cell<Pack<out String>>): String = cell.invariantRead()",
        "fun use(cell: Cell<Pack<in String>>): Any? = cell.invariantRead()",
        "fun use(cell: Cell<Pack<*>>): Any? = cell.invariantRead()",
        "fun use(cell: Cell<Pack<String>>): String = cell.projectedRead()",
        "fun use(cell: Cell<Pack<String>>): Any? = cell.consume(\"sample\")",
    ])
    func nestedProjectionDoesNotDisappearFromInvariantReceiver(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0002"])
    }

    @Test
    func equivalentNestedProjectionAndDeclarationVarianceStillResolve() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun exact(cell: Cell<Pack<String>>): String = cell.invariantRead()
        fun out(cell: Cell<Pack<out String>>): String = cell.projectedRead()
        fun inWrite(cell: Cell<Pack<in String>>): Any? = cell.consume("sample")
        fun star(cell: Cell<Pack<*>>): Any? = cell.projectedRead()
        fun redundant(cell: Cell<Cov<out String>>): String = cell.covariantRead()
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }

    @Test
    func applicableProjectedReceiverWinsAgainstInapplicableInvariantOverload() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun <T> Cell<Pack<T>>.choose(): String = "invariant"
        fun Cell<Pack<out String>>.choose(label: String = "projected"): String = label
        fun use(cell: Cell<Pack<out String>>): String = cell.choose()
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let choose = ctx.interner.intern("choose")
        let parameterCounts = sema.bindings.callBindings.values.compactMap { binding -> Int? in
            guard sema.symbols.symbol(binding.chosenCallee)?.name == choose else { return nil }
            return sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.count
        }
        #expect(parameterCounts == [1])
    }
}
