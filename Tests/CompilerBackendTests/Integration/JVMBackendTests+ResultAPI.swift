#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func resultApiCompilesAndRunsAgainstBundledJvmStdlib() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let library = try ownStdlibLibrary()

            let source = """
            fun widened(value: Result<Int>): Any = value.getOrDefault("fallback")
            fun successNull(value: Result<Int?>): Int? = value.getOrDefault(-2)
            fun nullable(value: Result<Int>?): Int? = value?.getOrDefault(-4)
            fun recoverWidened(value: Result<Int>): Result<Any> = value.recover { "recovered" }
            fun namedFallback(error: Throwable): String = "caught:" + error.message
            fun nonLocalElse(value: Result<Int>): Int {
                value.getOrElse { return 17 }
                return 31
            }
            fun main() {
                val failure = runCatching { 1 / 0 }
                println(failure.isFailure)
                println(failure.exceptionOrNull() != null)
                println(Result.success(1).getOrNull())
                println(Result.success(1).getOrDefault(-1))
                println(widened(Result.success(7)))
                println(widened(Result.failure(IllegalStateException("fallback branch"))))
                println(successNull(Result.success<Int?>(null)))
                println(nullable(null))
                println(recoverWidened(Result.success(7)).getOrThrow())
                val failedRecovery = IllegalStateException("failed recovery")
                val recovered: Result<Any> = Result.failure<Int>(IllegalStateException("first")).recoverCatching {
                    throw failedRecovery
                }
                println(recovered.isFailure)
                println(recovered.exceptionOrNull() === failedRecovery)
                println(recoverWidened(Result.failure(IllegalStateException("recover branch"))).getOrThrow())
                println(Result.failure<Int>(IllegalStateException("failed")).getOrElse { -2 })
                val failed = Result.failure<Int>(IllegalStateException("named"))
                println(failed.getOrElse(onFailure = ::namedFallback))
                val inferredFallback: Any = failed.getOrElse { "unlabelled" }
                println(inferredFallback)
                println(nonLocalElse(failed))
                println(nonLocalElse(Result.success(1)))
                println(Result.success(7).fold<Int, Int>(onFailure = { -1 }, onSuccess = { it + 1 }))
                val mixed = failure.fold(onFailure = { "folded" }, onSuccess = { it + 1 })
                println(mixed)
                fun nonLocalFold(result: Result<Int>): Int {
                    result.fold(onFailure = { return -8 }, onSuccess = { return it + 1 })
                    return 0
                }
                println(nonLocalFold(Result.success(7)))
                println(nonLocalFold(failure))
                val observed = Result.success(7).onSuccess<Int>(action = { println(it + 100) })
                println(observed.getOrThrow())
                fun observeFailure(result: Result<Int>): Int {
                    result.onFailure { return -9 }
                    return 0
                }
                println(observeFailure(failure))
                println(observeFailure(Result.success(7)))
                println(Result.success(1).map { it + 1 }.getOrNull())
                println(failure.map { it + 1 }.isFailure)
                println(Result.success(7).map<String, Int>(transform = { "explicit:" + it }).getOrThrow())
                println(Result.success(7).mapCatching<String, Int>(transform = { "mapped:" + it }).getOrThrow())
                val mappingCause = IllegalStateException("mapping")
                val mapping: Result<String> = Result.success(7).mapCatching { throw mappingCause }
                println(mapping.exceptionOrNull() === mappingCause)
                println(Result.success(1).fold({ it + 1 }, { -3 }))
                println(failure.fold({ it + 1 }, { -3 }))
                println("hello".runCatching { length + 1 }.getOrThrow())
                println("hello".runCatching { throw RuntimeException("boom") }.isFailure)
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("ResultApi.kt", source)],
                name: mode == .jvmJar ? "result-api.jar" : "result-api-classes",
                mode: .jvmClass,
                classpath: [library.path]
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let expected = "true\ntrue\n1\n1\n7\nfallback\nnull\nnull\n7\ntrue\ntrue\nrecovered\n-2\ncaught:named\nunlabelled\n17\n31\n8\nfolded\n8\n-8\n107\n7\n-9\n0\n2\ntrue\nexplicit:7\nmapped:7\ntrue\n2\n-3\n6\ntrue\n"
            let execution = try java(["-cp", app.0.path + ":" + runtime, "ResultApiKt"])
            #expect(execution.exitCode == 0, "stderr: \(execution.stderr)")
            #expect(execution.stdout == expected)
            #expect(execution.stderr.isEmpty)

            let ownExecution = try java(["-cp", app.0.path + ":" + library.path, "ResultApiKt"])
            #expect(ownExecution.exitCode == 0, "stderr: \(ownExecution.stderr)")
            #expect(ownExecution.stdout == expected)
            #expect(ownExecution.stderr.isEmpty)

            let foreignConsumer = try jvmTool(
                "kotlinc",
                ["-no-stdlib", "-no-reflect", "-cp", library.path, "ResultApi.kt", "-d", "foreign-consumer.jar"],
                root: root
            )
            try #require(foreignConsumer.exitCode == 0, "\(foreignConsumer.stderr)")
            let foreignExecution = try java([
                "-cp", root.appendingPathComponent("foreign-consumer.jar").path + ":" + library.path, "ResultApiKt",
            ])
            #expect(foreignExecution.exitCode == 0, "stderr: \(foreignExecution.stderr)")
            #expect(foreignExecution.stdout == expected)
            #expect(foreignExecution.stderr.isEmpty)

            let consumerSource = """
            fun main() {
                println(runCatching { 42 }.getOrThrow())
                println(runCatching { throw RuntimeException("boom") }.isFailure)
            }
            """
            try consumerSource.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let minimalConsumer = try jvmTool(
                "kotlinc",
                ["-no-stdlib", "-no-reflect", "-cp", library.path, "Consumer.kt", "-d", "minimal-consumer.jar"],
                root: root
            )
            try #require(minimalConsumer.exitCode == 0, "\(minimalConsumer.stderr)")
            let consumerExecution = try java([
                "-cp", root.appendingPathComponent("minimal-consumer.jar").path + ":" + library.path, "ConsumerKt",
            ])
            #expect(consumerExecution.exitCode == 0, "stderr: \(consumerExecution.stderr)")
            #expect(consumerExecution.stdout == "42\ntrue\n")
            #expect(consumerExecution.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["ResultApi.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java([
                "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "ResultApiKt",
            ])
            #expect(reference.stdout == execution.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }
}
#endif
