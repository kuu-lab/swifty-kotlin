import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test
  func kClassModifierFlagsReadLatestRegisteredMetadataWithoutStubs() throws {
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
    let names = [
      "data", "sealed", "value", "interface", "object", "enum", "abstract", "final", "open",
      "inner", "companion", "fun",
    ]
    for name in names {
      let callee = "__kk_kclass_is_" + name
      #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 1))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 2))
    }
    for (i, name) in names.enumerated() {
      let p = param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let res = call("__kk_kclass_is_" + name, [arg], &body)
      body.append(.returnValue(res))
      function(Int32(i + 1), "flag" + String(i), p, body)
    }
    for (i, name) in ["create", "register", "unrelated", "object"].enumerated() {
      let p = param(name == "register" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let str = KIRExprKind.stringLiteral(interner.intern("Probe"))
      let lit = arena.appendExpr(str)
      body.append(.constValue(result: lit, value: str))
      let result: KIRExprID
      switch name {
      case "create": result = call("__kk_kclass_create", [a[0], lit], &body)
      case "register":
        result = call(
          "__kk_kclass_register_metadata", [a[0], lit, lit, int(0), a[1], int(0), int(0), int(0)],
          &body)
      case "unrelated": result = call("__kk_kclass_register_object", [a[0], int(0)], &body)
      default: result = call("kk_object_new", [int(3), a[0]], &body)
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
        const row=(k)=>Array.from({length:12},(_,i)=>String(e['flag'+i](k))).join('');
        const cases=[['Plain',256],['Open',512],['Abstract',128],['Sealed',2],['Data',257],['Value',260],['Face',136],['Obj',272],['En',288],['Inner',1280],['Companion',2320],['FunFace',4232]];
        let old=true;
        for (let i=0;i<cases.length;i++){
         const [name,flags]=cases[i],token=(BigInt(i+100)<<9n)|6n,k=e.create(token);
         e.register(token,BigInt(flags));e.unrelated(token);
         const observed=row(k);if(observed!=='000000000000')old=false;
         console.log(name+':'+observed);
         check(e.create(token)===k,'cached KClass identity');
        }
        check(!old,"all zero flag stubs");
        let token=8888n,k=e.create(token);
        check(row(k)==='000000000000','unknown flags');
        e.register(token,4096n);check(row(k)==='000000000001','late registration');
        e.register(token,256n);check(row(k)==='000000010000','latest metadata');
        e.unrelated(token);check(row(k)==='000000010000','ignore unrelated record');
        const bits=[0,1,2,3,4,5,7,8,9,10,11,12];
        for(let n=0;n<15;n++){e.register(token,1n<<BigInt(n));const expected=bits.map(x=>x===n?'1':'0').join('');check(row(k)===expected,'exact flag bit '+n)}
        const nullable=e.create(token|256n);check(row(nullable)==='000000000000','exact distinct token');
        for(const bad of [0n,-9223372036854775808n,9223372036854775807n,e.object(42n)])check(row(bad)==='000000000000','non-KClass flags');
        """)
    let output = try #require(run)
    #expect(output.status == 0, Comment(rawValue: output.stderr))
    let expected = """
      Plain:000000010000
      Open:000000001000
      Abstract:000000100000
      Sealed:010000000000
      Data:100000010000
      Value:001000010000
      Face:000100100000
      Obj:000010010000
      En:000001010000
      Inner:000000010100
      Companion:000010010010
      FunFace:000100100001

      """
    #expect(output.stdout == expected)
  }
}
