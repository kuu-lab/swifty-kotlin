#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ObjectQualifiedCompoundAssignmentTests {
    @Test
    func compoundAssignmentPreservesWrites() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = try diffCaseSource(
            "kuu_2934_object_qualified_compound_assign.kt",
            file: #filePath
        )
        try assertKotlinOutput(
            source,
            moduleName: "KUU2934ObjectQualifiedCompoundAssignment",
            expected: "OK\n",
            optLevel: optLevel
        )
    }
}

@Suite(.serialized)
struct ParserStarConsumeCodegenTests {
    private static let artifactLock = NSLock()
    private static nonisolated(unsafe) var artifactPath: String?

    private static func freshArtifact() throws -> String {
        artifactLock.lock()
        defer { artifactLock.unlock() }
        if let artifactPath { return artifactPath }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let path = try StdlibArtifactBuilder.build(outputBase: output, target: TargetTriple.hostDefault())
        artifactPath = path
        print("Parser consume stdlib artifact: \(path)")
        return path
    }

    @Test(arguments: [false, true])
    func twoStageMapMatchesReference(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = fromSource ? nil : try Self.freshArtifact()
        let fixture = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/parser_star_consume")
        let originals = ["ParserResult.kt", "Parser.kt", "Map.kt", "Consumer.kt", "Main.kt"]
            .map { fixture.appendingPathComponent($0).path }
        let concatenated = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/parser_star_consume_two_stage_map.kt").path
        for (index, inputs) in [originals, [concatenated]].enumerated() {
            let output = directory.appendingPathComponent("consumer\(index)").path
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "ParserConsumer", inputs: inputs, outputPath: output, emit: .executable,
                target: TargetTriple.hostDefault(), optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: !fromSource
            )))
            let execution = try CommandRunner.run(executable: output, arguments: [])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "Success(value=kotlin.Unit, remaining=tail)\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

@Suite(.serialized)
struct PropertyReferenceGetDelegateExecutionTests {
    @Test func forwardTopLevelBoundUnboundAndNonDelegateReferences() throws {
        let source = """
        import kotlin.reflect.KProperty

        object TopLevelDelegate {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = "top"
        }

        class InstanceDelegate(private val value: String) {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = value
        }

        class Owner(value: String) {
            val delegated: String by InstanceDelegate(value)
            val plain: String = value
        }

        fun main() {
            val first = Owner("first")
            val second = Owner("second")
            val unbound = Owner::delegated
            val bound = first::delegated
            println(::forward.getDelegate() === TopLevelDelegate)
            println(::plainTop.getDelegate() == null)
            println(unbound.getDelegate(first) === bound.getDelegate())
            println(unbound.getDelegate(first) !== unbound.getDelegate(second))
            println(Owner::plain.getDelegate(first) == null)
        }

        val forward: String by TopLevelDelegate
        val plainTop: String = "plain"
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "PropertyReferenceGetDelegateExecution",
            allowDefaultStdlibLibrary: false,
            stdlibProfile: .minimal,
            frontendFlags: ["jobs=8", "sema-parallel", "codegen-parallel"]
        )
    }
}
#endif
