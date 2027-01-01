import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func explicitEmptyListIsCanonicalAndDistinctFromMutableStorage() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        let wrappers: [(String, String, Int)] = [
            ("empty", "__kk_emptyList", 0),
            ("mutable", "__kk_array_list_of", 2),
            ("singleton", "__kk_singleton_list_of", 1),
            ("size", "__kk_list_size", 1),
            ("add", "__kk_wasm_mutable_list_add_storage", 2),
        ]
        appendWasmRuntimeWrapperDeclarations(
            wrappers, arena: arena, type: type, interner: interner,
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
            const e=(await WebAssembly.instantiate(mod,{})).exports;
            const a=e.empty(), b=e.empty(), m=e.mutable(0n,0n), n=e.mutable(0n,0n), s=e.singleton(7n);
            console.log([a!==0n,a===b,a!==m,m!==n,a!==s].join(':'));
            e.add(m,12n);
            console.log([e.size(a),e.size(b),e.size(m),e.size(n),e.size(s)].join(':'));
            console.log(String(e.empty()===a));
            const f=(await WebAssembly.instantiate(mod,{})).exports, c=f.empty(), d=f.mutable(0n,0n);
            f.add(d,15n);
            console.log([c===f.empty(),c!==d,f.size(c),f.size(d),e.size(a),e.size(m)].join(':'));
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
            true:true:true:true:true
            0:0:1:0:1
            true
            true:true:0:1:0:1
            """)
    }

    @Test func explicitEmptyListRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_emptyList", argumentCount: 0))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let context = WasmModuleContext(
                kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            let invalid = [1, 2]
            for arity in invalid {
                _ = context.emittedHelperIndex(for: "__kk_emptyList", argumentCount: arity)
            }
            #expect(context.unresolvedCallees == invalid.map {
                WasmStubRecord(callee: "__kk_emptyList", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }

}
