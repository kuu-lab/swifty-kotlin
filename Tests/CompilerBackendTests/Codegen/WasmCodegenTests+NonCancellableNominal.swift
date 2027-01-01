import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func nonCancellableSingletonPreservesSourceNominalSupertypes() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            [("nonCancellable", "kk_non_cancellable_instance", 0), ("isType", "kk_op_is", 2)],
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
            const types=['kotlinx.coroutines.Job','kotlin.coroutines.AbstractCoroutineContextElement',
              'kotlin.coroutines.CoroutineContext.Element','kotlin.coroutines.CoroutineContext',
              'kotlin.coroutines.CoroutineContext.Key','kotlin.String'];
            for(let i=0;i<2;i++) {
              const e=(await WebAssembly.instantiate(mod,{})).exports;
              const n=e.nonCancellable();
              console.log(String(n!==0n&&n===e.nonCancellable()));
              for(const t of types) console.log(String(e.isType(n,token(t))===1n));
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        let expected = "true\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\n"
        #expect(run.stdout == expected + expected)
    }
}
