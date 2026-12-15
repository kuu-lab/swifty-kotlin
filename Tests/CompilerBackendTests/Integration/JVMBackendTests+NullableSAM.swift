#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func nullableSAMConversionsPreserveNullAndEvaluateOnce(mode: EmitMode) throws {
        try assertJVMOutput(
            """
        fun interface Action { fun run() }
        var reads = 0
        var calls = 0
        fun create(present: Boolean): (() -> Unit)? {
            reads++
            return if (present) ({ calls++ }) else null
        }
        fun accept(action: Action?): Boolean { action?.run(); return action == null }
        fun main() {
            println(accept(create(false)))
            println(accept(create(true)))
            val absent: (() -> Unit)? = null
            val present: (() -> Unit)? = { calls += 2 }
            val direct: () -> Unit = { calls += 4 }
            println(accept(absent))
            println(accept(present))
            println(accept(direct))
            println(accept(null))
            println(accept { calls += 8 })
            println(reads)
            println(calls)
        }
        """,
            expected: "true\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\n2\n15\n",
            mode: mode,
            useJarLauncher: false
        )
    }
}
#endif
