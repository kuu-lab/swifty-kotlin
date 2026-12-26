@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func platformExceptionConstructorsAndNullableThrowableFields() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let wrappers: [(name: String, callee: String, arity: Int)] = [
            ("sql", "__kk_jdbc_sql_exception_new", 0),
            ("sqlMessage", "__kk_jdbc_sql_exception_new_message", 1),
            ("new", "__kk_array_store_exception_new", 0),
            ("newMessage", "__kk_array_store_exception_new_message", 1),
            ("control", "__kk_illegal_state_exception_new", 0),
            ("root", "__kk_exception_new_message", 1),
            ("typeID", "kk_object_type_id", 1),
            ("assignable", "$__kk_wasm_is_assignable", 2),
            ("message", "__kk_throwable_message", 1),
            ("cause", "__kk_throwable_cause", 1),
            ("toString", "__kk_throwable_toString", 1),
            ("initCause", "__kk_throwable_initCause", 2),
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
        for (index, text) in ["", "wrong component", "root", "java.lang.ArrayStoreException", "java.sql.SQLException", "database operation"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            function(Int32(20 + index), "literal\(index)", [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
        let types = [
            "java.lang.ArrayStoreException", "kotlin.RuntimeException", "kotlin.Exception",
            "kotlin.Throwable", "kotlin.IndexOutOfBoundsException", "java.sql.SQLException", "kotlin.Error",
        ]
        for (index, name) in types.enumerated() {
            function(Int32(30 + index), "type\(index)", [], [
                .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID(name))),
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
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_array_store_exception_new", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_array_store_exception_new", argumentCount: 1))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_array_store_exception_new_message", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_array_store_exception_new_message", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_array_store_exception_new_cause"))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_jdbc_sql_exception_new", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_jdbc_sql_exception_new", argumentCount: 1))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_jdbc_sql_exception_new_message", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_jdbc_sql_exception_new_message", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_jdbc_sql_exception_new_cause"))
        for name in ["__kk_throwable_message", "__kkThrowableMessage", "__kk_throwable_cause", "__kkThrowableCause"] {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 1))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 0))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))
        }
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        import assert from "node:assert/strict";
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{});
        const e=instance.exports,n=-9223372036854775808n;
        function text(s){
         const v=new DataView(e.memory.buffer),p=Number(s);
         return new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,Number(v.getBigInt64(p,true)),Number(v.getBigInt64(p+16,true))));
        }
        for(const obj of [e.new(),e.newMessage(n),e.newMessage(e.literal0()),e.newMessage(e.literal1())]){
         assert.notEqual(obj,0n);
         assert.equal(e.typeID(obj),e.type0());
         assert.equal(e.assignable(e.typeID(obj),e.type4()),0n);
         const types=[1,2,3].map(i=>e.assignable(e.typeID(obj),e["type"+i]())===1n);
         console.log([e.message(obj)===n,e.cause(obj)===n,text(e.toString(obj)),...types].join(":"));
        }
        const obj=e.control();
        console.log([e.message(obj)===n,e.cause(obj)===n].join(":"));
        const cause=e.root(e.literal2());
        e.initCause(obj,cause);
        console.log([e.cause(obj)===cause,e.message(obj)===n].join(":"));
        {
         for(const raw of [0n,n]){assert.equal(e.message(raw),n);assert.equal(e.cause(raw),n);}
         const empty=e.newMessage(e.literal0());assert.notEqual(e.message(empty),n);assert.equal(text(e.message(empty)),"");
         assert.notEqual(e.new(),e.new());
        }

        for(const obj of [e.sql(),e.sqlMessage(n),e.sqlMessage(e.literal0()),e.sqlMessage(e.literal5())]){
         assert.notEqual(obj,0n);
         assert.equal(e.typeID(obj),e.type5());
         assert.equal(e.assignable(e.typeID(obj),e.type3()),1n);
         const types=[2,1,6].map(i=>e.assignable(e.typeID(obj),e["type"+i]())===1n);
         console.log([e.message(obj)===n,e.cause(obj)===n,text(e.toString(obj)),...types].join(":"));
        }
        {
         const sql=e.sql();e.initCause(sql,cause);console.log([e.cause(sql)===cause,e.message(sql)===n].join(":"));
         assert.notEqual(e.sql(),e.sql());
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Official Kotlin 2.4.20 on JDK21, including distinct empty message.
        let expected = """
        true:true:java.lang.ArrayStoreException:true:true:true
        true:true:java.lang.ArrayStoreException:true:true:true
        false:true:java.lang.ArrayStoreException: :true:true:true
        false:true:java.lang.ArrayStoreException: wrong component:true:true:true
        true:true
        true:true
        true:true:java.sql.SQLException:true:false:false
        true:true:java.sql.SQLException:true:false:false
        false:true:java.sql.SQLException: :true:false:false
        false:true:java.sql.SQLException: database operation:true:false:false
        true:true
        """
        #expect(output.stdout == expected + "\n")
    }
}
