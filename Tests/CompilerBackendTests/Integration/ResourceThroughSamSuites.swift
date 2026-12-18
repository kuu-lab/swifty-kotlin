#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

struct ResourceHelpersExecutionTests {
    @Test func resourceHelpersExecuteAgainstIsolatedResourceRoot() throws {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let resourceRoot = temporaryRoot.appendingPathComponent("resources", isDirectory: true)
        let workingDirectory = temporaryRoot.appendingPathComponent("working", isDirectory: true)
        let resourceURL = resourceRoot.appendingPathComponent("Tests/SharedFixtures/Kotlin/hello.txt")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        try FileManager.default.createDirectory(
            at: resourceURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        try Data("hello resource".utf8).write(to: resourceURL)

        let source = try diffCaseSource("resource_helpers.kt")
        _ = try testStdlibArtifactPath()

        try withTemporaryFile(contents: source) { sourcePath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: outputBase) }

            let options = makeTestOptions(
                moduleName: "ResourceHelpersExecution",
                inputs: [sourcePath],
                outputPath: outputBase,
                emit: .executable,
                allowDefaultStdlibLibrary: true
            )
            let compileResult = makeTestDriver().runForTesting(options: options)
            try assertCompilationSucceeded(compileResult, context: "Resource helper executable compilation")

            let runResult = try CommandRunner.run(
                executable: "/usr/bin/env",
                arguments: ["KSWIFTK_RESOURCE_ROOT=\(resourceRoot.path)", outputBase],
                currentDirectoryPath: workingDirectory.path
            )
            guard runResult.exitCode == 0 else {
                throw TestCompilationFailure(
                    description: "Resource helper executable failed with exit \(runResult.exitCode): \(runResult.stderr)"
                )
            }

            let normalizedOutput = runResult.stdout.replacingOccurrences(of: "\r\n", with: "\n")
            #expect(normalizedOutput == "true\ntrue\ntrue\nhello resource\n104\n")
        }
    }
}

@Suite
struct RuntimeStubImplementationTests {
    private func makeSimpleModule(interner: StringInterner) -> KIRModule {
        let arena = KIRArena()
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 100),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        let mainID = arena.appendDecl(.function(main))
        return KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID])],
            arena: arena
        )
    }

    @Test func testLLVMBackendDoesNotEmitFrameRuntimeCalls() throws {
        let interner = StringInterner()
        let module = makeSimpleModule(interner: interner)

        let backend = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ll").path

        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        #expect(!ir.contains(try runtimeABICallee("register_frame_map")), "LLVM IR must not reference kk_register_frame_map")
        #expect(!ir.contains(try runtimeABICallee("push_frame")), "LLVM IR must not reference kk_push_frame")
        #expect(!ir.contains(try runtimeABICallee("pop_frame")), "LLVM IR must not reference kk_pop_frame")
    }
}

@Suite(.serialized)
struct SamCallableReferenceTypeTests {
    @Test(arguments: [false, true])
    func samTypesFollowTheirInterfaces(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("sam_callable_ref_function_type.kt", file: #filePath),
            expectedOutput: "false\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "SamCallableReferenceFunctionType",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
#endif
