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


extension WasmCodegenTests {
    @Test
    func characterCodingExceptionConstructorsPreserveOwnedThrowableContract() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("coding", "__kk_character_coding_exception_new", 0),
            ("codingMessage", "__kk_character_coding_exception_new_message", 1),
            ("typeID", "kk_object_type_id", 1),
            ("assignable", "$__kk_wasm_is_assignable", 2),
            ("message", "__kk_throwable_message", 1),
            ("cause", "__kk_throwable_cause", 1),
            ("toString", "__kk_throwable_toString", 1),
            ("stringLength", "kk_string_length", 1),
            ("stringChar", "kk_string_get", 2),
            ("root", "__kk_exception_new_message", 1),
            ("initCause", "__kk_throwable_initCause", 2),
        ], arena: arena, type: type, interner: interner,
           declarations: &declarations, buildWrapper: makeFunction)
        for (index, text) in ["", "malformed Ω"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(30 + index)), name: "literal\(index)", params: [],
                body: [.constValue(result: value, value: literal), .returnValue(value)]
            ))))
        }
        for (index, fqName) in ["kotlin.text.CharacterCodingException", "kotlin.Exception",
                                 "kotlin.Throwable", "kotlin.RuntimeException", "kotlin.Error",
                                 "java.nio.charset.CharacterCodingException"].enumerated() {
            let token = arena.appendExpr(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID(fqName)))
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(40 + index)), name: "type\(index)", params: [],
                body: [.returnValue(token)]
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
        const e=instance.exports,n=-9223372036854775808n;
        function text(s){return String.fromCharCode(...Array.from({length:Number(e.stringLength(s))},(_,i)=>Number(e.stringChar(s,BigInt(i)))));}
        const cls="kotlin.text.CharacterCodingException";
        const empty=e.literal0(),message=e.literal1();
        const rows=[[e.coding(),n],[e.codingMessage(n),n],[e.codingMessage(empty),empty],[e.codingMessage(message),message]];
        for(const [obj,msg] of rows){
          assert.notEqual(obj,0n); assert.equal(e.typeID(obj),e.type0());
          for(const i of [1,2]) assert.equal(e.assignable(e.typeID(obj),e["type"+i]()),1n);
          for(const i of [3,4,5]) assert.equal(e.assignable(e.typeID(obj),e["type"+i]()),0n);
          assert.equal(e.message(obj),msg); assert.equal(e.cause(obj),n);
          assert.equal(text(e.toString(obj)),cls+(msg===n?"":": "+text(msg)));
        }
        assert.notEqual(e.coding(),e.coding());
        const obj=e.codingMessage(message),cause=e.root(empty);
        assert.equal(e.initCause(obj,cause),obj); assert.equal(e.cause(obj),cause);
        assert.equal(e.message(obj),message);
        console.log("coding constructors and hierarchy OK");
        """
        for bytes in [js.bytes, wasi.bytes] {
            let run = try runUnderNode(bytes, script: script)
            let result = try #require(run)
            #expect(result.status == 0, Comment(rawValue: result.stderr))
            #expect(result.stdout == "coding constructors and hierarchy OK\n")
        }
    }

    @Test
    func characterCodingExceptionConstructorsRejectWrongArity() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("wrongZero", "__kk_character_coding_exception_new", 1),
            ("wrongMessage", "__kk_character_coding_exception_new_message", 0),
        ], arena: arena, type: type, interner: interner,
           declarations: &declarations, buildWrapper: makeFunction)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let emission = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
                                                        entrySymbol: nil, target: target, diagnostics: nil)
            #expect(Set(emission.stubbedCallees) == ["__kk_character_coding_exception_new", "__kk_character_coding_exception_new_message"])
            #expect(emission.unresolvedCallees.allSatisfy { $0.reason == .invalidArity })
        }
    }
}
