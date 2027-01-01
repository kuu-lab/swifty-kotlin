import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kParameterMetadataReadsTypedParameterFieldsWithoutStubs() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    let names = ["get_index", "get_name", "is_optional", "is_vararg", "get_kind", "is_runtime"]
    for name in names {
      let callee = "__kk_kparameter_" + name
      #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 1))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 2))
    }
    appendReflectionParameterGetters(names, prefix: "__kk_kparameter_", arena: arena, fixture: &fixture)
    for (i, name) in ["create", "object", "setType", "getType"].enumerated() {
      let p = fixture.param(name == "create" ? 4 : name == "setType" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "create":
        result = fixture.call(
          "__kk_kparameter_create_typed", [a[0], a[1], fixture.int(777), a[2], a[3], fixture.int(0), fixture.int(0)], &body)
      case "object": result = fixture.call("kk_object_new", [fixture.int(11), a[0]], &body)
      case "setType": result = fixture.call("__kk_kparameter_set_type", [a[0], a[1]], &body)
      default: result = fixture.call("__kk_kparameter_get_type", [a[0]], &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
    }
    appendReflectionParameterNames(["x", "rest", "suffix", "ctx"], arena: arena, fixture: &fixture)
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
        const names=['x','rest','suffix','ctx'];
        const handles=names.map((_,i)=>e['name'+i]());
        const nameMap=new Map(handles.map((n,i)=>[n,names[i]]));nameMap.set(nil,'null');
        const cases=[[0,0,nil,0,0],[0,1,nil,0,1],[0,2,handles[0],1,2],[0,3,handles[1],2,2],[1,0,handles[2],0,2],[2,0,nil,0,0],[2,1,handles[3],0,3],[2,2,handles[0],0,2]];
        let old=true;
        for(const [group,index,name,flags,kind] of cases){
         const p=e.create(BigInt(index),name,BigInt(flags),BigInt(kind));
         const runtime=e.flag5(p);
         if(runtime===1n)old=false;
         console.log([group,e.flag0(p),nameMap.get(e.flag1(p))??'invalid',e.flag2(p)===1n,e.flag3(p)===1n,e.flag4(p)].join(':'));
        }
        check(!old,"all-zero getters");
        for(let flags=0;flags<8;flags++)for(let kind=-1;kind<6;kind++){
         const p=e.create(99n,handles[0],BigInt(flags),BigInt(kind));
         check(e.flag0(p)===99n && e.flag1(p)===handles[0],'index/name');
         check(e.flag2(p)===BigInt(flags&1) && e.flag3(p)===BigInt((flags>>1)&1),'flags');
         check(e.flag4(p)===BigInt(({0:0,1:2,3:1})[kind]??3) && e.flag5(p)===1n,'kind/runtime');
         check(e.getType(p)===777n && e.setType(p,10n)===1n && e.getType(p)===10n,'type preserved');
        }
        for(const v of [0n,nil,9223372036854775807n,e.object(123n)]){
         check(e.flag0(v)===nil && e.flag1(v)===nil && e.flag2(v)===0n && e.flag3(v)===0n && e.flag4(v)===3n && e.flag5(v)===0n,'invalid defaults');
        }
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0:0:null:false:false:0
        0:1:null:false:false:2
        0:2:x:true:false:3
        0:3:rest:false:true:3
        1:0:suffix:false:false:3
        2:0:null:false:false:0
        2:1:ctx:false:false:1
        2:2:x:false:false:3
        """)
  }

  @Test func kTypeParameterNamesAndBoundsUseTypedBoxes() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    let names = ["is_runtime", "get_name"]
    for name in names {
      let callee = "__kk_ktypeparameter_" + name
      #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 1))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 2))
    }
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName(
        "__kk_ktypeparameter_set_upper_bounds", argumentCount: 2))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName(
        "__kk_ktypeparameter_set_upper_bounds", argumentCount: 1))
    appendReflectionParameterGetters(names, prefix: "__kk_ktypeparameter_", arena: arena, fixture: &fixture)
    for (i, name) in ["create", "object", "setBounds"].enumerated() {
      let p = fixture.param(name == "create" ? 4 : name == "setBounds" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "create": result = fixture.call("__kk_ktypeparameter_create", a, &body)
      case "setBounds": result = fixture.call("__kk_ktypeparameter_set_upper_bounds", a, &body)
      default: result = fixture.call("kk_object_new", [fixture.int(7), a[0]], &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
    }
    appendReflectionParameterNames(["T", "R", "X", "型"], arena: arena, fixture: &fixture)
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
        const names=['T','R','X','型'];
        const handles=names.map((_,i)=>e['name'+i]());
        const nameMap=new Map(handles.map((n,i)=>[n,names[i]]));
        const cases=[[100n,0,0n,0n],[101n,1,2n,0n],[102n,2,0n,1n],[103n,3,0n,0n],[104n,0,0n,0n]];
        let old=true;
        for(const [id,i,variance,reified] of cases){
         const p=e.create(id,handles[i],variance,reified);
         if(e.flag0(p)===1n)old=false;
         const n=e.flag1(p);console.log(nameMap.get(n)??'invalid');
         check(e.create(id,handles[(i+1)%4],variance,reified)===p,'cached identity');
        }
        check(!old,"all-zero getters");
        const p=e.create(100n,handles[1],0n,0n);
        check(e.flag1(p)===handles[0],'first name retained');
        const q=e.create(105n,handles[0],0n,0n);check(p!==q && e.flag1(q)===handles[0],'distinct identity');
        const mem=()=>new DataView(e.memory.buffer);
        check(e.setBounds(p,1234n)===0n && mem().getBigInt64(Number(p)+48,true)===1234n,'bounds stored');
        check(e.flag1(p)===handles[0],'name preserved');
        const wrong=e.object(42n);mem().setBigInt64(Number(wrong)+48,77n,true);
        check(e.setBounds(wrong,99n)===0n && mem().getBigInt64(Number(wrong)+48,true)===77n,'wrong object unchanged');
        for(const v of [0n,nil,9223372036854775807n,wrong]){
         check(e.flag0(v)===0n && e.flag1(v)===nil && e.setBounds(v,42n)===0n,'invalid receiver defaults/no-op');
        }
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        T
        R
        X
        型
        T
        """)
  }

  private func appendReflectionParameterGetters(
    _ names: [String], prefix: String, arena: KIRArena, fixture: inout WasmRuntimeKIRFixture
  ) {
    for (i, name) in names.enumerated() {
      let p = fixture.param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let res = fixture.call(prefix + name, [arg], &body)
      body.append(.returnValue(res))
      fixture.function(Int32(i + 1), "flag" + String(i), p, body)
    }
  }

  private func appendReflectionParameterNames(
    _ names: [String], arena: KIRArena, fixture: inout WasmRuntimeKIRFixture
  ) {
    for (i, name) in names.enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(name))
      let v = arena.appendExpr(k)
      fixture.function(
        Int32(50 + i), "name" + String(i), [], [.constValue(result: v, value: k), .returnValue(v)])
    }
  }
}
