@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func stringInternCanonicalizesLiteralAndDynamicUTF16Identity() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let wrappers: [(name: String, callee: String, arity: Int)] = [
            ("intern", "__kk_string_intern", 1),
            ("char", "__kk_wasm_char_to_string", 1),
            ("concat", "__kk_string_concat_flat", 2),
            ("compare", "__kk_string_compareTo_member", 2),
        ]
        for (index, wrapper) in wrappers.enumerated() {
            let params = (0..<wrapper.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(wrapper.callee), arguments: args,
                result: result, canThrow: false, thrownResult: nil
            ))
            body.append(.returnValue(result))
            function(Int32(index + 1), wrapper.name, params, body)
        }
        // Separate real KIR literal sites must share canonical identity,
        // including a literal first reached *after* an explicit intern.
        let literals = [
            ("empty", ""),
            ("literal", "intern-pool-literal-239"),
            ("literalAgain", "intern-pool-literal-239"),
            ("lateLiteral", "late-literal"),
        ]
        for (index, pair) in literals.enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(pair.1))
            let value = arena.appendExpr(literal)
            function(Int32(index + 10), pair.0, [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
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
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {});
        const e=instance.exports;
        function make(...units){
         let s=e.empty();
         for(const u of units) s=e.concat(s,e.char(BigInt(u)));
         return s;
        }
        const cases=[[],[65,66,67],[0,65,0],[233,12288],[55357,56832],[55296],[57343],[55296,65,57343],[101,769],[233]];
        for(const c of cases){
         const first=make(...c),second=make(...c),canonical=e.intern(first);
         if(!canonical){console.log("stub-zero");continue}
         console.log([e.compare(first,second)===0n,canonical===e.intern(second),canonical===e.intern(canonical),e.compare(canonical,first)===0n].join(","));
        }
        const literal=e.literal(),dynamic=make(...Array.from("intern-pool-literal-239",c=>c.charCodeAt(0)));
        console.log([literal===e.literalAgain(),literal===e.intern(dynamic),literal!==dynamic,literal===e.intern(literal)].join(","));
        const beforeLiteral=e.intern(make(...Array.from("late-literal",c=>c.charCodeAt(0))));
        console.log(beforeLiteral===e.lateLiteral());
        const a=make(300,301,302),b=make(300,301,302);
        console.log([a!==b,a===e.intern(a),a===e.intern(b)].join(","));
        const representatives=Array.from({length:300},(_,i)=>make(0x500+i,0x1000));
        console.log(representatives.every((r,i)=>r===e.intern(r)&&r===e.intern(make(0x500+i,0x1000))));
        console.log(new Set(representatives).size===300);
        console.log(e.intern(make(101,769))!==e.intern(make(233)));
        // A real immutable String carrier can contain adjacent surrogate encodings
        // produced by an existing noncanonical internal path. Build a verification-only
        // alternate six-byte payload before its first use; it has the same two Kotlin
        // UTF-16 units as the four-byte supplementary scalar.
        const alternate=make(0x6c34,0x6c34);
        const view=new DataView(e.memory.buffer), ptr=Number(view.getBigInt64(Number(alternate),true));
        assert.equal(view.getBigInt64(Number(alternate)+16,true),6n);
        new Uint8Array(e.memory.buffer,ptr,6).set([0xed,0xa0,0xbd,0xed,0xb8,0x80]);
        const canonical=make(55357,56832);
        assert.equal(e.compare(alternate,canonical),0n);
        assert.equal(e.intern(alternate),e.intern(canonical));
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        let expected = String(repeating: "true,true,true,true\n", count: 11)
            + "true\ntrue,true,true\ntrue\ntrue\ntrue\n"
        #expect(output.stdout == expected)
    }
}
