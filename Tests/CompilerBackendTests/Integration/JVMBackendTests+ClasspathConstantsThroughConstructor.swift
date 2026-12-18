#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedTopLevelConstantsMatchKotlin() throws {
        try withWorkspace { root in
            let dependency = root.appendingPathComponent("routes.jar")
            let source = """
            package fixture
            const val route = "timetable"
            const val count = 12
            val runtime = "runtime"
            """
            try source.write(to: root.appendingPathComponent("Routes.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Routes.kt", "-d", dependency.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = """
            import fixture.route as destination
            import fixture.count
            import fixture.runtime

            const val combined = destination + "!"
            fun main() {
                println(combined)
                println(count)
                println(runtime)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", consumer)], classpath: [dependency.path], expected: "timetable!\n12\nruntime\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedConstructorDefaultsPreserveGenericInputs() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Items(val entries: List<String>, val label: String = "default", val size: Int = entries.size) {
                constructor(label: String): this(listOf("secondary"), label)
                fun summary(): String = "$label:$size"
            }
            fun <T> emptyEntries(): List<T> = emptyList()
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Items
            import fixture.emptyEntries
            fun main() {
                println(Items(entries = emptyEntries()).summary())
                println(Items(size = 3, entries = listOf("entry")).summary())
                println(Items(listOf("entry"), "given", 4).summary())
                println(Items("secondary").summary())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "default:0\n" + "default:3\n" + "given:4\n" + "secondary:1\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinConstructorsKeepNamedArguments() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            sealed interface State {
                data class Countdown(val daysUntilStart: Int, val label: String) : State {
                    constructor(label: String) : this(0, label)
                }
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.State
            fun main() {
                val countdown = State.Countdown(label = "DroidKaigi", daysUntilStart = 12)
                println(countdown.daysUntilStart)
                println(countdown.label)
                println(State.Countdown(label = "next").daysUntilStart)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "12\nDroidKaigi\n0\n")
        }
    }
}
#endif
