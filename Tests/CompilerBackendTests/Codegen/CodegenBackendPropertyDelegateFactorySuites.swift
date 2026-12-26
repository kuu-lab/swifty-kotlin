#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct CodegenBackendPropertyDelegateEdgeCasesTests {

    @Test
    func testCodegenCompilesLazyDelegateCapturedByNestedLambda() throws {
        let source = """
        fun main() {
            val value by lazy { 42 }
            val read = { value }
            println(read())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "LazyDelegateCapturedByNestedLambda",
            expected:
                """
                42
                """ + "\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension CodegenBackendPropertyDelegateEdgeCasesTests {
    @Test
    func testCodegenDistinguishesStdlibDelegateFactoryShapes() throws {
        let source = """
        import kotlin.properties.Delegates
        import kotlin.reflect.KProperty

        class FixedDelegate(private val value: String) {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = value
        }

        object Factory {
            fun lazy(): FixedDelegate = FixedDelegate("custom member call")
        }

        val observable = FixedDelegate("custom bare name")
        val fromName: String by observable
        val fromMember: String by Factory.lazy()

        var initializations = 0
        val fromBareLazy: Int by lazy { ++initializations }
        val fromCallLazy: Int by lazy({ ++initializations })
        var observed: Int by Delegates.observable(0) { _, old, new -> println("observed $old->$new") }
        var guarded: Int by Delegates.vetoable(1) { _, _, new -> new > 0 }
        var late: String by Delegates.notNull()

        fun main() {
            println(fromName)
            println(fromMember)
            println(fromBareLazy)
            println(fromBareLazy)
            println(fromCallLazy)
            println(fromCallLazy)
            observed = 3
            guarded = -1
            println(guarded)
            guarded = 4
            println(guarded)
            late = "ready"
            println(late)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StdlibDelegateFactoryShapes",
            expected: """
            custom bare name
            custom member call
            1
            1
            2
            2
            observed 0->3
            1
            4
            ready

            """,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }
}
#endif
