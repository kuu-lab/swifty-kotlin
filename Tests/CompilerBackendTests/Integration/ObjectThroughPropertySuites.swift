#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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

    @Test
    func twoStageMapMatchesReference() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = try Self.freshArtifact()
        let fixture = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/parser_star_consume")
        let originals = ["ParserResult.kt", "Parser.kt", "Map.kt", "Consumer.kt", "Main.kt"]
            .map { fixture.appendingPathComponent($0).path }
        let concatenated = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/parser_star_consume_two_stage_map.kt").path
        for (index, inputs) in [originals, [concatenated]].enumerated() {
            let output = directory.appendingPathComponent("consumer\(index)").path
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "ParserConsumer", inputs: inputs, outputPath: output, emit: .executable,
                target: TargetTriple.hostDefault(), optLevel: .O0,
                stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: true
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
    @Test func delegatePlannerPreservesGeneratedEnumTagsAndInvalidInputs() {
        typealias Planner = LeanPropertyReferenceGetDelegatePlanner
        let receivers: [Planner.ReceiverSource] = [.none, .parameter, .capture]
        let delegates: [Planner.DelegateSource] = [.null, .memberField, .enumAccessor, .globalStorage]
        for raw in UInt8.min ... UInt8.max {
            let index = Int(raw)
            #expect(Planner.ReceiverSource(rawValue: raw) == (receivers.indices.contains(index) ? receivers[index] : nil))
            #expect(Planner.DelegateSource(rawValue: raw) == (delegates.indices.contains(index) ? delegates[index] : nil))
        }

        func decision(
            _ arity: Int, _ parameter: Bool, _ capture: Bool,
            _ storage: Bool, _ owner: Planner.OwnerKind, _ offset: Bool, _ name: Bool
        ) -> Planner.Decision? {
            Planner.decision(
                receiverArity: arity, hasParameterReceiver: parameter, hasCapturedReceiver: capture,
                hasDelegateStorage: storage, ownerKind: owner,
                hasMemberStorageOffset: offset, hasStorageName: name
            )
        }
        #expect(decision(0, false, false, false, .other, false, false) == Planner.Decision(receiverSource: .none, delegateSource: .null))
        #expect(decision(1, true, true, true, .classOwner, true, true) == Planner.Decision(receiverSource: .parameter, delegateSource: .memberField))
        #expect(decision(0, false, true, true, .interface, true, false) == Planner.Decision(receiverSource: .capture, delegateSource: .memberField))
        #expect(decision(2, true, false, true, .enumClass, false, true) == Planner.Decision(receiverSource: .parameter, delegateSource: .enumAccessor))
        #expect(decision(0, false, false, true, .classOwner, true, true) == Planner.Decision(receiverSource: .none, delegateSource: .globalStorage))
        for arity in [-1, 3, 255, 256, Int.max] {
            #expect(decision(arity, true, true, true, .enumClass, true, true) == nil)
        }
    }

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
