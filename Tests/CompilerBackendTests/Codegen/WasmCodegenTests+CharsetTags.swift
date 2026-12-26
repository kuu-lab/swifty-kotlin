@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func charsetPrivateTagsAndCanonicalNames() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let tags = [
            "__kk_charset_utf_8",
            "__kk_charset_iso_8859_1",
            "__kk_charset_us_ascii",
            "__kk_charset_utf_16",
            "__kk_charset_utf_16be",
            "__kk_charset_utf_16le",
            "__kk_charset_utf_32",
            "__kk_charset_utf_32be",
            "__kk_charset_utf_32le",
        ]
        var declarations: [KIRDeclID] = []
        func add(_ index: Int, name: String, callee: String, arity: Int) {
            let params = (0..<arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(callee), arguments: args,
                result: result, canThrow: false, thrownResult: nil
            ))
            body.append(.returnValue(result))
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)), name: name, params: params, body: body
            ))))
        }
        for (index, tag) in tags.enumerated() {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(tag, argumentCount: 0))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(tag, argumentCount: 1))
            add(index, name: "tag\(index)", callee: tag, arity: 0)
        }
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_charset_name", argumentCount: 0))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_charset_name", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_charset_name", argumentCount: 2))
        add(9, name: "name", callee: "__kk_charset_name", arity: 1)
        add(10, name: "length", callee: "kk_string_length", arity: 1)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        import assert from "node:assert/strict";
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{});
        const e=instance.exports;
        for(let i=0;i<9;i++){
         const tag=e["tag"+i](),h=e.name(tag);
         assert.notEqual(h,0n);
         assert.equal(tag,BigInt(i));
         const v=new DataView(e.memory.buffer),p=Number(h);
         const s=new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,Number(v.getBigInt64(p,true)),Number(v.getBigInt64(p+16,true))));
         console.log(i+":"+s+": "+e.length(h));
        }
        for(const bad of [-1n,9n,9223372036854775807n])assert.throws(()=>e.name(bad),WebAssembly.RuntimeError);
        """)
        #expect(run?.status == 0)
        #expect(run?.stdout == """
        0:UTF-8: 5
        1:ISO-8859-1: 10
        2:US-ASCII: 8
        3:UTF-16: 6
        4:UTF-16BE: 8
        5:UTF-16LE: 8
        6:UTF-32: 6
        7:UTF-32BE: 8
        8:UTF-32LE: 8

        """)
    }
}
