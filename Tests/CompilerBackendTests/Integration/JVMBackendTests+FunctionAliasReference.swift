#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func functionTypeAliasUnboundCallableReferences(mode: EmitMode) throws {
        let source = """
        typealias Receiver = kotlin.Int.() -> String
        typealias Int = Receiver
        typealias Nominal = Box
        class Box(val item: String)
        val Receiver.baz: String get() = "a"
        fun Receiver.pick(): String = "b"
        fun shadow(Receiver: Receiver) {
            println(Receiver::baz.get())
        }
        fun main() {
            val value: Receiver = { toString() }
            val property = Receiver::baz
            val function = Receiver::pick
            val primitiveNamesake = Int::baz
            val nominal = Nominal::item
            println(property(value))
            println(function(value))
            println(primitiveNamesake(value))
            println(nominal(Box("c")))
            println(value.baz)
            println(value::baz.get())
            shadow(value)
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let classpath = runtime.components(separatedBy: ":")
            let expected = "a\nb\na\nc\na\na\na\n"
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
}
#endif
