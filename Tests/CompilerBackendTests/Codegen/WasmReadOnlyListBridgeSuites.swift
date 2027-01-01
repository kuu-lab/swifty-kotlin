@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func listBuilderBridgeReservesWritableStorageThenFreezesEscapedList() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func call(
            _ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
            thrown: KIRExprID? = nil
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(name), arguments: args, result: result,
                canThrow: thrown != nil, thrownResult: thrown
            ))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_collection_isEmpty_checked", argumentCount: 2))
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("newBuilder", "__kk_builder_list_new", 1, false),
            ("size", "__kk_list_size", 1, false),
            ("isEmpty", "__kk_collection_isEmpty_checked", 1, true),
            ("get", "__kk_list_get", 2, true),
            ("readOnly", "__kk_array_list_is_read_only", 1, false),
            ("add", "__kk_mutable_list_add", 2, true),
            ("set", "__kk_mutable_list_set", 3, true),
            ("addAt", "__kk_mutable_list_add_at", 3, true),
            ("removeAt", "__kk_mutable_list_removeAt", 2, true),
            ("clear", "__kk_mutable_list_clear_checked", 1, true),
            ("freeze", "__kk_builder_list_freeze", 1, false),
            ("typeID", "kk_object_type_id", 1, false),
            ("array", "kk_array_new", 1, false),
            ("listOf", "__kk_list_of", 2, false),
            ("arrayListOf", "__kk_array_list_of", 2, false),
            ("equal", "__kk_wasm_elem_eq", 2, false),
            ("arrayNulls", "kk_array_of_nulls", 1, true),
            ("arraySet", "kk_array_set", 3, false),
            ("iterator", "kk_iterable_iterator", 1, false),
            ("hasNext", "kk_iterator_hasNext", 1, false),
            ("next", "kk_iterator_next", 1, true),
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
            let result = call(wrapper.callee, args, &body, thrown: thrown)
            if let thrown {
                body.append(.storeGlobal(value: thrown, symbol: lastError))
            }
            body.append(.returnValue(result))
            function(Int32(index + 1), wrapper.name, params, body)
        }
        let error = arena.appendExpr(.unit)
        function(30, "lastError", [], [
            .loadGlobal(result: error, symbol: lastError), .returnValue(error),
        ])
        let literal = KIRExprKind.stringLiteral(interner.intern("hello"))
        let value = arena.appendExpr(literal)
        function(31, "hello", [], [
            .constValue(result: value, value: literal), .returnValue(value),
        ])
        let typeHash = Int64(bitPattern: StableFNV1a64.digest("kotlin.UnsupportedOperationException"))
            & ((Int64(1) << 55) - 1)
        function(32, "unsupportedType", [], [.returnValue(int(typeHash == 0 ? 1 : typeHash))])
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
        const nullWord=-(1n<<63n);
        for (const capacity of [0n,1n,4n,20n]) {
         const a=e.newBuilder(capacity);
         if(!a){ console.log("stub-zero"); continue; }
         assert.equal(e.size(a),0n);assert.equal(e.readOnly(a),0n);
         const mem=new DataView(e.memory.buffer), backing=Number(mem.getBigInt64(Number(a)+16,true));
         assert.equal(mem.getBigInt64(backing-8,true),capacity);
         e.add(a,1n);assert.equal(e.lastError(),0n);
         e.add(a,nullWord);assert.equal(e.lastError(),0n);
         e.add(a,3n);assert.equal(e.lastError(),0n);
         e.set(a,0n,9n);assert.equal(e.lastError(),0n);
         e.addAt(a,1n,8n);assert.equal(e.lastError(),0n);
         assert.equal(e.removeAt(a,2n),nullWord);assert.equal(e.lastError(),0n);
         const output=e.freeze(a);
         assert.equal(e.readOnly(a),1n);
         const controlStorage=e.array(3n);
         [9n,8n,3n].forEach((v,i)=>e.arraySet(controlStorage,BigInt(i),v));
         const control=e.listOf(controlStorage,3n), arrayList=e.arrayListOf(controlStorage,3n);
         assert.equal(e.isEmpty(e.listOf(controlStorage,0n)),1n);assert.equal(e.lastError(),0n);
         assert.equal(e.isEmpty(arrayList),0n);assert.equal(e.lastError(),0n);
         const calls=[()=>e.add(a,99n),()=>e.set(a,0n,99n),()=>e.addAt(a,0n,99n),()=>e.removeAt(a,0n),()=>e.clear(a)];
         const rejected=calls.map(f=>{f();const err=e.lastError();return err!==0n && e.typeID(err)===e.unsupportedType()});
         const iterator=e.iterator(output), values=[];
         while(e.hasNext(iterator)!==0n){values.push(String(e.next(iterator)));assert.equal(e.lastError(),0n)}
         const second=e.newBuilder(0n);[9n,8n,3n].forEach(v=>e.add(second,v));e.freeze(second);
         console.log([values.join(","),output===a,e.typeID(output)!==e.typeID(arrayList),e.equal(output,control)===1n,rejected.every(Boolean),e.equal(a,control)===1n,output!==second].join("|"));
        }
        // Internal bridge clamps negative capacity hints; Kotlin's public overload
        // checks negative capacity before calling it.
        const negative=e.newBuilder(-3n);
        assert.notEqual(negative,0n);
        {
         assert.equal(e.size(negative),0n);
         const mem=new DataView(e.memory.buffer), backing=Number(mem.getBigInt64(Number(negative)+16,true));
         assert.equal(mem.getBigInt64(backing-8,true),0n);
        }
        // A wasm32-impossible capacity must trap before attempting an overflowing
        // backing allocation. Separate instance because this is a nonthrowing fatal ABI.
        if(negative){
         const fatal=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {})).instance.exports;
         assert.throws(()=>fatal.newBuilder(2147483647n),WebAssembly.RuntimeError);
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Kotlin 2.4.20: buildList capacities 0, 1, 4, 20 preserve insertion
        // order, escaped identity, distinct non-ArrayList carrier, equality,
        // rejection of five writes after freeze, and independent builders.
        #expect(output.stdout == String(repeating: "9,8,3|true|true|true|true|true|true\n", count: 4))
    }
}

