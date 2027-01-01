import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func nestedListViewsRespectIntermediateFreezeWithoutFreezingSiblings() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let errorSymbol = SymbolID(rawValue: 900)
        var fixture = WasmRuntimeKIRFixture(
            arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: errorSymbol, type: type)))],
            buildWrapper: makeFunction)
        let wrappers: [(String, String, Int, Bool)] = [
            ("mutable", "__kk_array_list_of", 2, false),
            ("add", "__kk_wasm_mutable_list_add_storage", 2, true),
            ("view", "kk_list_subList", 3, true),
            ("freeze", "__kk_builder_list_freeze", 1, false),
            ("readOnly", "__kk_array_list_is_read_only", 1, false),
            ("set", "__kk_wasm_mutable_list_set_storage", 3, true),
            ("get", "__kk_list_get", 2, true),
            ("sort", "__kk_wasm_stable_sort_with", 2, true),
            ("natural", "__kk_wasm_natural_order", 0, false),
            ("modcount", "__kk_wasm_list_modcount", 1, false),
            ("isType", "kk_op_is", 2, false),
        ]
        for (i, w) in wrappers.enumerated() {
            let p = fixture.param(w.2)
            let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(a, p).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let thrown = w.3 ? arena.appendExpr(.unit) : nil
            let result = fixture.call(w.1, a, &body, thrown: thrown)
            if let thrown { body.append(.storeGlobal(value: thrown, symbol: errorSymbol)) }
            body.append(.returnValue(result))
            fixture.function(Int32(10 + i), w.0, p, body)
        }
        let error = arena.appendExpr(.unit)
        fixture.function(50, "lastError", [], [.loadGlobal(result: error, symbol: errorSymbol), .returnValue(error)])
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
            const token=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (((h&((1n<<55n)-1n))||1n)<<9n)|6n};
            const U=token('kotlin.UnsupportedOperationException'), C=token('kotlin.ConcurrentModificationException');
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            const root=e.mutable(0n,0n);for(const v of [3n,2n,1n,0n])e.add(root,v);
            const parent=e.view(root,1n,3n),child=e.view(parent,0n,2n),grand=e.view(child,1n,2n),sibling=e.view(root,1n,3n);
            const epoch=e.modcount(root);
            check(e.freeze(parent)===parent,'freeze identity');
            check([root,parent,child,grand,sibling].map(x=>e.readOnly(x)).join(':')==='0:1:0:0:0','local read-only flags');
            for(const x of [child,grand]){e.set(x,0n,99n);check(e.isType(e.lastError(),U)===1n,'nested set UOE')}
            check(e.get(root,1n)===2n&&e.get(root,2n)===1n,'failed set unchanged');
            e.sort(child,e.natural());check(e.isType(e.lastError(),U)===1n,'nested sort UOE');
            check(e.get(root,1n)===2n&&e.get(root,2n)===1n,'failed sort unchanged');
            check(e.set(sibling,0n,8n)===2n&&e.lastError()===0n,'sibling remains writable');
            check(e.get(child,0n)===8n&&e.get(grand,0n)===1n,'live readonly views');
            check(e.set(root,2n,7n)===1n&&e.lastError()===0n,'root remains writable');
            check(e.get(grand,0n)===7n&&e.modcount(root)===epoch,'nonstructural writes retain epoch');
            e.sort(sibling,e.natural());check(e.lastError()===0n&&e.get(root,1n)===7n&&e.get(root,2n)===8n,'sibling sort');
            check(e.get(child,0n)===7n&&e.get(grand,0n)===8n,'nested views share storage');
            e.add(root,9n);for(const x of [parent,child,grand,sibling]){e.get(x,0n);check(e.isType(e.lastError(),C)===1n,'root structural edit stales all views')}
            console.log('ok');
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\n")
    }
}
