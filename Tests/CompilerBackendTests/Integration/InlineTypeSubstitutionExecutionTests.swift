import CompilerBackend
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct InlineTypeSubstitutionExecutionTests {
    @Test
    func nestedProjectionsMatchSourceAndSeparateLibrary() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let producer = """
        package inlinesubstitution

        class Box<out T>(val value: T)
        class Slots<out A, out B>(val ignored: A, val selected: B)

        inline fun <reified T> choose(slots: Slots<*, Box<T>>, repeated: T, useNested: Boolean): T =
            if (useNested) slots.selected.value else repeated
        """
        let consumer = """
        import inlinesubstitution.*

        fun main() {
            val ints: Slots<*, Box<Int>> = Slots("ignored", Box(7))
            val strings = Slots(13, Box("nested"))
            println(if (choose(ints, 19, true) == 7) "7" else "unexpected nested Int")
            println(if (choose(ints, 19, false) == 19) "19" else "unexpected repeated Int")
            println(choose(strings, "repeated", true))
            println(choose(strings, "repeated", false))
        }
        """
        let expected = "7\n19\nnested\nrepeated\n"

        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let producerPath = directory.appendingPathComponent("producer.kt").path
        let consumerPath = directory.appendingPathComponent("consumer.kt").path
        try producer.write(toFile: producerPath, atomically: true, encoding: .utf8)
        try consumer.write(toFile: consumerPath, atomically: true, encoding: .utf8)
        let library = directory.appendingPathComponent("api").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "InlineSubstitutionAPI", inputs: [producerPath], outputPath: library, emit: .library,
            target: .hostDefault(), optLevel: level, includeStdlib: false, allowDefaultStdlibLibrary: false
        )))
        let inlineBodies = try fm.contentsOfDirectory(atPath: library + ".kklib/inline-kir")
        try #require(inlineBodies.contains { $0.hasSuffix(".kirbin") })

        for fromLibrary in [false, true] {
            let mode = fromLibrary ? "library" : "source"
            let output = directory.appendingPathComponent(mode).path
            let options = CompilerOptions(
                moduleName: "InlineSubstitutionConsumer",
                inputs: fromLibrary ? [consumerPath] : [producerPath, consumerPath],
                outputPath: output, emit: .executable, searchPaths: fromLibrary ? [library + ".kklib"] : [],
                target: .hostDefault(), optLevel: level, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let sources = SourceManager()
            _ = sources.addFile(path: "__inline_substitution_console.kt", contents: Data("""
            package kotlin
            @KsSymbolName("__kk_println_raw")
            external fun println(value: String)
            """.utf8), origin: .bundledStdlib)
            let context = CompilationContext(
                options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToLowering(context)
            try assertNoDiagnosticErrors(context)
            for phase in makeBackendPhases() {
                try phase.run(context)
                try assertNoDiagnosticErrors(context)
            }
            let run = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
            #expect(run.exitCode == 0, "\(mode): \(run.stderr)")
            #expect(run.stdout == expected, "\(mode)")
        }
    }
}
