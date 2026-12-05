import Testing

@Suite(.serialized)
struct PropertyReferenceGetDelegateExecutionTests {
    @Test func forwardTopLevelBoundUnboundAndNonDelegateReferences() throws {
        let source = """
        import kotlin.reflect.KProperty

        object TopLevelDelegate {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = "top"
        }

        class InstanceDelegate(private val value: String) {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = value
        }

        class Owner(value: String) {
            val delegated: String by InstanceDelegate(value)
            val plain: String = value
        }

        fun main() {
            val first = Owner("first")
            val second = Owner("second")
            val unbound = Owner::delegated
            val bound = first::delegated
            println(::forward.getDelegate() === TopLevelDelegate)
            println(::plainTop.getDelegate() == null)
            println(unbound.getDelegate(first) === bound.getDelegate())
            println(unbound.getDelegate(first) !== unbound.getDelegate(second))
            println(Owner::plain.getDelegate(first) == null)
        }

        val forward: String by TopLevelDelegate
        val plainTop: String = "plain"
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "PropertyReferenceGetDelegateExecution",
            allowDefaultStdlibLibrary: false,
            stdlibProfile: .minimal,
            frontendFlags: ["jobs=8", "sema-parallel", "codegen-parallel"]
        )
    }
}
