import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kFunctionModifierFlagsUseSeparateReferenceMetadata() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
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
      let p = fixture.param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let res = fixture.call("__kk_kfunction_is_" + name, [arg], &body)
      body.append(.returnValue(res))
      fixture.function(Int32(i + 1), "flag" + String(i), p, body)
    }
    for (i, name) in ["create", "tag", "property", "unrelated", "object", "constructorRow", "visibility"].enumerated() {
      let p = fixture.param(name == "tag" || name == "visibility" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "create":
        result = fixture.call(
          "__kk_kfunction_create", [fixture.int(0), fixture.int(0), fixture.int(0), a[0], fixture.int(0), fixture.int(0)], &body)
      case "tag":
        result = fixture.call("kk_callable_ref_tag_kfunction", [a[0], fixture.int(0), fixture.int(0), fixture.int(0), a[1]], &body)
      case "visibility":
        result = fixture.call("__kk_kcallable_set_visibility", a, &body)
      case "property":
        result = fixture.call("kk_callable_ref_tag_kproperty", [a[0], fixture.int(0), fixture.int(0), fixture.int(0)], &body)
      case "unrelated":
        result = fixture.call(
          "__kk_kcallable_register",
          [a[0], fixture.int(0), fixture.int(0), fixture.int(0), fixture.int(0), fixture.int(31), fixture.int(0), fixture.int(0), fixture.int(0)], &body)
      case "constructorRow":
        let record = fixture.call("$__kk_wasm_token_record", a, &body)
        _ = fixture.call("__kk_kconstructor_set_parameter_type", [record, fixture.int(31), fixture.int(456)], &body)
        result = record
      default: result = fixture.call("kk_object_new", [fixture.int(8), a[0]], &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
    }
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    let wasi = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmWASI, diagnostics: nil)
    #expect(wasi.stubbedCallees.isEmpty)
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
         for(let visibility=0;visibility<4;visibility++){
          e.tag(ref,BigInt(bits));e.visibility(ref,BigInt(visibility));
          check(row(ref)===expected,'visibility after tag '+bits+':'+visibility);
          const latest=Number(mem.getBigInt64(Number(rec)+80,true));
          check(mem.getBigInt64(latest+16,true)===21n && mem.getBigInt64(latest+24,true)===1n && mem.getBigInt64(latest+32,true)===BigInt(visibility),'distinct visibility record intact');
          e.visibility(ref,BigInt(visibility));e.tag(ref,BigInt(bits));
          check(row(ref)===expected,'visibility before tag '+bits+':'+visibility);
         }
        }
        check(e.property(ref)===ref,'property identity');
        check(row(ref)==='00000','property tagged flags');
        e.visibility(ref,3n);check(row(ref)==='00000','visibility cannot alias property flags');
        e.constructorRow(ref);check(row(ref)==='00000','constructor metadata cannot alias property flags');
        e.tag(ref,31n);check(row(ref)==='11111','retag function after property');
        const boxed=e.create(4n);e.tag(boxed,31n);e.property(boxed);check(row(boxed)==='00100','direct box wins');
        e.visibility(boxed,3n);check(row(boxed)==='00100','visibility cannot alias box flags');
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
