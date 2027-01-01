import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kClassNestedClassesPreserveRegistrationOrderAndIndependentLists() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_nested_classes", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_nested_classes", argumentCount: 2))
    for (i, name) in [
      "get", "create", "register", "companion", "badRegister", "object", "size", "item", "array",
      "set", "list", "mutate",
    ].enumerated() {
      let p = fixture.param(
        ["register", "companion", "set", "mutate"].contains(name)
          ? 3 : ["create", "badRegister", "item", "list"].contains(name) ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "get": result = fixture.call("__kk_kclass_nested_classes", a, &body)
      case "create": result = fixture.call("__kk_kclass_create", a, &body)
      case "register": result = fixture.call("__kk_kclass_register_nested_class", a, &body)
      case "companion": result = fixture.call("__kk_kclass_register_companion", a, &body)
      case "badRegister": result = fixture.call("__kk_kclass_register_nested_class", a, &body)
      case "object": result = fixture.call("kk_object_new", [fixture.int(11), a[0]], &body)
      case "size": result = fixture.call("__kk_list_size", a, &body)
      case "item": result = fixture.call("__kk_list_get", a, &body)
      case "array": result = fixture.call("kk_array_new", a, &body)
      case "set": result = fixture.call("kk_array_set", a, &body)
      case "list": result = fixture.call("__kk_list_of", a, &body)
      default: result = fixture.call("__kk_mutable_list_set", a, &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
    }
    for (i, name) in ["A", "B", "Inner", "Companion", "Different"].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(name))
      let v = arena.appendExpr(k)
      fixture.function(
        Int32(70 + i), "name" + String(i), [], [.constValue(result: v, value: k), .returnValue(v)])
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
        const nil=-9223372036854775808n,names=['A','B','Inner','Companion','Different'];
        const hs=names.map((_,i)=>e['name'+i]());
        const nameMap=new Map(hs.map((h,i)=>[h,names[i]]));
        const mem=()=>new DataView(e.memory.buffer);
        const fields=list=>Array.from({length:Number(e.size(list))},(_,i)=>e.item(list,BigInt(i)));
        const label=k=>nameMap.get(mem().getBigInt64(Number(k)+24,true))??'invalid';
        const outer=100n*512n+6n,empty=101n*512n+6n,other=102n*512n+6n;
        const tokens=[103n,104n,105n,106n].map(x=>x*512n+6n),otherA=107n*512n+6n;
        const oc=e.create(outer,hs[4]),ec=e.create(empty,hs[4]),nc=e.create(other,hs[4]);
        for(const i of [1,0,2,3])e.register(outer,tokens[i],hs[i]);
        e.register(outer,tokens[0],hs[4]);e.register(outer,0n,hs[4]);e.badRegister(outer,otherA);e.companion(outer,tokens[3],hs[3]);e.register(other,otherA,hs[0]);
        let old=true;
        for(const k of [oc,ec,nc]){
         const l=e.get(k);if(l===0n){console.log('invalid');continue;}
         old=false;const v=fields(l);console.log(v.length+':'+v.map(label).sort().join(','));
        }
        check(!old,"zero nested-class stub");
        const one=e.get(oc),two=e.get(oc);
        check(one!==two,'fresh list');
        const expected=[1,0,2,3].map(i=>e.create(tokens[i],hs[i]));
        check(fields(one).every((k,i)=>k===expected[i]),'registration order/canonical handles');
        check(label(expected[1])==='A','first registration name retained');
        check(e.mutate(one,0n,expected[1])===expected[0],'mutable independent list');
        check(fields(one)[0]===expected[1] && fields(two)[0]===expected[0],'snapshot isolation');
        const late=108n*512n+6n,lc=e.create(late,hs[4]);check(e.size(e.get(lc))===0n,'initial empty');
        e.register(late,tokens[0],hs[0]);check(fields(e.get(lc))[0]===expected[1],'late registration');
        for(const r of [0n,nil,9223372036854775807n,e.object(42n),e.create(outer|256n,hs[4])])check(e.size(e.get(r))===0n,'invalid/exact-token empty');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        4:A,B,Companion,Inner
        0:
        1:A
        """)
  }
}

extension WasmCodegenTests {
  @Test func kClassSealedSubclassesRequireCurrentSealedMetadata() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_sealed_subclasses", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_sealed_subclasses", argumentCount: 2))
    for (i, name) in [
      "get", "create", "register", "companion", "badRegister", "object", "size", "item", "array",
      "set", "list", "mutate", "nested", "registerNested", "metadata", "badMetadata",
    ].enumerated() {
      let p = fixture.param(
        ["register", "companion", "set", "mutate", "registerNested"].contains(name)
          ? 3 : ["create", "badRegister", "item", "list", "metadata"].contains(name) ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "get": result = fixture.call("__kk_kclass_sealed_subclasses", a, &body)
      case "create": result = fixture.call("__kk_kclass_create", a, &body)
      case "register": result = fixture.call("__kk_kclass_register_sealed_subclass", a, &body)
      case "companion": result = fixture.call("__kk_kclass_register_companion", a, &body)
      case "badRegister": result = fixture.call("__kk_kclass_register_sealed_subclass", a, &body)
      case "object": result = fixture.call("kk_object_new", [fixture.int(11), a[0]], &body)
      case "size": result = fixture.call("__kk_list_size", a, &body)
      case "item": result = fixture.call("__kk_list_get", a, &body)
      case "array": result = fixture.call("kk_array_new", a, &body)
      case "set": result = fixture.call("kk_array_set", a, &body)
      case "list": result = fixture.call("__kk_list_of", a, &body)
      case "nested": result = fixture.call("__kk_kclass_nested_classes", a, &body)
      case "registerNested": result = fixture.call("__kk_kclass_register_nested_class", a, &body)
      case "metadata":
        result = fixture.call(
          "__kk_kclass_register_metadata",
          [a[0], fixture.int(0), fixture.int(0), fixture.int(0), a[1], fixture.int(0), fixture.int(0), fixture.int(0)], &body)
      case "badMetadata": result = fixture.call("__kk_kclass_register_metadata", a, &body)
      default: result = fixture.call("__kk_mutable_list_set", a, &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
    }
    for (i, name) in ["A", "B", "C", "D", "Different"].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(name))
      let v = arena.appendExpr(k)
      fixture.function(
        Int32(70 + i), "name" + String(i), [], [.constValue(result: v, value: k), .returnValue(v)])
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
        const nil=-9223372036854775808n,names=['A','B','C','D','Different'];
        const hs=names.map((_,i)=>e['name'+i]());
        const nameMap=new Map(hs.map((h,i)=>[h,names[i]]));
        const mem=()=>new DataView(e.memory.buffer);
        const fields=list=>Array.from({length:Number(e.size(list))},(_,i)=>e.item(list,BigInt(i)));
        const label=k=>nameMap.get(mem().getBigInt64(Number(k)+24,true))??'invalid';
        const parent=100n*512n+6n,plain=101n*512n+6n,face=102n*512n+6n;
        const tokens=[103n,104n,105n,106n].map(x=>x*512n+6n);
        const pc=e.create(parent,hs[4]),ec=e.create(plain,hs[4]),fc=e.create(face,hs[4]);
        e.metadata(parent,2n);e.metadata(plain,256n);e.metadata(face,2n|8n);
        for(const i of [1,0,2])e.register(parent,tokens[i],hs[i]);
        e.register(parent,tokens[0],hs[4]);e.badRegister(parent,tokens[3]);e.companion(parent,tokens[3],hs[3]);e.registerNested(parent,tokens[3],hs[3]);
        e.register(plain,tokens[3],hs[3]);e.register(face,tokens[3],hs[3]);
        let old=true;
        for(const k of [pc,ec,fc]){
         const l=e.get(k);if(l===0n){console.log('invalid');continue;}
         old=false;const v=fields(l);console.log(v.length+':'+v.map(label).sort().join(','));
        }
        check(!old,"zero sealed-subclass stub");
        const one=e.get(pc),two=e.get(pc);check(one!==two,'fresh lists');
        const expected=[1,0,2].map(i=>e.create(tokens[i],hs[4]));
        check(fields(one).every((v,i)=>v===expected[i]),'ordered canonical subclasses');
        check(label(expected[1])==='A','eager first registration name retained despite later hints');
        check(e.mutate(one,0n,expected[1])===expected[0] && fields(two)[0]===expected[0],'mutable snapshot');
        check(fields(e.nested(pc)).length===1 && fields(e.nested(pc))[0]===e.create(tokens[3],hs[3]),'nested independent');
        e.metadata(parent,256n);check(e.size(e.get(pc))===0n,'new nonsealed metadata wins');
        e.metadata(parent,2n);e.badMetadata(parent);check(e.size(e.get(pc))===3n,'latest complete sealed wins');
        const late=108n*512n+6n,lc=e.create(late,hs[4]);e.register(late,tokens[0],hs[0]);check(e.size(e.get(lc))===0n,'no metadata');
        e.metadata(late,2n);check(fields(e.get(lc))[0]===expected[1],'late sealed metadata');
        const zero=109n*512n+6n,zc=e.create(zero,hs[4]);e.metadata(zero,2n);e.register(zero,0n,hs[4]);e.register(zero,0n,hs[4]);
        check(fields(e.get(zc)).length===1 && fields(e.get(zc))[0]===e.create(0n,hs[4]),'one zero token is not ignored');
        for(const r of [0n,nil,9223372036854775807n,e.object(42n),e.create(parent|256n,hs[4])])check(e.size(e.get(r))===0n,'invalid/exact-token empty');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        3:A,B,C
        0:
        1:D
        """)
  }
}
