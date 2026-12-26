import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kFunctionModifierFlagsUseSeparateReferenceMetadata() throws {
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
    let names = ["suspend", "inline", "operator", "infix", "external"]
    for name in names {
      let callee = "__kk_kfunction_is_" + name
      #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 1))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 2))
    }
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("kk_callable_ref_tag_kfunction", argumentCount: 5))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("kk_callable_ref_tag_kfunction", argumentCount: 4))
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("kk_callable_ref_tag_kproperty", argumentCount: 4))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("kk_callable_ref_tag_kproperty", argumentCount: 5))
    for (i, name) in names.enumerated() {
      let p = param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let res = call("__kk_kfunction_is_" + name, [arg], &body)
      body.append(.returnValue(res))
      function(Int32(i + 1), "flag" + String(i), p, body)
    }
    for (i, name) in ["create", "tag", "property", "unrelated", "object", "constructorRow"].enumerated() {
      let p = param(name == "tag" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "create":
        result = call(
          "__kk_kfunction_create", [int(0), int(0), int(0), a[0], int(0), int(0)], &body)
      case "tag":
        result = call("kk_callable_ref_tag_kfunction", [a[0], int(0), int(0), int(0), a[1]], &body)
      case "property":
        result = call("kk_callable_ref_tag_kproperty", [a[0], int(0), int(0), int(0)], &body)
      case "unrelated":
        result = call(
          "__kk_kcallable_register",
          [a[0], int(0), int(0), int(0), int(0), int(31), int(0), int(0), int(0)], &body)
      case "constructorRow":
        let record = call("$__kk_wasm_token_record", a, &body)
        _ = call("__kk_kconstructor_set_parameter_type", [record, int(31), int(456)], &body)
        result = record
      default: result = call("kk_object_new", [int(8), a[0]], &body)
      }
      body.append(.returnValue(result))
      function(Int32(30 + i), name, p, body)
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
        const row=(k)=>Array.from({length:5},(_,i)=>String(e['flag'+i](k))).join('');
        const cases=[['plain',0],['suspend',1],['inline',2],['operator',4],['infix',8],['external',16]];
        let old=true;
        for(let i=0;i<cases.length;i++){
         const [name,flags]=cases[i],ref=e.object(BigInt(12345+i));
         check(e.tag(ref,BigInt(flags))===ref,'same callable identity');
         e.unrelated(ref);
         const r=row(ref); if(r!=='00000')old=false; console.log(name+':'+r);
         const boxed=e.create(BigInt(flags)); check(row(boxed)===r,'boxed flags parity');
        }
        check(!old,"all-zero modifiers");
        let ref=e.object(2222n);
        check(row(ref)==='00000','untagged');
        for(let bits=0;bits<64;bits++){
         e.tag(ref,BigInt(bits));e.unrelated(ref);
         const expected=[1,2,4,8,16].map(m=>(bits&m)?'1':'0').join('');
         check(row(ref)===expected,'retag '+bits);check(row(e.create(BigInt(bits)))===expected,'box '+bits);
         // Deliberately mix the existing constructor row into the token record.
         const rec=e.constructorRow(ref),mem=new DataView(e.memory.buffer);
         const head=Number(mem.getBigInt64(Number(rec)+80,true));
         check(mem.getBigInt64(head+16,true)===18n && mem.getBigInt64(head+24,true)===2n && mem.getBigInt64(head+32,true)===31n && mem.getBigInt64(head+40,true)===456n,'constructor record intact');
         check(row(ref)===expected,'constructor metadata cannot alias function flags');
        }
        check(e.property(ref)===ref,'property identity');
        check(row(ref)==='00000','property tagged flags');
        e.constructorRow(ref);check(row(ref)==='00000','constructor metadata cannot alias property flags');
        e.tag(ref,31n);check(row(ref)==='11111','retag function after property');
        const boxed=e.create(4n);e.tag(boxed,31n);e.property(boxed);check(row(boxed)==='00100','direct box wins');
        for(const v of [0n,-9223372036854775808n,9223372036854775807n,e.object(42n)])check(row(v)==='00000','unregistered');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        plain:00000
        suspend:10000
        inline:01000
        operator:00100
        infix:00010
        external:00001
        """)
  }
}
