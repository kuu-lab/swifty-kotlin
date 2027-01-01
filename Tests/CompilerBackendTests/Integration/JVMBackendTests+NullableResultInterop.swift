#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func nullableResultInteropPreservesAbsentAndSuccessfulNull() throws {
        let runtime = try m11Runtime().split(separator: ":").map(String.init)
        let provider = """
        package interop

        fun nullableResult(present: Boolean): Result<Int>? = if (present) Result.success(42) else null
        fun directResult(): Result<Int> = Result.success(42)
        fun nullablePayload(present: Boolean): Result<String?>? = if (present) Result.success(null) else null
        fun failedResult(problem: Throwable): Result<Int>? = Result.failure(problem)
        fun echoResult(input: Result<Int>?): Result<Int>? = input
        fun promote(value: Result<Int>): Result<Int>? = value
        fun local(present: Boolean): Result<Int>? {
            var answer: Result<Int>? = null
            if (present) answer = Result.success(27)
            return answer
        }
        fun ordinary(present: Boolean): String? = if (present) "present" else null
        fun chained(): Result<Int>? = echoResult(Result.success(19))
        fun throughWhen(value: Int): Result<String?>? = when (value) {
            1 -> Result.success(null)
            2 -> Result.success("word")
            else -> null
        }
        fun throughTry(fail: Boolean): Result<String?>? = try {
            if (fail) throw IllegalStateException("failed")
            Result.success(null)
        } catch (e: IllegalStateException) {
            null
        }
        """
        let consumer = """
        package checks
        import interop.*

        fun main() {
            println(nullableResult(true)?.getOrThrow())
            println(nullableResult(false)?.getOrThrow())
            println(directResult().getOrThrow())
            val success = nullablePayload(true)
            println(success != null)
            println(success?.getOrThrow())
            println(nullablePayload(false) == null)
            val problem = IllegalStateException("broken")
            println(failedResult(problem)?.exceptionOrNull() === problem)
            println(echoResult(nullableResult(true))?.getOrThrow())
            println(echoResult(null)?.getOrThrow())
            println(echoResult(Result.success(7))?.getOrThrow())
            println(promote(Result.success(91))?.getOrThrow())
            println(local(true)?.getOrThrow())
            println(local(false)?.getOrThrow())
            println(ordinary(true))
            println(ordinary(false))
            println(chained()?.getOrThrow())
            println(throughWhen(1) != null)
            println(throughWhen(2)?.getOrThrow())
            println(throughWhen(3) == null)
            try {
                failedResult(problem)?.getOrThrow()
            } catch (caught: Throwable) {
                println(caught === problem)
            }
            println(throughTry(false) != null)
            println(throughTry(true) == null)
        }
        """
        let expected = """
        42
        null
        42
        true
        null
        true
        true
        42
        null
        7
        91
        27
        null
        present
        null
        19
        true
        word
        true
        true
        true
        true

        """

        try withWorkspace { root in
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar").path
            let client = root.appendingPathComponent("consumer.jar").path
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let caller = try jvmTool("kotlinc", ["Consumer.kt", "-classpath", library, "-d", client], root: root)
            try #require(caller.exitCode == 0, "\(caller.stderr)")
            func runClient(_ providerPath: String) throws {
                let path = ([client, providerPath] + runtime).joined(separator: ":")
                let result = try java(["-cp", path, "checks.ConsumerKt"])
                try #require(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
            }
            try runClient(library)
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let suffix = mode == .jvmJar ? ".jar" : "-classes"
                let (output, exit, diagnostics) = try m22Build(
                    root: root, sources: [("Provider.kt", provider)],
                    name: "generated-provider" + suffix, mode: mode, classpath: runtime
                )
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let dump = try javap(["-s", "-classpath", output.path, "interop.ProviderKt"])
                try #require(dump.exitCode == 0, "\(dump.stderr)")
                #expect(dump.stdout.contains("descriptor: (Z)Lkotlin/Result;"))
                #expect(dump.stdout.contains("descriptor: (Lkotlin/Result;)Lkotlin/Result;"))
                #expect(dump.stdout.contains("descriptor: ()Ljava/lang/Object;"))
                try runClient(output.path)
                try assertJVMAppOutput(
                    root: root, sources: [("Consumer.kt", consumer)], name: "generated-client" + suffix,
                    mode: mode, classpath: [library] + runtime, mainClass: "checks.ConsumerKt", expected: expected
                )
            }
        }
    }
}
#endif
