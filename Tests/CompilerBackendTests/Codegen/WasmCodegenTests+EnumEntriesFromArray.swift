@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func enumEntriesFromArrayPreservesIndependentNominalBackedViews() throws {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_enum_entries_from_array", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_enum_entries_from_array", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_enum_entries_from_array", argumentCount: 2))
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        let declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        var fixture = WasmRuntimeKIRFixture(
          arena: arena, type: type, interner: interner,
          initialDeclarations: declarations, buildWrapper: makeFunction)
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("entries", "__kk_enum_entries_from_array", 1, false),
            ("cached", "__kk_enum_make_entries_list_cached", 3, false),
            ("valuesArray", "__kk_enum_make_values_array", 3, false),
            ("registerValues", "__kk_enum_register_values", 3, false),
            ("externalValues", "__kk_enum_values_for_token", 1, false),
            ("enumBox", "kk_enum_box_ordinal", 3, false),
            ("array", "kk_array_new", 1, false),
            ("arraySet", "kk_array_set", 3, false),
            ("tag", "kk_array_tag_type", 2, false),
            ("size", "__kk_list_size", 1, false),
            ("get", "__kk_enum_entries_get", 2, true),
            ("is", "kk_op_is", 2, false),
            ("empty", "__kk_list_is_empty", 1, false),
            ("readOnly", "__kk_array_list_is_read_only", 1, false),
            ("set", "__kk_mutable_list_set", 3, true),
            ("typeID", "kk_object_type_id", 1, false),
            ("component", "__kk_array_component_type", 2, false),
            ("cast", "kk_array_op_safe_cast", 3, false),
        ]
        for (index, wrapper) in wrappers.enumerated() {
            let params = (0..<wrapper.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            body.append(.storeGlobal(value: int(0), symbol: lastError))
            let thrown = wrapper.canThrow ? arena.appendExpr(.unit) : nil
            let result = fixture.call(wrapper.callee, args, &body, thrown: thrown)
            if let thrown {
                body.append(.storeGlobal(value: thrown, symbol: lastError))
            }
            body.append(.returnValue(result))
            fixture.function(Int32(index + 1), wrapper.name, params, body)
        }
        let error = arena.appendExpr(.unit)
        fixture.function(20, "lastError", [], [
            .loadGlobal(result: error, symbol: lastError), .returnValue(error),
        ])
        let literal = KIRExprKind.stringLiteral(interner.intern("hello"))
        let value = arena.appendExpr(literal)
        fixture.function(21, "hello", [], [
            .constValue(result: value, value: literal), .returnValue(value),
        ])
        for (index, name) in [
            "kotlin.Array", "kotlin.enums.EnumEntries", "example.E",
            "kotlin.UnsupportedOperationException", "kotlin.IndexOutOfBoundsException",
        ].enumerated() {
            let hash = Int64(bitPattern: StableFNV1a64.digest(name)) & ((Int64(1) << 55) - 1)
            fixture.function(Int32(30 + index), "type" + String(index), [], [.returnValue(int(hash == 0 ? 1 : hash))])
        }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const nominal=(e.type1()<<9n)|6n;
        const a=e.enumBox(0n,e.hello(),e.type2()), b=e.enumBox(1n,e.hello(),e.type2()), c=e.enumBox(2n,e.hello(),e.type2());
        const token=(e.type2()<<9n)|6n;
        const source=e.array(3n);
        e.arraySet(source,0n,a);e.arraySet(source,1n,b);e.arraySet(source,2n,c);
        const values=e.valuesArray(source,2n,e.type2());
        e.registerValues(token,values,2n);
        const first=e.externalValues(token),second=e.externalValues(token);
        if(first===second || first===values || values===source)throw Error('enum array alias');
        const arrayToken=(e.type0()<<9n)|6n;
        for (const value of [values,first,second]) {
          if(e.cast(value,arrayToken,e.component(token,0n))!==value)throw Error('missing enum component');
          if(e.cast(value,arrayToken,e.component(2n,0n))!==-(1n<<63n))throw Error('wrong enum component accepted');
        }
        e.arraySet(first,0n,c);
        const view=e.entries(second);
        if(e.size(view)!==2n || e.get(view,0n)!==a || e.get(view,1n)!==b)throw Error('registered enum values');
        for(const tagged of [false,true]){
         let ar=e.array(3n);e.arraySet(ar,0n,c);e.arraySet(ar,1n,a);e.arraySet(ar,2n,b);if(tagged)e.tag(ar,e.type0());
         const x=e.entries(ar), y=e.entries(ar);
         if(!x || !y)throw Error('zero-stub')
         console.log([e.size(x),e.get(x,0n)===c,e.get(x,1n)===a,e.get(x,2n)===b,e.is(x,nominal)===1n,x===y].join(','));
         e.arraySet(ar,1n,c);console.log([e.get(x,1n)===c,e.get(y,1n)===c].join(','));
         let er=e.array(0n);if(tagged)e.tag(er,e.type0());const z=e.entries(er);console.log([e.size(z),e.empty(z)===1n].join(','));
         if(e.readOnly(x)!==1n || e.readOnly(z)!==1n) throw Error('readOnly flag');
         e.set(x,0n,a);if(!e.lastError() || e.typeID(e.lastError())!==e.type3() || e.get(x,0n)!==c) throw Error('mutation not rejected');
         e.get(x,-1n);if(!e.lastError() || e.typeID(e.lastError())!==e.type4()) throw Error('invalid index');
         const cached=e.cached(ar,3n,e.type2()+BigInt(tagged));if(cached!==e.cached(ar,3n,e.type2()+BigInt(tagged)) || cached===x || e.get(cached,1n)!==c)throw Error('cache changed');
        }
        for(const raw of [0n,-(1n<<63n),1n,e.hello(),a]){const x=e.entries(raw);if(x===0n)throw Error('invalid raw zero-stub');if(e.size(x)!==0n || e.is(x,nominal)!==1n)throw Error('invalid raw fallback')}
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        let stock = """
        3,true,true,true,true,false
        true,true
        0,true

        """
        #expect(output.stdout == stock + stock)
    }
}
