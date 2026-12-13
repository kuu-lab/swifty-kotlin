#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func safeMemberExpressionEvaluatesOnceAndMaterializesEachBranch(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            var receiverEvaluations = 0
            var argumentEvaluations = 0

            class Holder(val base: Int) {
                fun combine(value: Int): Int = base + value
                fun unit(value: Int) { println("unit=$value") }
                fun terminated(value: Int): Int = value
            }

            fun nextHolder(value: Holder?): Holder? {
                receiverEvaluations += 1
                return value
            }

            fun nextArgument(): Int {
                argumentEvaluations += 1
                return 7
            }

            fun Int.combinePrimitive(value: Int): Int = this + value

            fun primitive(value: Int?): Int? = value?.combinePrimitive(3)
            fun unitExpression(value: Holder?): Unit? = value?.unit(9)
            fun unitStatement(value: Holder?) { value?.unit(10) }
            fun earlyReturn(value: Int?): Int? {
                val result: Int? = value?.let { return it + 10 }
                return result
            }
            fun terminatedArgument(value: Holder?): Int = value?.terminated(throw IllegalStateException("terminated")) ?: -1

            fun main() {
                println(nextHolder(Holder(20))?.combine(nextArgument()))
                println("counts=$receiverEvaluations,$argumentEvaluations")
                println(nextHolder(null)?.combine(nextArgument()))
                println("counts=$receiverEvaluations,$argumentEvaluations")
                println(primitive(4))
                println(primitive(null))
                println(unitExpression(null) == null)
                println(unitExpression(Holder(0)) === Unit)
                unitStatement(null)
                unitStatement(Holder(0))
                println(earlyReturn(null))
                println(earlyReturn(5))
                println(terminatedArgument(null))
                try { terminatedArgument(Holder(0)) } catch (e: IllegalStateException) { println(e.message) }
            }
            """
            let result = try compile(source, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let classpath = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let execution = try java(mode == .jvmJar
                ? ["-jar", classpath]
                : ["-cp", classpath, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "27\ncounts=1,1\nnull\ncounts=2,1\n7\nnull\ntrue\nunit=9\ntrue\nunit=10\nnull\n15\n-1\nterminated\n")
            #expect(execution.stderr.isEmpty)

            let bytecode = try javap(["-c", "-p", "-classpath", classpath, "HelloKt"])
            #expect(bytecode.exitCode == 0, "\(bytecode.stderr)")
            #expect(bytecode.stdout.contains("combinePrimitive"))
            #expect(bytecode.stdout.contains("kotlin/Unit.INSTANCE"))
            #expect(bytecode.stdout.contains("earlyReturn"))
            #expect(bytecode.stdout.contains("terminatedArgument"))
        }
    }
}
#endif
