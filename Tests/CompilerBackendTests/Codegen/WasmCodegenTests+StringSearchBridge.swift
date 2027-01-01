import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test(arguments: [false, true])
    func stringSearchBridgeMatchesKotlinUTF16Matrix(includeBridge: Bool) throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        var wrappers = [
            ("forward", "__kk_wasm_string_index_of", 4),
            ("backward", "__kk_wasm_string_last_index_of", 4),
            ("char", "__kk_wasm_char_to_string", 1),
        ]
        if includeBridge { wrappers.append(("search", "__kk_string_search_flat", 4)) }
        appendWasmRuntimeWrapperDeclarations(wrappers, arena: arena, type: type, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction)
        for (index, text) in ["", "a", "ababa", "aaaa", "A😀Z", "😀", "é", "e\u{0301}", "あ", "a\u{0}b", "aA"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(20 + index)), name: "s\(index)", params: [],
                body: [.constValue(result: value, value: literal), .returnValue(value)]
            ))))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let js = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil)
        let wasi = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmWASI, diagnostics: nil)
        #expect(js.stubbedCallees.isEmpty)
        #expect(wasi.stubbedCallees.isEmpty)
        guard js.stubbedCallees.isEmpty, wasi.stubbedCallees.isEmpty, nodePath() != nil else { return }
        let script = """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        import { WASI } from "node:wasi";
        const wasi = new WASI({version: "preview1", args: [], env: {}, returnOnExit: true});
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {wasi_snapshot_preview1: wasi.wasiImport});
        const e=instance.exports;
        const strings=[...Array.from({length:11},(_,i)=>e["s"+i]()),e.char(0xd83dn),e.char(0xde00n)];
        const starts=[-2147483648n,-5n,-1n,0n,1n,2n,3n,4n,5n,8n,2147483647n];
        const bridge=\(includeBridge ? "true" : "false");
        let hash=14695981039346656037n,count=0;
        for(const source of strings) for(const needle of strings) for(const start of starts) for(const backwards of [0n,1n]) {
          const expected=(backwards===0n?e.forward:e.backward)(source,needle,start,0n);
          const actual=bridge?e.search(source,needle,start,backwards):expected;
          assert.equal(actual,expected);
          if(bridge && backwards!==0n) {
            assert.equal(e.search(source,needle,start,-1n),expected);
            assert.equal(e.search(source,needle,start,2n),expected);
          }
          const bits=BigInt.asUintN(32,actual);
          for(let shift=0n;shift<=24n;shift+=8n) hash=BigInt.asUintN(64,(hash^((bits>>shift)&255n))*1099511628211n);
          count++;
        }
        console.log(count+":"+hash.toString(16));
        """
        for bytes in [js.bytes, wasi.bytes] {
            let run = try runUnderNode(bytes, script: script)
            let result = try #require(run)
            #expect(result.status == 0, Comment(rawValue: result.stderr))
            // Pinned Kotlin 2.4.20: both search directions, raw UTF-16 units.
            #expect(result.stdout == "3718:c35291c59dd9d105\n")
        }
    }

    @Test func stringSearchBridgeRejectsIncorrectArity() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("missingDirection", "__kk_string_search_flat", 3),
            ("extraArgument", "__kk_string_search_flat", 5),
        ], arena: arena, type: type, interner: interner, declarations: &declarations, buildWrapper: makeFunction)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let emission = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
                entrySymbol: nil, target: target, diagnostics: nil)
            #expect(emission.unresolvedCallees == [3, 5].map {
                WasmStubRecord(callee: "__kk_string_search_flat", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }
}
