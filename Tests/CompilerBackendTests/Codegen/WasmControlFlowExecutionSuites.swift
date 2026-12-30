@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct WasmSuspendLoopControlFlowTests {
    @Test
    func emitsSuspendJoinAllAndRunsDispatcherRangeLoop() throws {
        let source = """
        class Job {
            suspend fun join() {}
        }

        class JobIterator {
            private var index = 0

            operator fun hasNext(): Boolean = index < 3

            operator fun next(): Job {
                index += 1
                return Job()
            }
        }

        class JobCollection {
            operator fun iterator(): JobIterator = JobIterator()
        }

        suspend fun JobCollection.joinAll() {
            val jobs = this
            for (job in jobs) {
                job.join()
            }
        }

        fun retry(): Boolean = false

        fun main(): Int {
            var visited = 0
            for (job in JobCollection()) {
                visited += 1
            }

            var last = 0
            for (i in 1..3) {
                last = i
            }

            do {
                if (retry()) continue
            } while (if (retry()) continue else false)

            return last * 10 + visited
        }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-suspend-join-all-\(UUID().uuidString)")
                .path
            let wasmPath = outputPath + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmSuspendJoinAll",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .executable,
                target: .wasmWASI,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )

            try runToLowering(context)
            try CodegenPhase().run(context)
            try assertNoDiagnosticErrors(context)

            let wasm = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            #expect(Array(wasm.prefix(8)) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])
            if let execution = try runExportedMainUnderNode(Array(wasm)) {
                #expect(execution.status == 0)
                #expect(execution.stdout == "33\n")
            }
        }
    }

    private func runExportedMainUnderNode(
        _ bytes: [UInt8]
    ) throws -> (stdout: String, stderr: String, status: Int32)? {
        guard let node = WasmCodegenTests().nodePath() else { return nil }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wasm-suspend-join-all-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wasmPath = dir.appendingPathComponent("test.wasm").path
        let runnerPath = dir.appendingPathComponent("run.mjs").path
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

        let result = try CommandRunner.run(
            executable: node,
            arguments: [runnerPath, wasmPath],
            timeout: 10
        )
        return (result.stdout, result.stderr, result.exitCode)
    }
}

extension WasmCodegenTests {

    @Test(arguments: [false, true])
    func controlFlowEmitsStructuredOrDispatcherAndRuns(useDispatcher: Bool) throws {
        let arena = KIRArena()
        let zero = arena.appendExpr(.unit)
        let one = arena.appendExpr(.unit)
        let output = arena.appendExpr(.unit)
        let loop: Int32 = -42
        let entry = SymbolID(rawValue: 1)
        let branch = KIRInstruction.jumpIfEqual(lhs: zero, rhs: one, target: loop)
        var body: [KIRInstruction] = [
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: one, value: .intLiteral(1)),
        ]
        if useDispatcher { body.append(.jumpIfNotNull(value: one, target: loop)) }
        body += [
            .label(loop),
            branch,
            .constValue(result: output, value: .stringLiteral(interner.intern("control flow"))),
            println(interner.intern("__kk_println_raw"), output),
            .returnUnit,
        ]
        let function = makeFunction(symbol: entry, name: "main", params: [], body: body)
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
        _ = context.wasmImportFDWrite()

        #expect((try LeanWasmControlFlowPlanner.plan(body) == nil) == useDispatcher)
        let bytes = try WasmFunctionEmission(ctx: context, function: function).emitBody().bytes
        #expect(bytes.contains(WasmOpcode.brTable) == useDispatcher)

        if nodePath() != nil {
            let run = try #require(try runUnderNode(emit(module, entry: entry)))
            #expect(run.status == 0)
            #expect(run.stdout == "control flow\n")
        }
    }

    @Test
    func controlFlowUnknownTargetReportsEmissionFailure() {
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        let function = makeFunction(symbol: entry, name: "missingTarget", params: [], body: [.label(0), .jump(8)])
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()

        let error = #expect(throws: WasmEmitterError.self) {
            try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil, entrySymbol: entry,
                target: .wasmWASI, diagnostics: diagnostics
            )
        }
        #expect(error?.description == "wasm emitter: non-laminar control flow in 'missingTarget'")
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-WASM-0003"])
    }
}
