#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinOperatorsKeepTheirMemberModifier() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture
            class Transition(val size: Int) {
                operator fun plus(other: Transition): Transition = Transition(size + other.size)
                fun minus(other: Transition): Transition = Transition(size - other.size)
            }
            """.write(to: root.appendingPathComponent("Transition.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar").path
            let compiled = try jvmTool("kotlinc", ["Transition.kt", "-d", dependency], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = "import fixture.Transition\nfun main() { println((Transition(3) + Transition(4)).size) }"
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "7\n")
            let rejected = "import fixture.Transition\nfun bad() = Transition(3) - Transition(4)"
            let (_, failure, _) = try m22Build(
                root: root, sources: [("Bad.kt", rejected)], name: "bad.jar", classpath: classpath
            )
            #expect(failure != 0)
        }
    }
}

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

extension JVMBackendTests {
    @Test
    func importedKotlinSingletonsKeepConstantsPropertiesAndIdentity() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture
            object Routes {
                const val home = "home"
                val Default: String = "default"
                fun path(value: String) = "$home/$value"
                fun isSame(other: Routes): Boolean = other === this
            }
            """.write(to: root.appendingPathComponent("Objects.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar").path
            let compiled = try jvmTool("kotlinc", ["Objects.kt", "-d", dependency], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Routes
            fun main() {
                println(Routes.home)
                println(Routes.Default)
                println(Routes.path("detail"))
                println(Routes.isSame(Routes))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "home\ndefault\nhome/detail\ntrue\n")
        }
    }
}
#endif
