@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ImportedMethodDispatchTests {
    @Test(arguments: [false, true])
    func overloadsDispatchThroughGenericVtableAcrossLibraries(optimized: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()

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
                linkLibraries: linkLibraries, target: defaultTargetTriple(),
                optLevel: optimized ? .O2 : .O0, includeStdlib: false,
                stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }

        let base = try compile(
            """
            package routes

            open class Router<T> {
                open fun route(value: T): String = "base generic"
                open fun route(value: Int): String = "base int"
            }
            """,
            module: "RouterBase", outputName: "libRouterBase", emit: .library
        )
        let overrides = try compile(
            """
            package routes

            class Child<T> : Router<T>() {
                override fun route(value: T): String = "child generic"
                override fun route(value: Int): String = "child int"
            }
            """,
            module: "RouterChild", outputName: "libRouterChild", emit: .library, imports: [base]
        )
        let executable = try compile(
            """
            import routes.Child
            import routes.Router

            fun dispatch(router: Router<String>) {
                println(router.route("hello"))
                println(router.route(7))
            }

            fun main() {
                dispatch(Router<String>())
                dispatch(Child<String>())
            }
            """,
            module: "RouterConsumer", outputName: "router-consumer", emit: .executable,
            imports: [base, overrides], linkLibraries: ["RouterBase", "RouterChild"]
        )
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout == "base generic\nbase int\nchild generic\nchild int\n")
    }
}
