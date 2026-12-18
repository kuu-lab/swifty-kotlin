@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ImportedMethodDispatchTests {
    @Test
    func overloadsDispatchThroughGenericVtableAcrossLibraries() throws {
        let optimized = TestOptimization.defaultLevel == .O2
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        func compile(
            _ source: String, module: String, outputName: String, emit: EmitMode,
            imports: [String] = [], linkLibraries: [String] = []
        ) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt")
            let output = directory.appendingPathComponent(outputName).path
            try source.write(to: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(
                moduleName: module, inputs: [input.path], outputPath: output,
                emit: emit, searchPaths: imports, libraryPaths: [directory.path],
                linkLibraries: linkLibraries, target: .hostDefault(),
                optLevel: optimized ? .O2 : .O0,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }

        let base = try compile(
            """
            package routes

            open class Router<T> {
                open fun route(value: T): String = "base generic"
                open fun route(value: T, count: Int): String = "base extra"
            }

            fun marker(value: Int): String = "base marker"
            """,
            module: "RouterBase", outputName: "libRouterBase", emit: .library
        )
        let payload = try compile(
            """
            package routes

            class Payload
            fun marker(value: Payload): String = "payload marker"
            """,
            module: "RouterPayload", outputName: "libRouterPayload", emit: .library
        )
        let executable = try compile(
            """
            import routes.Payload
            import routes.Router
            import routes.marker

            class LocalRouter<T> : Router<T>() {
                override fun route(value: T): String = "local generic"
                override fun route(value: T, count: Int): String = "local extra"
            }

            fun verify(actual: String, expected: String) {
                val match = if (actual == expected) actual else null
                match!!
            }

            fun dispatch(router: Router<Payload>) {
                verify(router.route(Payload()), "local generic")
                verify(router.route(Payload(), 7), "local extra")
            }

            fun main() {
                verify(marker(7), "base marker")
                verify(marker(Payload()), "payload marker")
                dispatch(LocalRouter<Payload>())
            }
            """,
            module: "RouterConsumer", outputName: "router-consumer", emit: .executable,
            imports: [base, payload], linkLibraries: ["RouterBase", "RouterPayload"]
        )
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
    }
}
