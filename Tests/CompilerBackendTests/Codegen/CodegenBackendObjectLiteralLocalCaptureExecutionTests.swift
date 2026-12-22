#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendObjectLiteralLocalCaptureExecutionTests {

    @Test
    func testObjectInApplyPropertyInitializerCapturesOuterInstance() throws {
        let source = """
        abstract class Y(val lambda: () -> Boolean) { abstract fun fun1(): Int }
        class X(initial: Int) {
            val num = initial
            val discarded: Int = 1.apply {
                object : Y({ true }) { override fun fun1(): Int = num }
            }
            val map: Int = 1.apply {
                val obj = object : Y({ true }) {
                    override fun fun1(): Int = num
                }
                if (obj.fun1() != 42) { val failure: Any? = null; failure!! }
            }
        }
        fun main() {
            val x = X(42)
            if (x.map != 1 || x.discarded != 1) { val failure: Any? = null; failure!! }
        }
        """
        try assertKotlinOutput(source, moduleName: "ObjectInApplyPropertyCapture", expected: "")
    }

    @Test(arguments: ["make", "inherited", "local"])
    func testMemberExtensionLocalNominalsCaptureInheritedDispatchOwner(_ method: String) throws {
        let source = """
        open class OBase(protected val off: Int) {
            protected fun helper(): Int = 3
        }
        class ODerived : OBase(10) {
            fun Int.make(): Int {
                val o = object {
                    fun read(): Int = off
                    fun read2(): Int = helper()
                }
                return this + o.read() + o.read2()
            }
            fun Int.inherited(): Int {
                val o = object : OBase(1) {
                    fun read(): Int = off + this@ODerived.off
                }
                return this + o.read()
            }
            fun Int.local(): Int {
                class Local { fun read(): Int = off + helper() }
                return this + Local().read()
            }
            fun use() {
                println(2.\(method)())
            }
        }
        fun main() { ODerived().use() }
        """
        try assertKotlinOutput(
            source,
            moduleName: "MemberExtensionLocalNominalDispatchOwner",
            expected: method == "inherited" ? "13\n" : "15\n"
        )
    }

}
#endif
