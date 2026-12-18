#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func overloadedExtensionAnonymousObjectsHaveDistinctNames() throws {
        try withWorkspace { root in
            let source = """
            class OverloadedObjectReceiver
            interface OverloadedObjectValue { fun result(): Int }

            fun OverloadedObjectReceiver.transform(seed: Int, transform: (Int) -> Int): OverloadedObjectValue =
                object : OverloadedObjectValue {
                    override fun result(): Int = transform(seed)
                }

            fun OverloadedObjectReceiver.transform(seed: String, transform: (String) -> Int): OverloadedObjectValue =
                object : OverloadedObjectValue {
                    override fun result(): Int = transform(seed)
                }

            fun main() {
                val receiver = OverloadedObjectReceiver()
                println(receiver.transform(3) { it + 4 }.result())
                println(receiver.transform("abc") { it.length }.result())
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "app.jar"
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let runtime = try m11Runtime()
            let candidate = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
            #expect(candidate.stderr.isEmpty)
            #expect(candidate.stdout == "7\n3\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func receiverBuilderInfersEmptyInitializerAfterSelectingOverloadByArguments() throws {
        let library = try ownStdlibLibrary()
        let source = """
        class Holder<T>(var value: T)
        fun <T> initial(): List<T> = emptyList()
        fun <T> buildState(initialValue: T, block: Holder<T>.() -> Unit): T = Holder(initialValue).apply(block).value
        fun <T> buildState(initialValue: T, key: String, block: Holder<T>.() -> Unit): T = Holder(initialValue).apply(block).value
        fun main() {
            val result = buildState(initialValue = initial(), key = "window") { value = listOf("feature") }
            println(result)
        }
        """
        try assertJVMOutput(source, expected: "[feature]\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass])
    func reflectionParameterNamesUseParameterOwner(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("reflectionParameterNames.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("reflectionParameterNames.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "reflectionParameterNames", mode: mode)
    }
}
#endif
