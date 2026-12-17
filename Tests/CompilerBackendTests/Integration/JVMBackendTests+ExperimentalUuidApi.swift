#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func experimentalUuidApiConstructorMatchesRuntimeParity() throws {
        try runRuntimeParity("""
        import kotlin.uuid.ExperimentalUuidApi

        fun main() {
            val marker = ExperimentalUuidApi()
            println(marker is Annotation)
        }
        """, expected: "true\n", mode: .jvmJar)
        
    }
}
#endif
