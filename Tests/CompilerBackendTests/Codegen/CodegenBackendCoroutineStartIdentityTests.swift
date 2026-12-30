#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct CodegenBackendCoroutineStartIdentityTests {
    @Test func bundledAndUserCoroutineStartUseTheirOwnImplementations() throws {
        try assertKotlinOutput(
            """
            import kotlinx.coroutines.CoroutineStart as BundledStart
            import kotlinx.coroutines.runBlocking

            enum class CoroutineStart {
                DEFAULT, LAZY;

                fun isLazy(): Boolean {
                    println("user body")
                    return this == DEFAULT
                }
            }

            fun main() = runBlocking {
                println(BundledStart.LAZY.isLazy)
                println(BundledStart.DEFAULT.isLazy)
                println(CoroutineStart.DEFAULT.isLazy())
                println(CoroutineStart.LAZY.isLazy())
            }
            """,
            moduleName: "CoroutineStartIdentity",
            expected: "true\nfalse\nuser body\ntrue\nuser body\nfalse\n"
        )
    }
}
#endif
