#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func labeledDestructuringLoopsHandleBreakContinueAndFinally(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                var sum = 0
                var finalized = 0
                outer@ for ((index, value) in listOf(10, 20, 30).withIndex()) {
                    for (j in 1..2) {
                        try {
                            if (index == 0) continue@outer
                            if (index == 2) break@outer
                            sum += value + j
                        } finally {
                            finalized += 1
                        }
                    }
                }
                println(sum)
                println(finalized)

                var mapValue = 0
                entries@ for ((key, value) in mapOf(4 to 5, 6 to 7)) {
                    for (j in 1..2) {
                        if (key == 4) continue@entries
                        mapValue += value
                        break@entries
                    }
                }
                println(mapValue)

                var arraySum = 0
                numbers@ for ((index, value) in arrayOf(0 to 10, 1 to 20, 2 to 30)) {
                    if (index == 0) continue@numbers
                    if (index == 2) break@numbers
                    arraySum += value
                }
                println(arraySum)
            }
            """, expected: "43\n4\n7\n20\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func lambdaLiteralsUseInvokeDynamicAndKeepLambdaSemantics() throws {
        try withWorkspace { root in
            let result = try compile("""
            fun constant(): () -> Int = { 5 }
            fun addBy(amount: Int): (Int) -> Int = { it + amount }
            fun unitAction(): () -> Unit = { println("unit") }
            fun main() {
                val doubled = { x: Int -> x * 2 }
                println(doubled(3))
                println(constant() === constant())
                val add = addBy(4)
                println(add(3))
                println(addBy(4) === addBy(4))
                val action = unitAction()
                action()
            }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let jar = root.appendingPathComponent("hello.jar")
            let listing = try jvmTool("jar", ["tf", jar.path], root: root).stdout
            #expect(!listing.contains("$Lambda"))

            let bytecode = try jvmTool("javap", ["-p", "-v", "-cp", jar.path, "HelloKt"], root: root).stdout
            #expect(bytecode.contains("InvokeDynamic"))
            #expect(bytecode.contains("BootstrapMethods"))
            #expect(bytecode.contains("java/lang/invoke/LambdaMetafactory.metafactory"))

            try #"""
            public class InspectLambda {
                public static void main(String[] args) {
                    Object lambda = HelloKt.constant();
                    System.out.println(lambda.getClass().isSynthetic());
                }
            }
            """#.write(to: root.appendingPathComponent("InspectLambda.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar.path, "InspectLambda.java"], root: root)
            let reflection = try java(["-cp", root.path + ":" + jar.path, "InspectLambda"])
            #expect(reflection.stdout == "true\n")

            let execution = try java(["-jar", jar.path])
            #expect(execution.stdout == "6\ntrue\n7\nfalse\nunit\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
