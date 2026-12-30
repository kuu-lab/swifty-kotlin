#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeMergedContextTests {
    @Test(.enabled(if: LLVMCAPIBindings.loadUsable()?.supportsBitcodeContextRemapping == true))
    func bitcodeRemapOwnsItsDestinationContextAfterSourceAndBufferDisposal() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        try #require(bindings.supportsBitcodeContextRemapping)
        let verify = try #require(bindings.verifyModuleFn)
        let destination = try #require(bindings.createContext())
        defer { bindings.disposeContext(destination) }
        let primary = try #require(bindings.createModule(name: "primary", context: destination))
        defer { bindings.disposeModule(primary) }

        func makeRemappedModule() throws -> LLVMCAPIBindings.LLVMModuleRef {
            let worker = try #require(bindings.createContext())
            defer { bindings.disposeContext(worker) }
            let source = try #require(bindings.createModule(name: "worker", context: worker))
            defer { bindings.disposeModule(source) }
            let int64 = try #require(bindings.int64Type(context: worker))
            let signature = try #require(bindings.functionType(returnType: int64, parameters: [], isVarArg: false))
            let fn = try #require(bindings.addFunction(module: source, name: "foreign", functionType: signature))
            let block = try #require(bindings.appendBasicBlock(context: worker, function: fn, name: "entry"))
            let builder = try #require(bindings.createBuilder(context: worker))
            defer { bindings.disposeBuilder(builder) }
            bindings.positionBuilder(builder, at: block)
            _ = bindings.buildRet(builder, value: bindings.constInt(int64, value: 42))
            let buffer = try #require(bindings.serializeModuleBitcode(source))
            defer { bindings.disposeBitcodeBuffer(buffer) }
            return try #require(bindings.parseModuleBitcode(buffer, in: destination))
        }

        let remapped = try makeRemappedModule() // source module/context and buffer are already gone
        try #require(bindings.linkModules(destination: primary, source: remapped))
        var message: UnsafeMutablePointer<CChar>?
        defer { if let message { bindings.disposeMessageFn(message) } }
        #expect(verify(primary, 2, &message) == 0, "\(message.map { String(cString: $0) } ?? "LLVM verifier failed")")
        let ir = try #require(bindings.printModule(primary))
        #expect(ir.contains("define i64 @foreign()"))
        #expect(ir.contains("ret i64 42"))
    }

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable()?.supportsBitcodeContextRemapping == true), arguments: [2, 4])
    func mergedOptimizedIRAndObjectVerifyAndRun(jobs: Int) throws {
        try withTemporaryFile(contents: """
        var total = 40
        fun first(x: Int): Int = x + 1
        fun second(x: Int): Int { total += first(x); return total }
        fun main() {
            val result = second(1)
            val check = IntArray(1)
            check[if (result == 42) 0 else 1] = 7
        }
        """) { path in
            let dir = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: dir) }
            let options = CompilerOptions(
                moduleName: "MergedVerified", inputs: [path], outputPath: dir.appendingPathComponent("run").path,
                emit: .executable, target: .hostDefault(), optLevel: .O2,
                frontendFlags: ["codegen-parallel", "jobs=\(jobs)"], includeStdlib: false
            )
            let ctx = makeBackendTestContext(options: options)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            let bindings = try #require(LLVMCAPIBindings.loadUsable())
            try #require(bindings.supportsBitcodeContextRemapping)
            let timer = PhaseTimer()
            let emitter = NativeEmitter(
                target: options.target, optLevel: .O2, debugInfo: false, bindings: bindings,
                module: try #require(ctx.kir), interner: ctx.interner, moduleName: options.moduleName,
                typeSystem: ctx.sema?.types, symbols: ctx.sema?.symbols, sourceManager: ctx.sourceManager,
                parallelJobs: jobs, phaseTimer: timer
            )
            timer.beginPhase("Codegen")
            try emitter.emitLLVMIR(outputPath: dir.appendingPathComponent("run.ll").path)
            let object = dir.appendingPathComponent("run.o").path
            try emitter.emitObject(outputPath: object)
            timer.endPhase()
            let phase = try #require(timer.phaseRecords.first)
            func names(_ records: [PhaseTimer.PhaseRecord]) -> [String] {
                records.flatMap { [$0.name] + names($0.subRecords) }
            }
            #expect(names(phase.subRecords).filter { $0 == "IR/partition merge" }.count == 2)
            ctx.storeGeneratedObjectPath(object)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: options.outputPath, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stdout.isEmpty)
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
