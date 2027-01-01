import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func jobKeyCompanionPreservesIdentityAndKeyConformance() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            [("key", "kk_job_key", 0), ("nonCancellable", "kk_non_cancellable_instance", 0),
             ("isType", "kk_op_is", 2)],
            arena: arena, type: type, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const token=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return BigInt.asIntN(64,(((h&((1n<<55n)-1n))||1n)<<9n)|6n)};
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            for(let i=0;i<2;i++) {
              const e=(await WebAssembly.instantiate(mod,{})).exports;
              const a=e.key(),b=e.key(),n=e.nonCancellable();
              check(a!==0n&&a===b&&a===e.key(),'canonical Job.Key');
              check(e.isType(a,token('kotlin.coroutines.CoroutineContext.Key'))===1n,'Key interface');
              check(e.isType(a,token('kotlinx.coroutines.Job.Key'))===1n,'Job.Key nominal identity');
              check(e.isType(a,token('kotlinx.coroutines.Job'))===0n,'key is not a job');
              check(a!==n&&n===e.nonCancellable(),'distinct noncancellable singleton');
              console.log('ok');
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\nok\n")
    }

    @Test func jobKeyCompanionRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_job_key", argumentCount: 0))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let context = WasmModuleContext(
                kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for arity in [1, 2] { _ = context.emittedHelperIndex(for: "kk_job_key", argumentCount: arity) }
            #expect(context.unresolvedCallees == [1, 2].map {
                WasmStubRecord(callee: "kk_job_key", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }
}
