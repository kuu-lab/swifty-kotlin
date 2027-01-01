import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func channelIdentityBridgePreservesCompleteCarrierAndHandleIdentity() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_identity", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_identity", argumentCount: 2))
    let wrappers: [(String, String, Int)] = [
      ("identity", "__kk_identity", 1),
      ("primitive", "kk_primitive_identity", 1),
      ("array", "kk_array_new", 1),
    ]
    appendWasmRuntimeWrapperDeclarations(
      wrappers, arena: arena, type: type, interner: interner,
      declarations: &declarations, buildWrapper: makeFunction)
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const a=e.array(2n),b=e.array(2n);
        console.log(String(e.identity(a)===a));
        console.log(String(e.identity(a)!==b));
        const values=[0n,1n,-1n,-9223372036854775808n,9223372036854775807n,0x3ff0000000000000n,0x7ff8000000000000n,a,b,4294967296n,2147483648n,-2147483649n];
        for(const v of values) {
         const i=e.identity(v);
         if(i!==e.primitive(v))throw Error('primitive difference');
         console.log(String(i===v));
        }
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 14).joined(separator: "\n"))
  }
}

extension WasmCodegenTests {
  @Test func channelResultBoxesPreserveStatusValueCauseAndThrowSemantics() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let declarations = [lastError].map {
      arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
    }
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: declarations, buildWrapper: makeFunction)
    let wrappers: [(String, String, Int, Bool)] = [
      ("create", "__kk_channel_result_create", 3, false),
      ("status", "__kk_channel_result_status", 1, false),
      ("value", "__kk_channel_result_value_or_null", 1, false),
      ("cause", "__kk_channel_result_cause", 1, false),
      ("get", "__kk_channel_result_get_or_throw", 1, true), ("object", "kk_object_new", 2, false),
      ("isType", "kk_op_is", 2, false), ("message", "__kk_throwable_message", 1, false),
      ("length", "kk_string_length", 1, false), ("char", "kk_string_get", 2, false),
      ("error", "__kk_illegal_state_exception_new_message", 1, false),
    ]
    for (_, name, arity, _) in wrappers where name.hasPrefix("__kk_channel_result_") {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity + 1))
    }
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = w.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(w.1, a, &b, thrown: thrown)
      if let thrown { b.append(.storeGlobal(value: thrown, symbol: lastError)) }
      b.append(.returnValue(result))
      fixture.function(Int32(i + 1), w.0, p, b)
    }
    let v = arena.appendExpr(.unit)
    fixture.function(40, "lastError", [], [.loadGlobal(result: v, symbol: lastError), .returnValue(v)])
    for (i, text) in [
      "ChannelResult is null", "Trying to call 'getOrThrow' on a channel closed without a cause",
      "Trying to call 'getOrThrow' on a failed result of a non-closed channel", "closed cause",
      "success value",
    ].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(text))
      let v = arena.appendExpr(k)
      fixture.function(
        Int32(50 + i), "literal" + String(i), [],
        [.constValue(result: v, value: k), .returnValue(v)])
    }
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const check=(ok,msg)=>{if(!ok)throw Error(msg)};
        const nil=-9223372036854775808n;
        const cause=e.error(e.literal3()),str=e.literal4();
        const read=s=>s===nil?'null':String.fromCharCode(...Array.from({length:Number(e.length(s))},(_,i)=>Number(e.char(s,BigInt(i)))));
        const show=v=>v===nil?'null':v===str?read(v):String(v);
        const emsg=v=>v===nil?'null':read(e.message(v));
        const rows=[[0n,42n,nil],[0n,nil,nil],[0n,str,nil],[3n,nil,nil],[1n,nil,nil],[1n,nil,cause]];
        let old=true;
        for(let i=0;i<rows.length;i++){
         const b=e.create(...rows[i]);if(b===0n){console.log(i+':invalid');continue;}
         old=false;
         const s=e.status(b),r=e.get(b),err=e.lastError(),got=err===0n?'value:'+show(r):'throw:'+emsg(err)+':'+(err===cause);
         console.log([i,s===0n,s!==0n,s===1n||s===2n,show(e.value(b)),emsg(e.cause(b)),got].join(':'));
        }
        check(!old,"zero ChannelResult stubs");
        const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
        const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
        const success=e.create(0n,str,nil);
        check(e.isType(success,token('kotlinx.coroutines.channels.ChannelResult'))===1n,'nominal class');
        check(e.isType(success,token('kotlin.String'))===0n,'wrong nominal');
        check(e.get(success)===str && e.lastError()===0n,'exact value identity');
        check(e.cause(success)===nil,'normalized nil cause');
        const cancelled=e.create(2n,nil,cause);check(e.status(cancelled)===2n && e.value(cancelled)===nil && e.cause(cancelled)===cause && e.get(cancelled)===0n && e.lastError()===cause,'cancelled cause identity');
        const cancelledNil=e.create(2n,nil,0n);check(e.get(cancelledNil)===0n && emsg(e.lastError())===read(e.literal1()),'cancelled without cause');
        for(const s of [-1n,4n,9223372036854775807n]){
         const b=e.create(s,42n,cause);check(e.status(b)===3n && e.value(b)===nil && e.cause(b)===cause && e.get(b)===0n && emsg(e.lastError())===read(e.literal2()),'invalid status normalized');
        }
        for(const v of [0n,nil,9223372036854775807n,e.object(5n,42n)]){
         check(e.status(v)===3n && e.value(v)===nil && e.cause(v)===nil && e.get(v)===0n && emsg(e.lastError())===read(e.literal0()),'invalid typed receiver');
        }
        check(e.get(success)===str && e.lastError()===0n,'success recovers channel');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0:true:false:false:42:null:value:42
        1:true:false:false:null:null:value:null
        2:true:false:false:success value:null:value:success value
        3:false:true:false:null:null:throw:Trying to call 'getOrThrow' on a failed result of a non-closed channel:false
        4:false:true:true:null:null:throw:Trying to call 'getOrThrow' on a channel closed without a cause:false
        5:false:true:true:null:closed cause:throw:closed cause:true
        """)
  }
}

extension WasmCodegenTests {
  @Test func synchronousMutexPreservesOwnershipAndLeavesSuspendLockUnsupported() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))],
      buildWrapper: makeFunction)
    let wrappers: [(String, String, Int, Bool)] = [
      ("create", "__kk_mutex_create", 0, false),
      ("locked", "__kk_mutex_isLocked", 1, false),
      ("holds", "__kk_mutex_holdsLock", 2, false),
      ("take", "__kk_mutex_tryLock", 1, false),
      ("takeOwner", "__kk_mutex_tryLock_owner", 2, true),
      ("unlock", "kk_mutex_unlock", 1, true),
      ("unlockOwner", "__kk_mutex_unlock_owner", 2, true),
      ("suspendLock", "kk_mutex_lock", 2, false),
      ("suspendOwnerLock", "__kk_mutex_lock_owner", 3, true),
      ("object", "kk_object_new", 2, false),
      ("isType", "kk_op_is", 2, false),
      ("message", "__kk_throwable_message", 1, false),
    ]
    for (i, wrapper) in wrappers.enumerated() {
      let parameters = fixture.param(wrapper.2)
      let arguments = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(arguments, parameters).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = wrapper.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(wrapper.1, arguments, &body, thrown: thrown)
      if let thrown { body.append(.storeGlobal(value: thrown, symbol: lastError)) }
      body.append(.returnValue(result))
      fixture.function(Int32(i + 1), wrapper.0, parameters, body)
    }
    let error = arena.appendExpr(.unit)
    fixture.function(40, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    // The non-waiting helpers are real; both suspend helpers remain explicit traps.
    #expect(Set(emission.stubbedCallees) == ["kk_mutex_lock", "__kk_mutex_lock_owner"])
    let result = try runUnderNode(emission.bytes, script: """
      import fs from 'node:fs';
      const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
      const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-9223372036854775808n;
      const check=(ok,msg)=>{if(!ok)throw Error(msg)};
      const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
      const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
      const outcome=f=>{f();const x=e.lastError();if(!x)return 'ok';check(e.isType(x,token('kotlin.IllegalStateException'))===1n,'exception class');return 'IllegalStateException'};
      const b=v=>v===1n;
      const a=e.create(),c=e.create(),x=e.object(3n,7777n),y=e.object(3n,7777n);
      check(a!==c&&x!==y,'independent handles');check(b(e.take(c)),'initial locked factory path');
      console.log([b(e.locked(a)),b(e.locked(c)),b(e.take(a)),b(e.take(a)),b(e.take(c))].join(':'));
      console.log([b(e.holds(a,x)),outcome(()=>e.unlockOwner(a,x)),b(e.locked(a))].join(':'));
      check(outcome(()=>e.unlock(a))==='ok','ownerless unlock');console.log([b(e.locked(a)),outcome(()=>e.unlock(a))].join(':'));
      console.log([b(e.takeOwner(a,x)),b(e.holds(a,x)),b(e.holds(a,y)),b(e.takeOwner(a,y)),outcome(()=>e.takeOwner(a,x))].join(':'));
      console.log([outcome(()=>e.unlockOwner(a,y)),b(e.holds(a,x)),outcome(()=>e.unlockOwner(a,x)),b(e.locked(a))].join(':'));
      console.log([b(e.takeOwner(a,nil)),b(e.holds(a,x)),outcome(()=>e.unlockOwner(a,nil)),b(e.locked(a))].join(':'));
      console.log([b(e.takeOwner(a,x)),outcome(()=>e.unlockOwner(a,nil)),b(e.locked(a)),b(e.takeOwner(a,y)),b(e.holds(a,y))].join(':'));
      check(outcome(()=>e.unlock(c))==='ok','independent unlock');console.log([b(e.locked(c)),b(e.locked(a)),b(e.holds(a,y))].join(':'));
      const traps=f=>{try{f();return false}catch(err){return err instanceof WebAssembly.RuntimeError}};
      for(const h of [0n,nil,x,9223372036854775807n,a+1n]){
        check(traps(()=>e.take(h))&&traps(()=>e.locked(h))&&traps(()=>e.unlock(h)),'invalid receiver traps');
      }
      check(traps(()=>e.suspendLock(a,0n))&&traps(()=>e.suspendOwnerLock(a,x,0n)),'unsupported suspend operations trap');
      check(b(e.holds(a,y)),'traps do not mutate owner');
      check(outcome(()=>e.unlockOwner(a,0n))==='ok'&&b(e.takeOwner(a,0n))&&!b(e.holds(a,0n))&&!b(e.holds(a,nil)),'legacy null owner');
      const f=(await WebAssembly.instantiate(mod,{})).exports,fa=f.create();
      check(!b(f.locked(fa))&&b(e.locked(a)),'instance isolation');
      """)
    let run = try #require(result)
    #expect(run.status == 0, Comment(rawValue: run.stderr))
    // Pinned Kotlin 2.4.20 / kotlinx-coroutines 1.8.0 synchronous reference.
    #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
      false:true:true:false:false
      false:IllegalStateException:true
      false:IllegalStateException
      true:true:false:false:IllegalStateException
      IllegalStateException:true:ok:false
      true:false:ok:false
      true:ok:false:true:true
      false:true:true
      """)
  }
}
