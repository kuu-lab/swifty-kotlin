#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func importedSuspendDefaultsPreserveExtensionReceiverAndNamedMasks(multifile: Bool) throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let scale = "suspend fun scale(value: Int = 6, factor: Int = 7): Int = value * factor"
            let decorate = """
            suspend fun String.decorate(prefix: String = "[", suffix: String = "]"): String =
                prefix + this + suffix
            """
            let header = "@file:JvmName(\"SharedFacade\")\n@file:JvmMultifileClass\npackage fixture\n"
            let sources = multifile
                ? [("Scale.kt", header + scale), ("Decorate.kt", header + decorate)]
                : [("Provider.kt", "package fixture\n" + scale + "\n" + decorate)]
            for (name, source) in sources {
                try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", sources.map { $0.0 } + ["-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let consumer = """
            import fixture.decorate as decorateImported
            import fixture.scale
            suspend fun main() {
                println(scale())
                println(scale(factor = 3))
                println(scale(2, 4))
                val text: String? = "hello"
                val missing: String? = null
                println(text?.decorateImported(suffix = "!"))
                println(missing?.decorateImported())
            }
            """
            try assertJVMAppOutput(
                root: root, sources: [("Consumer.kt", consumer)], classpath: [library.path, own.path],
                mainClass: "ConsumerKt", expected: "42\n18\n8\n[hello!\nnull\n"
            )
        }
    }
}
#endif
