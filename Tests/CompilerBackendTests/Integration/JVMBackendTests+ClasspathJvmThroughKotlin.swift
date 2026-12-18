#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func generatedJvmOverloadDoesNotShadowDeclaredMember() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Tracer {
                fun instant(name: String): String = name
                @JvmOverloads
                fun instant(name: String, callback: (String) -> Unit = {}) { callback(name) }
                @JvmOverloads
                fun other(name: String, suffix: String = "!"): String = name + suffix
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Tracer
            fun main() {
                val tracer = Tracer()
                println(tracer.instant("declared"))
                tracer.instant("callback") { println(it) }
                println(tracer.other("retained"))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "declared\ncallback\nretained!\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinFinalPropertiesRetainTypeAndBooleanName() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            data class Session(val title: String)
            data class Slot(val sessions: List<Session>, val isLive: Boolean, var label: String)
            fun slot(): Slot = Slot(listOf(Session("DroidKaigi")), true, "before")
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.slot
            fun main() {
                val slot = slot()
                println(slot.sessions.first().title)
                println(slot.isLive)
                slot.label = "after"
                println(slot.label)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\ntrue\nafter\n")
        }
    }
}
#endif
