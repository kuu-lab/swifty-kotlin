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
                val duration = 30.seconds
                println(duration.plus(20.seconds).inWholeSeconds)
            }
            """, expected: "50\n", mode: .jvmJar, root: root)
        }
    }

    @Test
    func durationPlusAssignValueClassAbiMatchesKotlinc() throws {
        try withWorkspace { root in
            try runM11("""
            import kotlin.time.Duration.Companion.seconds

            fun main() {
                var duration = 30.seconds
                duration += 20.seconds
                println(duration.inWholeSeconds)
            }
            """, expected: "50\n", mode: .jvmJar, root: root)
        }
    }

    @Test
    func durationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath() throws {
        try withWorkspace { root in
            try runM11("""
            import kotlin.time.Duration
            import kotlin.time.Duration.Companion.seconds

            fun main() {
                val duration: Duration? = 30.seconds
                println(duration?.plus(20.seconds)?.inWholeSeconds)
                val absent: Duration? = null
                println(absent?.plus(20.seconds)?.inWholeSeconds)
            }
            """, expected: "50\nnull\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
