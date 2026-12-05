#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func interfaceDefaultForwardersHandleDiamondPrivateAndAbstractMethods() throws {
        try withWorkspace { root in
            let result = try compile("""
            interface Base {
                fun pick() = "base"
                fun again() = "base again"
                private fun hidden() = "private"
                fun reveal() = hidden()
            }
            interface Left : Base
            interface Right : Base { override fun pick() = "right" }
            class Diamond : Left, Right
            class Redundant : Base, Right

            interface AbstractAgain : Base { override fun again(): String }
            abstract class Pending : AbstractAgain
            class Complete : Pending() { override fun again() = "complete" }

            fun main() {
                println(Diamond().pick())
                println(Redundant().pick())
                println(Diamond().reveal())
                println(Complete().again())
            }
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let jar = root.appendingPathComponent("hello.jar")
            for name in ["Diamond", "Redundant"] {
                let generated = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, name], root: root)
                try #require(generated.exitCode == 0, "\(generated.stderr)")
                #expect(generated.stdout.contains("InterfaceMethod Right.pick:"))
                #expect(!generated.stdout.contains("InterfaceMethod Base.pick:"))
                #expect(!generated.stdout.contains("hidden("))
            }
            let pending = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, "Pending"], root: root)
            try #require(pending.exitCode == 0, "\(pending.stderr)")
            #expect(!pending.stdout.contains("again("))
            #expect(!pending.stdout.contains("hidden("))

            let execution = try java(["-jar", jar.path])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "right\nright\nprivate\ncomplete\n")
        }
    }
}
#endif
