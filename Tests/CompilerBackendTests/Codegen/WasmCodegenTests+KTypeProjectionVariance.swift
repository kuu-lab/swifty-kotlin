import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func projectedVarianceUsesCanonicalEnumEntries() throws {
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
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_get_variance", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_get_variance", argumentCount: 2)
    )
    let wrappers: [(String, String, Int)] = [
      ("get", "__kk_ktypeprojection_get_variance", 1),
      ("projection", "__kk_ktypeprojection_create", 2),
      ("box", "kk_enum_box_ordinal", 3),
      ("record", "$__kk_wasm_token_record", 1),
      ("type", "__kk_ktype_create", 3),
    ]
    for (i, w) in wrappers.enumerated() {
      let p = param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result = call(w.1, a, &b)
      b.append(.returnValue(result))
      function(Int32(i + 1), w.0, p, b)
    }
    for (i, name) in ["IN", "OUT", "INVARIANT", "different", "other"].enumerated() {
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
        const nil=-9223372036854775808n;
        const early=e.get(nil)===nil;
        function id(s){let h=14695981039346656037n;for(const b of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(b))*1099511628211n);return h&((1n<<55n)-1n)||1n}
        const kv=id('kotlin.reflect.KVariance'),sc=id('Sample'),oc=id('Other');
        const t=e.type(1n,0n,0n);
        const inv=e.get(e.projection(t,2n)), inV=e.get(e.projection(t,0n)), out=e.get(e.projection(t,1n));
        console.log(String(inv===e.box(0n,e.name2(),kv)));
        console.log(String(inV===e.box(1n,e.name0(),kv)));
        console.log(String(out===e.box(2n,e.name1(),kv)));
        console.log(String(e.get(e.projection(0n,-1n))===nil));
        const a=e.box(0n,e.name3(),sc),b=e.box(0n,e.name4(),sc),x=e.box(1n,e.name4(),sc),y=e.box(0n,e.name4(),oc);
        console.log(String(a===b));console.log(String(a!==x));console.log(String(a!==y));console.log(String(a===e.box(0n,e.name3(),sc)));
        const v=new DataView(e.memory.buffer);
        function read(h,o){return v.getBigInt64(Number(h)+o,true)}
        function check(h,ord,cls,name){if(h<16n)return false;let raw=read(h,24), bytes=Number(read(raw,0)),len=Number(read(raw,16));return read(h,-16)===-9018n&&read(h,-8)===5n&&read(h,16)===ord&&read(h,32)===cls&&new TextDecoder().decode(new Uint8Array(e.memory.buffer,bytes,len))===name}
        console.log(String(check(inv,0n,kv,'INVARIANT')));
        console.log(String(check(inV,1n,kv,'IN')));
        console.log(String(check(out,2n,kv,'OUT')));
        console.log(String(check(a,0n,sc,'different')));
        console.log(String(e.get(e.projection(t,123n))===inv));
        console.log(String(e.get(t)===nil&&e.get(nil)===nil&&e.get(0n)===nil&&early));
        console.log(String(e.box(nil,e.name0(),kv)===nil));
        const zero=e.box(5n,e.name3(),0n),neg=e.box(-4n,e.name4(),0n);
        console.log(String(zero===e.box(5n,e.name4(),0n)&&zero!==neg&&neg===e.box(-4n,e.name3(),0n)));
        const huge=e.box(4294967296n,e.name4(),sc);
        console.log(String(huge!==a&&huge===e.box(4294967296n,e.name3(),sc)));
        const rec=e.record(kv), payloadBefore=[24,32,40,48,56,64,80].map(o=>read(rec,o));
        const extra=e.box(20n,e.name3(),kv);
        console.log(String(rec===e.record(kv)&&extra===e.box(20n,e.name4(),kv)&&payloadBefore.every((x,i)=>x===read(rec,[24,32,40,48,56,64,80][i]))));
        const pairs=[];for(let c=1n;c<=32n;c++)for(let o=0n;o<16n;o++)pairs.push([c+500n,o,e.box(o,e.name3(),c+500n)]);
        console.log(String(pairs.every(([c,o,box])=>box===e.box(o,e.name4(),c))&&new Set(pairs.map(x=>x[2])).size===512&&e.get(e.projection(t,2n))===inv));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 19).joined(separator: "\n"))
  }
}
