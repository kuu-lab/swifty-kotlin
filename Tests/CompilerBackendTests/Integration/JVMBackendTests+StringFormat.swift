#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func stringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val values = arrayOf<Any?>("first", "second")
                fun mutateAndReturn(): String {
                    values[0] = "mutated"
                    values[1] = "changed"
                    return "tail"
                }
                println(String.format("%s|%s|%s", *values, mutateAndReturn()))
                println(values.contentToString())
            }
            """, expected: "first|second|tail\n[mutated, changed]\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func stringCompanionFormatDoesNotCaptureUserFormatFunctions(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class Box {
                companion object {
                    fun format(format: String, vararg args: Any?): String =
                        "companion-user:" + format + ":" + args.size
                }
            }

            fun format(format: String, vararg args: Any?): String =
                "top-level-user:" + format + ":" + args.size

            fun main() {
                println(Box.format("%s", "ignored"))
                println(format("%d", "ignored"))
                println(String.format("%s", "stdlib"))
            }
            """, expected: "companion-user:%s:1\ntop-level-user:%d:1\nstdlib\n", mode: mode, root: root)
        }
    }
}
#endif
