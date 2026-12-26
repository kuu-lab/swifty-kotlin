@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testJavaUtilHashMapFacadeRunsAcrossSourceAndArtifact() throws {
        let source = """
        import java.util.HashMap
        import java.util.HashMap as JavaHashMap
        import kotlin.collections.HashMap as KotlinHashMap

        private fun capacityHashMap(size: Int): HashMap<String, Int> = HashMap(size, 1.0F)

        private fun asKotlinMap(value: HashMap<String, Int>): KotlinHashMap<String, Int> = value
        private fun asJavaMap(value: KotlinHashMap<String, Int>): JavaHashMap<String, Int> = value

        fun main() {
            val source = JavaHashMap<String, Int>(8, 1.0F)
            source["answer"] = 42
            val copied: HashMap<String, Int> = HashMap(source)
            val copiedAlias: JavaHashMap<String, Int> = JavaHashMap(source)

            val kotlinMap: KotlinHashMap<String, Int> = asKotlinMap(source)
            val backToJava: JavaHashMap<String, Int> = asJavaMap(kotlinMap)
            val mutableMap: MutableMap<String, Int> = backToJava

            val capacityOnly = HashMap<String, Int>(8)
            capacityOnly["capacity"] = 8

            val noImportKotlinMap: kotlin.collections.HashMap<String, Int> =
                kotlin.collections.HashMap()
            noImportKotlinMap["control"] = 7

            val erasedJava: Any = source
            val erasedKotlin: Any = noImportKotlinMap

            println(capacityHashMap(8).size)
            println(copied == source)
            println(copied["answer"])
            println(copiedAlias == source)
            println(copiedAlias["answer"])
            println(kotlinMap === source)
            println(backToJava === source)
            println(erasedJava is KotlinHashMap<*, *>)
            println(erasedKotlin is JavaHashMap<*, *>)
            println(mutableMap["answer"])
            println(capacityOnly["capacity"])
            println(noImportKotlinMap["control"])
        }
        """
        let expected = """
        0
        true
        42
        true
        42
        true
        true
        true
        true
        42
        8
        7

        """
        let artifactPath = try Self.buildStdlibArtifact()

        for (surface, libraryPath) in [("source", nil), ("fresh .kklib", artifactPath)] {
            try withTemporaryFile(contents: source) { input in
                let output = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .path
                defer {
                    try? FileManager.default.removeItem(atPath: output)
                    try? FileManager.default.removeItem(atPath: output + ".o")
                }

                let context = makeJavaUtilHashMapContext(
                    input: input,
                    output: output,
                    libraryPath: libraryPath,
                    emit: .executable,
                    optLevel: OptimizationLevel.O0
                )
                do {
                    try runToKIR(context)
                    try assertNoDiagnosticErrors(context)
                    try LoweringPhase().run(context)
                    try CodegenPhase().run(context)
                    try LinkPhase().run(context)
                } catch {
                    throw CompilerPipelineError.invalidInput(
                        "\(surface) \(OptimizationLevel.O0) pipeline failed: \(error); "
                            + "diagnostics: \(context.diagnostics.diagnostics)"
                    )
                }

                let result: CommandResult
                do {
                    result = try CommandRunner.run(executable: output, arguments: [])
                } catch {
                    throw CompilerPipelineError.invalidInput(
                        "\(surface) \(OptimizationLevel.O0) execution failed: \(error)"
                    )
                }
                #expect(result.exitCode == 0, "\(surface), \(OptimizationLevel.O0): \(result.stderr)")
                #expect(
                    result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected,
                    "Unexpected \(surface) output at \(OptimizationLevel.O0)"
                )
            }
        }
    }
}