extension WasmCodegenTests {
    @Test
    func singletonListBridgePreservesErasedElementAndReadOnlyContract() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func call(
            _ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
            thrown: KIRExprID? = nil
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(name), arguments: args, result: result,
                canThrow: thrown != nil, thrownResult: thrown
            ))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("singleton", "__kk_singleton_list_of", 1, false),
            ("size", "__kk_list_size", 1, false),
            ("get", "__kk_list_get", 2, true),
            ("readOnly", "__kk_array_list_is_read_only", 1, false),
            ("iterator", "kk_iterable_iterator", 1, false),
            ("hasNext", "kk_iterator_hasNext", 1, false),
            ("next", "kk_iterator_next", 1, true),
            ("set", "__kk_mutable_list_set", 3, true),
            ("typeID", "kk_object_type_id", 1, false),
            ("array", "kk_array_new", 1, false),
            ("arraySet", "kk_array_set", 3, false),
            ("listOf", "__kk_list_of", 2, false),
            ("equal", "__kk_wasm_elem_eq", 2, false),
            ("newObj", "kk_object_new", 2, false),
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
            let result = call(wrapper.callee, args, &body, thrown: thrown)
            if let thrown {
                body.append(.storeGlobal(value: thrown, symbol: lastError))
            }
            body.append(.returnValue(result))
            function(Int32(index + 1), wrapper.name, params, body)
        }
        let error = arena.appendExpr(.unit)
        function(20, "lastError", [], [
            .loadGlobal(result: error, symbol: lastError), .returnValue(error),
        ])
        let literal = KIRExprKind.stringLiteral(interner.intern("hello"))
        let value = arena.appendExpr(literal)
        function(21, "hello", [], [
            .constValue(result: value, value: literal), .returnValue(value),
        ])
        let typeHash = Int64(bitPattern: StableFNV1a64.digest("kotlin.UnsupportedOperationException"))
            & ((Int64(1) << 55) - 1)
        function(22, "unsupportedType", [], [.returnValue(int(typeHash == 0 ? 1 : typeHash))])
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
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{});
        const e=instance.exports;
        const vals=[-(1n<<63n),0n,-42n,9223372036854775807n,1n,e.hello(),e.newObj(2n,123456n)];
        for(const v of vals){
         const a=e.singleton(v), b=e.singleton(v);
         if(!a || !b){console.log("stub-zero");continue}
         const size=e.size(a)===1n, got=e.get(a,0n)===v && e.lastError()===0n;
         const array=e.array(1n);e.arraySet(array,0n,v);
         const control=e.listOf(array,1n);
         const equal=e.equal(a,b)===1n && e.equal(a,control)===1n;
         const fresh=a!==b;
         const it=e.iterator(a), iterator=e.hasNext(it)===1n && e.next(it)===v && e.lastError()===0n && e.hasNext(it)===0n;
         e.set(a,0n,777n);const err=e.lastError();const readOnly=err!==0n && e.typeID(err)===e.unsupportedType() && e.readOnly(a)===1n;
         const retained=e.get(a,0n)===v;
         console.log([size,got,equal,fresh,iterator,readOnly,retained].join(","));
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Kotlin 2.4.20: size, element identity, equality, fresh list, iterator,
        // UnsupportedOperationException on set, and original element retained.
        #expect(output.stdout == String(repeating: "true,true,true,true,true,true,true\n", count: 7))
    }
}
