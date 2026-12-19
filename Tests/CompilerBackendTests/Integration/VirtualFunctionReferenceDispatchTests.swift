@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct VirtualFunctionReferenceDispatchTests {
    @Test
    func nativeBoundReferencesSelectEnumInheritedAndRuntimeListTargets() throws {
        let artifactPath = try testStdlibArtifactPath()
        let source = """
        open class Parent {
            open fun describe(value: Int): String = "parent-" + value.toString()
        }
        open class Middle : Parent() {
            override fun describe(value: Int): String = "middle-" + value.toString()
        }
        class Leaf : Middle()

        enum class Phase {
            READY { override fun describe(value: Int): String = "ready-" + value.toString() },
            DONE { override fun describe(value: Int): String = "done-" + value.toString() };
            abstract fun describe(value: Int): String
        }

        fun main() {
            val receiver: Parent = Leaf()
            val inherited: (Int) -> String = receiver::describe
            val enumOverride: (Int) -> String = Phase.READY::describe
            val values = mutableListOf<Int>()
            val add: (Int) -> Boolean = values::add
            println(inherited(4))
            println(enumOverride(5))
            println(add(7))
            println(values[0])
        }
        """
        let surfaces: [(name: String, libraryPath: String?)] = [
            ("source", nil),
            ("artifact", artifactPath),
        ]
        for (surface, libraryPath) in surfaces {
            do {
                let optimization = TestOptimization.defaultLevel
                let output = try runVirtualFunctionReference(
                    source,
                    moduleName: "VirtualFunctionReference_\(surface)_\(optimization.rawValue)",
                    stdlibLibraryPath: libraryPath,
                    optLevel: optimization
                )
                #expect(
                    output == "middle-4\nready-5\ntrue\n7\n",
                    "\(surface) O\(optimization.rawValue): \(String(reflecting: output))"
                )
            }
        }
    }
}

private func runVirtualFunctionReference(
    _ source: String,
    moduleName: String,
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel
) throws -> String {
    var output = ""
    try withTemporaryFile(contents: source) { inputPath in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer { try? FileManager.default.removeItem(atPath: outputBase) }
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: moduleName,
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .executable,
                target: TargetTriple.hostDefault(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToKIR(context)
        try LoweringPhase().run(context)
        try CodegenPhase().run(context)
        try LinkPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let result = try CommandRunner.run(executable: outputBase, arguments: [])
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        output = result.stdout
    }
    return output
}
