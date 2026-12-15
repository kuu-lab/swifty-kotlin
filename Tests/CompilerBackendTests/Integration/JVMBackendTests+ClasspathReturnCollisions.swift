#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinMembersDistinguishReturnOnlyJvmOverloads() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Calendar {
                val month: String get() = "November"
                @get:JvmName("getMonth")
                internal val monthNumber: Int get() = 11
                fun epoch(): Long = 20L
                @JvmName("epoch")
                internal fun oldEpoch(): Int = 19
                @JvmName("epoch")
                fun epochLabel(): String = "twenty"
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Calendar
            fun main() {
                val calendar = Calendar()
                println(calendar.month)
                println(calendar.epoch())
                println(calendar.epochLabel())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "November\n20\ntwenty\n")
        }
    }
}
#endif
