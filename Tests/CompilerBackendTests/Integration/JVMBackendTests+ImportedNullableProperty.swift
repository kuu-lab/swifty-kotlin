#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func importedNullableKotlinPropertyPreservesSafeCall() throws {
        try withWorkspace { root in
            let library = """
            package fixture
            class Message(val text: String)
            class Record(val message: Message?)
            fun record() = Record(null)
            """
            let (dependency, status, diagnostics) = try m22Build(root: root, sources: [("Data.kt", library)], name: "library.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let source = """
            import fixture.record
            fun main() {
                record().message?.let { println(it.text) }
                println("done")
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "done\n", moduleName: "M22", inputName: "Main.kt", classpath: [dependency.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
