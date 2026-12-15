#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedFinalKotlinMethodKeepsNamedArguments() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            enum class Day {
                Today;
                fun at(hour: Int, minute: Int): Int = hour * 60 + minute
                companion object {
                    @JvmStatic fun minutes(hours: Int, extra: Int): Int = hours * 60 + extra
                }
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Day
            fun main() {
                println(Day.Today.at(minute = 12, hour = 2))
                println(Day.minutes(extra = 30, hours = 2))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "132\n150\n")
        }
    }
}
#endif
