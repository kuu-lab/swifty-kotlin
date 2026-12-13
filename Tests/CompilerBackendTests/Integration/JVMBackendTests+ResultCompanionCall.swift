#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func resultCompanionCallsPreserveCarrierAndUserShadowEvaluation() throws {
        try withWorkspace { root in
            let boxedSource = """
            fun main() {
                val success: kotlin.Result<String?> = kotlin.Result.success(null)
                println(success.isSuccess)
                val failure = kotlin.Result.failure<Int>(IllegalStateException("failure-value"))
                println(failure.isFailure)
                println(failure.exceptionOrNull()?.message)
            }
            """
            let stdlib = try m22Build(
                root: root,
                sources: [("BoxedProbe.kt", boxedSource)],
                name: "stdlib.jar",
                stdlib: true
            )
            try #require(stdlib.1 == 0, "\(stdlib.2.map(\.message))")

            let boxedBytecode = try javap([
                "-classpath", stdlib.0.path,
                "-c", "-p", "BoxedProbeKt",
            ])
            try #require(boxedBytecode.exitCode == 0, "\(boxedBytecode.stderr)")
            #expect(boxedBytecode.stdout.contains("// class kotlin/Result\n"))
            #expect(boxedBytecode.stdout.contains("// class kotlin/Result$Failure\n"))

            let boxedExecution = try java(["-cp", stdlib.0.path, "BoxedProbeKt"])
            #expect(boxedExecution.exitCode == 0, "\(boxedExecution.stderr)")
            #expect(boxedExecution.stdout == "true\ntrue\nfailure-value\n")
            #expect(boxedExecution.stderr.isEmpty)

            let source = """
            var evaluationCount = 0

            fun nextValue(): Int {
                evaluationCount += 1
                return evaluationCount
            }

            class Result private constructor(val value: Int) {
                companion object {
                    fun success(value: Int): Result = Result(value)
                }
            }

            fun main() {
                val success: kotlin.Result<String?> = kotlin.Result.success(null)
                println(success.isSuccess)
                val failure = kotlin.Result.failure<Int>(IllegalStateException("failure-value"))
                println(failure.isFailure)
                println(failure.exceptionOrNull()?.message)
                println(Result.success(nextValue()).value)
                println(evaluationCount)
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "result-companion.jar",
                classpath: [stdlib.0.path]
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let consumerBytecode = try javap([
                "-classpath", app.0.path + ":" + stdlib.0.path,
                "-c", "-p", "MainKt",
            ])
            try #require(consumerBytecode.exitCode == 0, "\(consumerBytecode.stderr)")
            #expect(consumerBytecode.stdout.contains("ResultKt.createFailure"))
            #expect(!consumerBytecode.stdout.contains("\"box-impl\""))

            let execution = try java(["-cp", app.0.path + ":" + stdlib.0.path, "MainKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\nfailure-value\n1\n1\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
