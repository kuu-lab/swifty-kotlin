#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

private let wasmBranchDepthNodePath: String? = {
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    for directory in path.split(separator: ":") {
        let candidate = "\(directory)/node"
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    for candidate in ["/opt/homebrew/bin/node", "/usr/local/bin/node"] {
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
}()

@Suite(.serialized)
struct WasmBranchDepthTests {
    @Test
    func resolvesInnermostLabelAndRejectsMissingLabels() throws {
        let target: Int32 = -7
        let other: Int32 = 12
        let innermostMatch: [Int32] = [target, other, target]
        let outerMatch: [Int32] = [target, other]
        let missing: [Int32] = [other, other]

        #expect(
            try LeanWasmBranchDepth.depth(for: target, in: innermostMatch)
                == swiftBranchDepth(for: target, in: innermostMatch)
        )
        #expect(
            try LeanWasmBranchDepth.depth(for: target, in: outerMatch)
                == swiftBranchDepth(for: target, in: outerMatch)
        )
        #expect(
            try LeanWasmBranchDepth.depth(for: 99, in: missing)
                == swiftBranchDepth(for: 99, in: missing)
        )
    }

    @Test
    func emitsOuterBranchDepthFromNestedBlocks() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let function = makeFunction(
            interner: interner,
            body: [
                .label(1),
                .label(2),
                .jump(2),
                .jump(1),
                .jump(2),
                .jump(1),
                .returnUnit,
            ]
        )
        let module = makeModule(arena: arena, function: function)
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: false)
        let body = try WasmFunctionEmission(ctx: context, function: function).emitBody()

        #expect(zip(body, body.dropFirst()).contains { $0 == WasmOpcode.br && $1 == 1 })
    }

    @Test
    func missingLabelReportsExistingWasmEmissionError() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let function = makeFunction(interner: interner, body: [.jump(99), .returnUnit])
        let module = makeModule(arena: arena, function: function)
        let diagnostics = DiagnosticEngine()
        var emissionError: WasmEmitterError?

        do {
            _ = try WasmEmitter().emitModule(
                module: module,
                interner: interner,
                symbols: nil,
                types: nil,
                entrySymbol: function.symbol,
                target: .wasmWASI,
                diagnostics: diagnostics
            )
        } catch let error as WasmEmitterError {
            emissionError = error
        }

        #expect(emissionError?.description == "wasm emitter: non-laminar control flow in 'main'")
        assertExpectedDiagnostics(
            [.error("KSWIFTK-WASM-0003", containing: "wasm emission failed")],
            in: diagnostics.diagnostics
        )
    }

    @Test
    func leanRuntimeFailureUsesDistinctWasmDiagnostic() {
        #expect(WasmEmitterError.nonLaminarControlFlow("main").diagnosticCode == "KSWIFTK-WASM-0003")
        #expect(WasmEmitterError.leanBranchDepthUnavailable("main").diagnosticCode == "KSWIFTK-WASM-0004")
    }

    @Test(.enabled(if: wasmBranchDepthNodePath != nil))
    func nestedBreakRunsUnderNodeWASI() throws {
        let node = try #require(wasmBranchDepthNodePath)
        let source = """
        fun main(): Int {
            var count = 0
            outer@ while (count < 3) {
                while (true) {
                    count += 1
                    break@outer
                }
            }
            return count
        }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-branch-depth-\(UUID().uuidString)")
                .path
            defer { try? FileManager.default.removeItem(atPath: outputPath + ".wasm") }
            let context = CompilationContext(
                options: CompilerOptions(
                    moduleName: "WasmBranchDepth",
                    inputs: [inputPath],
                    outputPath: outputPath,
                    emit: .executable,
                    target: .wasmWASI,
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )

            try runToLowering(context)
            try CodegenPhase().run(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

            let bytes = try Data(contentsOf: URL(fileURLWithPath: outputPath + ".wasm"))
            let execution = try runExportedMainUnderNode(Array(bytes), node: node)
            #expect(execution.exitCode == 0, "WASI run failed: \(execution.stderr)")
            #expect(execution.stdout == "1\n")
        }
    }

    private func makeFunction(
        interner: StringInterner,
        body: [KIRInstruction]
    ) -> KIRFunction {
        KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
    }

    private func swiftBranchDepth(for label: Int32, in activeStack: [Int32]) -> Int? {
        activeStack.lastIndex(of: label).map { activeStack.count - $0 - 1 }
    }

    private func makeModule(arena: KIRArena, function: KIRFunction) -> KIRModule {
        let declaration = arena.appendDecl(.function(function))
        return KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
            arena: arena
        )
    }

    private func runExportedMainUnderNode(_ bytes: [UInt8], node: String) throws -> CommandResult {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("wasm-branch-depth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let wasmPath = directory.appendingPathComponent("test.wasm").path
        let runnerPath = directory.appendingPathComponent("run.mjs").path
        try Data(bytes).write(to: URL(fileURLWithPath: wasmPath))
        let runner = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
        const { instance } = await WebAssembly.instantiate(
          fs.readFileSync(process.argv[2]),
          { wasi_snapshot_preview1: wasi.wasiImport }
        );
        console.log(instance.exports.main().toString());
        """
        try runner.write(toFile: runnerPath, atomically: true, encoding: .utf8)
        return try CommandRunner.run(executable: node, arguments: [runnerPath, wasmPath], timeout: 10)
    }
}
#endif
