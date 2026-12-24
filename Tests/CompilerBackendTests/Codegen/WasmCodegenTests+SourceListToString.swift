@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func sourceArrayListToStringUsesExistingCollectionRenderer() throws {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_list_to_string", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_list_to_string", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_list_to_string", argumentCount: 2))
        let arena = KIRArena(), type = TypeSystem().anyType
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("render", "kk_list_to_string", 1, false),
            ("internalRender", "__kk_wasm_list_to_string", 1, false),
            ("array", "kk_array_new", 1, false),
            ("arraySet", "kk_array_set", 3, false),
            ("mutable", "__kk_array_list_of", 2, false),
            ("clear", "__kk_mutable_list_clear_checked", 1, true),
            ("add", "__kk_mutable_list_add", 2, true),
            ("strLen", "kk_string_length", 1, false),
            ("strGet", "kk_string_get", 2, false),
            ("boxInt", "kk_box_int", 1, false),
        ]
        var declarations = wrappers.enumerated().map { index, wrapper in
            let params = (0..<wrapper.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(wrapper.callee), arguments: args, result: result,
                canThrow: wrapper.canThrow, thrownResult: wrapper.canThrow ? arena.appendExpr(.unit) : nil
            ))
            body.append(.returnValue(result))
            return arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)),
                name: wrapper.name, params: params, body: body
            )))
        }
        let literal = KIRExprKind.stringLiteral(interner.intern("hello"))
        let value = arena.appendExpr(literal)
        declarations.append(arena.appendDecl(.function(makeFunction(
            symbol: SymbolID(rawValue: 20), name: "hello", params: [],
            body: [.constValue(result: value, value: literal), .returnValue(value)]
        ))))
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
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const nil=-(1n<<63n);
        function list(vals) {
          const a=e.array(BigInt(vals.length));
          vals.forEach((v,i)=>e.arraySet(a,BigInt(i),v));
          return e.mutable(a,BigInt(vals.length));
        }
        function read(p) {
          if(p===0n)return '<zero-stub>';
          let s='';
          for(let i=0n;i<e.strLen(p);i++) s+=String.fromCharCode(Number(e.strGet(p,i)));
          return s;
        }
        function report(x){console.log(read(e.render(x))+'|'+read(e.internalRender(x)))}
        for(const vals of [[],[e.hello()],[e.boxInt(7n),nil,e.boxInt(-9n)],
                           [e.hello(),nil,e.hello()]]) report(list(vals));
        let x=list([e.boxInt(4n)]);e.add(x,e.hello());report(x);e.clear(x);report(x);
        report(list([list([e.hello()]),list([])]));
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        []|[]
        [hello]|[hello]
        [7, null, -9]|[7, null, -9]
        [hello, null, hello]|[hello, null, hello]
        [4, hello]|[4, hello]
        []|[]
        [[hello], []]|[[hello], []]
        """)
    }
}
