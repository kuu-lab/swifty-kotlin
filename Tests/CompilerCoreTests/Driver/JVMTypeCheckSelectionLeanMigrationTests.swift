@testable import CompilerCore
import Foundation
import Testing

@Suite("JVM type-check selection Lean migration")
struct JVMTypeCheckSelectionLeanMigrationTests {

    @Test("JVM instruction emission preserves route shapes and evaluates each cast source once")
    func instructionEmissionPreservesRouteShapesAndSingleEvaluation() throws {
        let path = "/virtual/JVMTypeCheckSelection.kt"
        let source = """
        inline fun <reified T> unsafeReified(value: Any?): T = value as T
        inline fun <reified T> safeReified(value: Any?): T? = value as? T
        inline fun <reified T> instanceReified(value: Any?): Boolean = value is T

        fun source(): Any? = null

        fun main() {
            source() as String
            source() as? String
            source() is String
            source() as MutableList<String>
            source() as? MutableList<String>
        }
        """
        let options = CompilerOptions(
            moduleName: "JVMTypeCheckSelection",
            inputs: [path],
            outputPath: "/virtual/JVMTypeCheckSelection.jar",
            emit: .jvmJar,
            target: .hostDefault(),
            includeStdlib: false
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        let main = try #require(program.functions.first { $0.reference.name == "main" })

        let sourceCalls = main.instructions.filter { instruction in
            guard case let .call(reference, _, _) = instruction else { return false }
            return reference.name == "source"
        }
        #expect(sourceCalls.count == 5)

        let instanceTargets = main.instructions.compactMap { instruction -> String? in
            guard case let .instanceOf(_, target, _) = instruction else { return nil }
            return target
        }
        #expect(instanceTargets.contains("java/lang/String"))
        #expect(main.instructions.contains {
            if case .throwValue = $0 { return true }
            return false
        })
        #expect(main.instructions.contains {
            guard case let .foreignCall(method, _, _, _) = $0 else { return false }
            return method.owner == "java/lang/NullPointerException" && method.name == "<init>"
        })

        let intrinsicNames = main.instructions.compactMap { instruction -> String? in
            guard case let .foreignCall(method, _, _, _) = instruction,
                  method.owner == "kotlin/jvm/internal/TypeIntrinsics" else { return nil }
            return method.name
        }
        #expect(intrinsicNames.contains("asMutableList"))
        #expect(intrinsicNames.contains("isMutableList"))

        let reifiedOpcodes = program.functions.flatMap(\.instructions).compactMap { instruction -> Int? in
            guard case let .reifiedOperation(opcode, _, _, _) = instruction else { return nil }
            return opcode
        }
        #expect(reifiedOpcodes.contains(1))
        #expect(reifiedOpcodes.contains(2))
        #expect(reifiedOpcodes.contains(3))
    }

}
