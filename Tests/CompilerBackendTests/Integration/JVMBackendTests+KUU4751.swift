#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func durationPlusValueClassAbiMatchesKotlinc() throws {
        try withWorkspace { root in
            try runM11("""
            import kotlin.time.Duration.Companion.seconds

            fun main() {
                val duration = 30.seconds.plus(20.seconds)
                println(duration.inWholeSeconds)
            }
            """, expected: "50\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
