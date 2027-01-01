import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func stringEncodingAliasesPreserveCanonicalByteArrays() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
        let wrappers: [(String, String, Int)] = [
            ("toBytes", "__kk_string_toByteArray_flat", 1),
            ("encode", "__kk_string_encodeToByteArray_flat", 1),
            ("toCharset", "__kk_string_toByteArray_charset_flat", 2),
            ("range", "__kk_string_encodeToByteArray_range_flat", 3),
            ("charset", "__kk_string_encodeToByteArray_charset_flat", 2),
            ("char", "__kk_wasm_char_to_string", 1),
            ("concat", "__kk_string_concat_flat", 2),
            ("size", "kk_array_size", 1), ("get", "kk_array_get", 2),
            ("typeID", "kk_object_type_id", 1), ("length", "kk_string_length", 1),
        ]
        for (i, w) in wrappers.enumerated() {
            let p = fixture.param(w.2)
            let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(a, p).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = fixture.call(w.1, a, &body)
            body.append(.returnValue(result))
            fixture.function(Int32(i + 1), w.0, p, body)
        }
        let literal = KIRExprKind.stringLiteral(interner.intern(""))
        let empty = arena.appendExpr(literal)
        fixture.function(30, "empty", [], [.constValue(result: empty, value: literal), .returnValue(empty)])
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let wasi = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: nil)
        #expect(wasi.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            import assert from 'node:assert/strict';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const e=(await WebAssembly.instantiate(mod,{})).exports;
            const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
            const bytes=h=>{
              assert.notEqual(h,0n);
              assert.equal(e.typeID(h),hash('kotlin.ByteArray'));
              return Array.from({length:Number(e.size(h))},(_,i)=>String(e.get(h,BigInt(i)))).join(',');
            };
            const make=units=>units.reduce((s,u)=>e.concat(s,e.char(BigInt(u))),e.empty());
            const cases=[[],[65,66,67],[0,127,128,255,256],[0x20AC,0xFFFF],[0xD83D,0xDE00],[0xD800],[0xDC00],[0xD800,65],[65,0xDC00],[0xD800,0xD800,0xDC00,0xDC00],[65,0xD83D,0xDE00,66,0xD800,0xDC00,0xFEFF]];
            for(let i=0;i<cases.length;i++){
              const s=make(cases[i]);assert.equal(e.length(s),BigInt(cases[i].length));
              const a=e.toBytes(s),b=e.encode(s),r=e.range(s,0n,e.length(s));
              assert.equal(bytes(a),bytes(r));assert.equal(bytes(b),bytes(r));
              assert.notEqual(a,b);assert.notEqual(a,e.toBytes(s));
              console.log(i+',default:'+bytes(a));
              for(let tag=0n;tag<9n;tag++){
                const old=e.charset(s,tag),alias=e.toCharset(s,tag);
                assert.equal(bytes(alias),bytes(old));assert.notEqual(alias,old);
              }
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        // Pinned Kotlin 2.4.20 full-string UTF-8; the existing explicit
        // Charset fixture independently pins all nine tag outputs.
        #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0,default:
        1,default:65,66,67
        2,default:0,127,-62,-128,-61,-65,-60,-128
        3,default:-30,-126,-84,-17,-65,-65
        4,default:-16,-97,-104,-128
        5,default:63
        6,default:63
        7,default:63,65
        8,default:65,63
        9,default:63,-16,-112,-128,-128,63
        10,default:65,-16,-97,-104,-128,66,-16,-112,-128,-128,-17,-69,-65
        """)
    }

    @Test func stringEncodingAliasesRejectInvalidArity() {
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            let rows: [(String, Int)] = [
                ("__kk_string_encodeToByteArray_flat", 1),
                ("__kk_string_toByteArray_charset_flat", 2),
                ("__kk_string_toByteArray_flat", 1),
            ]
            var expected: [WasmStubRecord] = []
            for (callee, arity) in rows {
                #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: arity))
                for invalid in [0, arity + 1] {
                    _ = ctx.emittedHelperIndex(for: callee, argumentCount: invalid)
                    expected.append(WasmStubRecord(callee: callee, argumentCount: invalid, target: target, reason: .invalidArity))
                }
            }
            #expect(ctx.unresolvedCallees == expected)
        }
    }
}
