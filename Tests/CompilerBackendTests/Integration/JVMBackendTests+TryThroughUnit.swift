#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func tryFinallyExpressionsChainIntoPostfixCalls(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun savePages(): Int = 3

            fun main() {
                var itemsSaved = 0
                val itemsTotal = 3
                try {
                    savePages()
                } finally {
                    if (itemsTotal > 0) {
                        println("paused-check itemsTotal=$itemsTotal")
                    } else {
                        println("paused-check none")
                    }
                }.also { itemsSaved = it }
                println("itemsSaved=$itemsSaved")

                val recovered = try {
                    throw IllegalStateException("boom")
                } catch (e: IllegalStateException) {
                    40
                } finally {
                    println("cleanup")
                }.let { it + 2 }
                println("recovered=$recovered")

                try {
                    println("plain")
                } finally {
                    println("plain-finally")
                }
            }
            """, expected: "paused-check itemsTotal=3\nitemsSaved=3\ncleanup\nrecovered=42\nplain\nplain-finally\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func typeCheckAndCastRoutesEvaluateTheirSourceOnce(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            var evaluations = 0
            fun text(): Any? { evaluations += 1; return "text" }
            fun nothing(): Any? { evaluations += 1; return null }
            fun main() {
                println(text() as String)
                println(evaluations)
                println(text() as? Int == null)
                println(evaluations)
                println(text() is String)
                println(evaluations)
                try {
                    nothing() as String
                    println("missing null cast")
                } catch (e: NullPointerException) {
                    println(e.message)
                }
                println(evaluations)
                println(nothing() as? String == null)
                println(evaluations)
                println(nothing() is String?)
                println(evaluations)
                println(nothing() as? MutableList<String> == null)
                println(evaluations)
            }
            """, expected: "text\n1\ntrue\n2\ntrue\n3\nnull cannot be cast to non-null type kotlin.String\n4\ntrue\n5\ntrue\n6\ntrue\n7\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func unitLambdaResultIsBoxedForAny(mode: EmitMode) throws {
        try checkUnitObjectResultFixture("unitLambdaObjectResult", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func unitObjectResultsPreserveEvaluationAndTermination(mode: EmitMode) throws {
        try checkUnitObjectResultFixture("unitObjectResultContracts", mode: mode)
    }

    private func checkUnitObjectResultFixture(_ name: String, mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent(name + ".kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try runRuntimeParity(source, expected: expected, mode: mode)
        
    }
}
#endif