private func makeJavaUtilHashMapContext(
    input: String,
    output: String,
    libraryPath: String?,
    emit: EmitMode,
    optLevel: OptimizationLevel
) -> CompilationContext {
    CompilationContext(
        options: CompilerOptions(
            moduleName: "KUU2401JavaUtilHashMap",
            inputs: [input],
            outputPath: output,
            emit: emit,
            target: CompilerTestSupport.defaultTargetTriple(),
            optLevel: optLevel,
            includeStdlib: libraryPath == nil,
            stdlibLibraryPath: libraryPath,
            allowDefaultStdlibLibrary: false
        ),
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
}

extension StdlibArtifactRegressionTests {
    @Test
    func testIdentityHashMapAcrossStdlibSurfaces() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = repoRoot.appendingPathComponent("Tests/SharedFixtures/Kotlin/identity_hash_map")
        let expected = try String(contentsOf: fixture.appendingPathExtension("expected"), encoding: .utf8)
        let artifact = try Self.buildStdlibArtifact()
        for (_, library) in [("source", nil), ("artifact", artifact)] {
            try assertKotlinExecutableOutput(
                inputPath: fixture.appendingPathExtension("kt").path,
                moduleName: "KUU2060IdentityHashMap",
                expected: expected,
                optLevel: OptimizationLevel.O0,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }
    }

    @Test
    func testIdentityHashMapTypeAndImportBoundaries() throws {
        let artifact = try Self.buildStdlibArtifact()
        let fixtures: [(String, Bool)] = [
            ("import java.util.IdentityHashMap\nfun identityMap(): MutableMap<String, Int> = IdentityHashMap<String, Int>()\nfun main() {}", true),
            ("fun valueMap(): MutableMap<String, Int> = HashMap<String, Int>()\nfun main() {}", true),
            ("import java.util.*\nfun probe(): MutableMap<String?, Int?> = IdentityHashMap<String?, Int?>()", true),
            ("fun probe(): MutableMap<String, Int> = java.util.IdentityHashMap<String, Int>()", true),
            ("import java.util.IdentityHashMap\nfun identityMap(): MutableMap<String, Int> = IdentityHashMap<Int, String>()\nfun main() {}", false),
            ("import java.util.IdentityHashMap\nfun probe(): MutableMap<String, Int> = IdentityHashMap<String?, Int?>()", false),
            ("import java.util.IdentityHashMap\nfun probe() { val map: MutableMap<String, Int> = IdentityHashMap<String, Int>(); map.put(null, 1) }", false),
            ("fun probe() = IdentityHashMap<String, Int>()", false),
        ]
        for library in [nil, artifact] {
            for (source, accepted) in fixtures {
                try withTemporaryFile(contents: source) { path in
                    let context = makeCompilationContext(
                        inputs: [path],
                        includeStdlib: library == nil,
                        stdlibLibraryPath: library,
                        allowDefaultStdlibLibrary: false
                    )
                    try runSema(context)
                    #expect(context.diagnostics.hasError == !accepted, "\(source): \(context.diagnostics.diagnostics)")
                    if accepted && source.contains("java.util") {
                        let sema = try #require(context.sema)
                        let symbol = try #require(context.symbol("java.util.IdentityHashMap"))
                        #expect(sema.symbols.isSourceBackedSymbol(symbol))
                    }
                }
            }
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testLinkedHashMapSubclassThroughSourceAndFreshArtifact(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try Self.buildStdlibArtifact() : nil
        if let artifactPath {
            let metadata = try Data(contentsOf: URL(fileURLWithPath: artifactPath + "/metadata.bin"))
            let linkedHashMap = try #require(MetadataDecoder().decode(metadata).first {
                $0.kind == .class && $0.fqName == "kotlin.collections.LinkedHashMap"
            })
            #expect(linkedHashMap.isOpenClass)
        }

        let source = try diffCaseSource("linkedhashmap_subclass.kt", file: #filePath) + """

        class CapacityMap : LinkedHashMap<String, Int>(8)
        class LoadFactorMap : LinkedHashMap<String, Int>(8, 0.75f)
        class CopyMap(original: Map<String, Int>) : LinkedHashMap<String, Int>(original)
        class SecondaryMap : LinkedHashMap<String, Int> {
            constructor() : super()
            constructor(capacity: Int) : super(capacity)
            constructor(capacity: Int, factor: Float) : super(capacity, factor)
            constructor(original: Map<String, Int>) : super(original)
        }

        fun inheritedMembers(ordered: OrderedMap) {
            val asLinked: LinkedHashMap<String, Int> = ordered
            val asHash: HashMap<String, Int> = ordered
            val asMutable: MutableMap<String, Int> = ordered
            val asMap: Map<String, Int> = ordered
            val previous: Int? = ordered.put("c", 3)
            val current: Int? = ordered["c"]
            val count: Int = ordered.size
            val entries: MutableSet<MutableMap.MutableEntry<String, Int>> = ordered.entries
            val hasKey: Boolean = ordered.containsKey("c")
            val hasValue: Boolean = ordered.containsValue(3)
            ordered.putAll(mapOf("d" to 4))
            ordered.remove("c")
            ordered.clear()
            val empty: Boolean = ordered.isEmpty()
            val anonymous = object : LinkedHashMap<String, Int>() {}
            CapacityMap()
            LoadFactorMap()
            CopyMap(asMap)
            SecondaryMap()
            SecondaryMap(8)
            SecondaryMap(8, 0.75f)
            SecondaryMap(asMap)
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU1944LinkedHashMapSubclass",
            expected: "b,a\n2,1\n",
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
