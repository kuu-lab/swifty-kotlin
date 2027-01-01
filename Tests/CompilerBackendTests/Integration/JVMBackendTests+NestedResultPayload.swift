#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func nestedResultPayloadKeepsNominalSuccessBoundary(mode: EmitMode) throws {
        let source = """
        fun main() {
            val boom = IllegalArgumentException("inner")
            val inner = Result.failure<Int>(boom)
            val outer = Result.success(inner)
            println(outer.isSuccess)
            try {
                val unwrapped = outer.getOrThrow()
                println(unwrapped.isFailure)
                println(unwrapped.exceptionOrNull() === boom)
            } catch (e: Throwable) {
                println("outer unexpectedly failed")
            }
            val a = Result.success(Result.success<Int?>(null))
            println(a.isSuccess)
            println(a.getOrThrow().isSuccess)
            println(a.getOrThrow().getOrThrow())
            val b = Result.success(Result.success(Result.success(42)))
            println(b.isSuccess)
            println(b.getOrThrow().isSuccess)
            println(b.getOrThrow().getOrThrow().getOrThrow())
            val explicitAny = Result.success<Any?>(Result.success(42))
            println(explicitAny.getOrThrow().toString())
            println(Result.success(7).getOrThrow())
            println(Result.failure<Int>(boom).exceptionOrNull() === boom)
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let classpath = runtime.components(separatedBy: ":")
            let expected = "true\ntrue\ntrue\ntrue\ntrue\nnull\ntrue\ntrue\n42\nSuccess(42)\n7\ntrue\n"
            try assertJVMOutputInWorkspace(
                source, root: root, expected: expected, mode: mode,
                classpath: classpath, useJarLauncher: false
            )
            let compiled = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func nestedResultPayloadDoesNotAlterUserNamesake(mode: EmitMode) throws {
        let source = """
        package fixture
        class Result(val value: Int) {
            val isSuccess: Boolean get() = false
            fun getOrThrow(): Int = value + 1
            companion object { fun success(value: Int): Result = Result(value) }
        }
        fun main() {
            val local = Result.success(8)
            println(local.isSuccess)
            println(local.getOrThrow())
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(
                source, root: root, expected: "false\n9\n", mode: mode,
                classpath: runtime.components(separatedBy: ":"),
                mainClass: "fixture.HelloKt", useJarLauncher: false
            )
        }
    }
}
#endif
