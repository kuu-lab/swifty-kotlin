#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test func coroutineMemberBuilderPreservesReceiverAndArgumentOrder() throws {
        let path = "/virtual/CoroutineMemberOrder.kt"
        let source = """
        import kotlin.coroutines.*
        fun receiver(x: Continuation<String>): Continuation<String> = x
        fun argument(): String = "ok"
        fun resultReceiver(x: Result<String>): Result<String> = x
        fun <T> Result<T>.isSuccess(): Boolean = false
        fun shadow(x: Result<String>): Boolean = resultReceiver(x).isSuccess()
        fun intrinsic(x: Result<String>): Boolean = resultReceiver(x).isSuccess
        fun exercise(x: Continuation<String>) {
            receiver(x).resume(argument())
        }
        """
        let options = CompilerOptions(
            moduleName: "CoroutineMemberOrder", inputs: [path],
            outputPath: "/virtual/CoroutineMemberOrder.jar", emit: .jvmJar, target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(
            options: options, inMemorySources: [path: Data(source.utf8)]
        )
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
        let program = try #require(frontend.context.jvmProgram)
        let exercise = try #require(program.functions.first { $0.reference.name == "exercise" })
        let calls = exercise.instructions.compactMap { instruction -> String? in
            switch instruction {
            case let .call(function, _, _): return function.name
            case let .foreignCall(method, _, _, _) where method.owner == "kotlin/coroutines/Continuation":
                return method.name
            default: return nil
            }
        }
        #expect(calls == ["receiver", "argument", "resumeWith"])
        func resultPath(_ name: String) throws -> [String] {
            let function = try #require(program.functions.first { $0.reference.name == name })
            return function.instructions.compactMap { instruction in
                switch instruction {
                case let .call(target, _, _): return target.name
                case .instanceOf(_, "kotlin/Result$Failure", _): return "instanceof Failure"
                default: return nil
                }
            }
        }
        #expect(try resultPath("intrinsic") == ["resultReceiver", "instanceof Failure"])
        #expect(try resultPath("shadow") == ["resultReceiver", "isSuccess"])
    }
}
#endif
