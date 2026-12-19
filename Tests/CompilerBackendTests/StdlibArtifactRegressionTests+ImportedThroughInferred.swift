@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testTypePositionStdlibEnumDoesNotWarnEntriesStubOverlap() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import java.nio.ByteOrder
        import java.time.Month

        fun pick(order: ByteOrder): ByteOrder = order
        fun month(value: Month): Month = value

        fun main() {
            val order = pick(ByteOrder.BIG_ENDIAN)
            println(order.name + " " + order.ordinal)
            println(ByteOrder.values().size)
            println(ByteOrder.valueOf("LITTLE_ENDIAN").ordinal)
            println(ByteOrder.entries.map { it.name })
            println(ByteOrder.nativeOrder())
            println(month(Month.MARCH).ordinal)
            println(Month.entries.size)
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let context = try runCodegenPipeline(
                inputPath: inputPath,
                moduleName: "ImportedEnumEntriesOverlap",
                outputPath: output,
                allowDefaultStdlibLibrary: false,
                stdlibLibraryPath: artifactPath
            )
            try assertNoDiagnosticErrors(context)
            #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-0102").isEmpty, "\(context.diagnostics.diagnostics)")
            try LinkPhase().run(context)
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == """
            BIG_ENDIAN 0
            2
            1
            [BIG_ENDIAN, LITTLE_ENDIAN]
            LITTLE_ENDIAN
            2
            12

            """)
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testInferredEnumValuesProducerAcrossStdlibSurfaces() throws {
        let artifact = try Self.buildStdlibArtifact()
        let cases = [
            ("inferred", "inline fun <reified T : Enum<T>> enumArray(): Array<T> = enumValues()", true),
            ("explicit", "inline fun <reified T : Enum<T>> enumArray(): Array<T> = enumValues<T>()", true),
            ("nonEnum", "fun invalid(): Array<String> = enumValues()", false),
        ]
        for library in [nil, artifact] as [String?] {
            do {
                let level = TestOptimization.defaultLevel
                for (name, source, accepted) in cases {
                    try withTemporaryFile(contents: source) { path in
                        let output = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString).path
                        defer { try? FileManager.default.removeItem(atPath: output + ".kklib") }
                        let ctx = CompilationContext(options: CompilerOptions(
                            moduleName: "EnumValuesProducer_\(name)", inputs: [path], outputPath: output,
                            emit: .library, target: defaultTargetTriple(), optLevel: level,
                            includeStdlib: library == nil, stdlibLibraryPath: library,
                            allowDefaultStdlibLibrary: false
                        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
                        try runSema(ctx)
                        #expect(ctx.diagnostics.hasError == !accepted,
                                "\(name), artifact=\(library != nil), \(level): \(ctx.diagnostics.diagnostics)")
                        if accepted {
                            try BuildKIRPhase().run(ctx)
                            try LoweringPhase().run(ctx)
                            try assertNoDiagnosticErrors(ctx)
                            try CodegenPhase().run(ctx)
                            try assertNoDiagnosticErrors(ctx)
                            #expect(FileManager.default.fileExists(atPath: output + ".kklib/manifest.json"))
                        } else {
                            #expect(ctx.diagnostics.diagnostics.contains {
                                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0002"
                            })
                        }
                    }
                }
            }
        }
    }
}
