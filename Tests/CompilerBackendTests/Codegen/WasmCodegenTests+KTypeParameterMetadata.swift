import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kTypeParameterNamesAndBoundsUseTypedBoxes() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
      let result = arena.appendExpr(.unit)
      body.append(
        .call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
      return result
    }
    func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
      declarations.append(
        arena.appendDecl(
          .function(
            makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
    }
    func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
    func param(_ n: Int) -> [KIRParameter] {
      (0..<n).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
    }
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
    for (i, name) in names.enumerated() {
      let p = param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let res = call("__kk_ktypeparameter_" + name, [arg], &body)
      body.append(.returnValue(res))
      function(Int32(i + 1), "flag" + String(i), p, body)
    }
    for (i, name) in ["create", "object", "setBounds"].enumerated() {
      let p = param(name == "create" ? 4 : name == "setBounds" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "create": result = call("__kk_ktypeparameter_create", a, &body)
      case "setBounds": result = call("__kk_ktypeparameter_set_upper_bounds", a, &body)
      default: result = call("kk_object_new", [int(7), a[0]], &body)
      }
      body.append(.returnValue(result))
      function(Int32(30 + i), name, p, body)
    }
    for (i, name) in ["T", "R", "X", "型"].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(name))
      let v = arena.appendExpr(k)
      function(
        Int32(50 + i), "name" + String(i), [], [.constValue(result: v, value: k), .returnValue(v)])
    }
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
}
