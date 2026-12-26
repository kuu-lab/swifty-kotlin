import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func nativeByteArrayFloatingAccessorsPreserveRawIEEEBits() throws {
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
    let wrappers: [(String, String, Int)] = [
      ("newArray", "kk_array_new", 1),
      ("tag", "kk_array_tag_type", 2),
      ("getByte", "kk_native_byteArray_getByteAt", 2),
      ("setByte", "kk_native_byteArray_setByteAt", 3),
      ("getFloat", "kk_native_byteArray_getFloatAt", 2),
      ("setFloat", "kk_native_byteArray_setFloatAt", 3),
      ("getDouble", "kk_native_byteArray_getDoubleAt", 2),
      ("setDouble", "kk_native_byteArray_setDoubleAt", 3)
    ]
    for (_, name, arity) in wrappers.dropFirst(4) {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity + 1))
    }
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
        const e=(await WebAssembly.instantiate(await WebAssembly.compile(fs.readFileSync(process.argv[2])),{})).exports;
        const families=[["Float",4,[0n,2147483648n,1069547520n,3217031168n,1n,2147483649n,2139095039n,4286578687n,2139095040n,4286578688n,2143294004n,2139099700n,4290795128n,4286600824n,305419896n]],["Double",8,[0n,-9223372036854775808n,4609434218613702656n,-4613937818241073152n,1n,-9223372036854775807n,9218868437227405311n,-4503599627370497n,9218868437227405312n,-4503599627370496n,9221140253039434428n,9218888453225749180n,-2062898847210683n,-4314698660895931n,81985529216486895n]]];
        for(const [kind,width,values] of families){
         for(const value of values){
          const a=e.newArray(12n); if(value!==0n)e.tag(a,23823722262093537n); for(let i=0n;i<12n;i++)e.setByte(a,i,77n);
          const result=e['set'+kind](a,3n,value);
          const read=e['get'+kind](a,3n);
          const bytes=Array.from({length:12},(_,i)=>e.getByte(a,BigInt(i))).join(',');
          console.log(`${kind}:${value}:${result}:${read}:${bytes}`);
         }
         const a=e.tag(e.newArray(12n),23823722262093537n); for(let i=0n;i<12n;i++)e.setByte(a,i,77n);
         for(const index of [-1n,BigInt(13-width),9223372036854775807n]){
          let getTrap=false,setTrap=false;try{e['get'+kind](a,index)}catch(x){getTrap=x instanceof WebAssembly.RuntimeError}try{e['set'+kind](a,index,16n)}catch(x){setTrap=x instanceof WebAssembly.RuntimeError}
          console.log(`bounds:${kind}:${index}:${getTrap}:${setTrap}:${Array.from({length:12},(_,i)=>e.getByte(a,BigInt(i))).every(x=>x===77n)}`);
         }
        }
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    let expected = """
        Float:0:0:0:77,77,77,0,0,0,0,77,77,77,77,77
        Float:2147483648:0:2147483648:77,77,77,0,0,0,-128,77,77,77,77,77
        Float:1069547520:0:1069547520:77,77,77,0,0,-64,63,77,77,77,77,77
        Float:3217031168:0:3217031168:77,77,77,0,0,-64,-65,77,77,77,77,77
        Float:1:0:1:77,77,77,1,0,0,0,77,77,77,77,77
        Float:2147483649:0:2147483649:77,77,77,1,0,0,-128,77,77,77,77,77
        Float:2139095039:0:2139095039:77,77,77,-1,-1,127,127,77,77,77,77,77
        Float:4286578687:0:4286578687:77,77,77,-1,-1,127,-1,77,77,77,77,77
        Float:2139095040:0:2139095040:77,77,77,0,0,-128,127,77,77,77,77,77
        Float:4286578688:0:4286578688:77,77,77,0,0,-128,-1,77,77,77,77,77
        Float:2143294004:0:2143294004:77,77,77,52,18,-64,127,77,77,77,77,77
        Float:2139099700:0:2139099700:77,77,77,52,18,-128,127,77,77,77,77,77
        Float:4290795128:0:4290795128:77,77,77,120,86,-64,-1,77,77,77,77,77
        Float:4286600824:0:4286600824:77,77,77,120,86,-128,-1,77,77,77,77,77
        Float:305419896:0:305419896:77,77,77,120,86,52,18,77,77,77,77,77
        bounds:Float:-1:true:true:true
        bounds:Float:9:true:true:true
        bounds:Float:9223372036854775807:true:true:true
        Double:0:0:0:77,77,77,0,0,0,0,0,0,0,0,77
        Double:-9223372036854775808:0:-9223372036854775808:77,77,77,0,0,0,0,0,0,0,-128,77
        Double:4609434218613702656:0:4609434218613702656:77,77,77,0,0,0,0,0,0,-8,63,77
        Double:-4613937818241073152:0:-4613937818241073152:77,77,77,0,0,0,0,0,0,-8,-65,77
        Double:1:0:1:77,77,77,1,0,0,0,0,0,0,0,77
        Double:-9223372036854775807:0:-9223372036854775807:77,77,77,1,0,0,0,0,0,0,-128,77
        Double:9218868437227405311:0:9218868437227405311:77,77,77,-1,-1,-1,-1,-1,-1,-17,127,77
        Double:-4503599627370497:0:-4503599627370497:77,77,77,-1,-1,-1,-1,-1,-1,-17,-1,77
        Double:9218868437227405312:0:9218868437227405312:77,77,77,0,0,0,0,0,0,-16,127,77
        Double:-4503599627370496:0:-4503599627370496:77,77,77,0,0,0,0,0,0,-16,-1,77
        Double:9221140253039434428:0:9221140253039434428:77,77,77,-68,-102,120,86,52,18,-8,127,77
        Double:9218888453225749180:0:9218888453225749180:77,77,77,-68,-102,120,86,52,18,-16,127,77
        Double:-2062898847210683:0:-2062898847210683:77,77,77,69,35,1,-17,-51,-85,-8,-1,77
        Double:-4314698660895931:0:-4314698660895931:77,77,77,69,35,1,-17,-51,-85,-16,-1,77
        Double:81985529216486895:0:81985529216486895:77,77,77,-17,-51,-85,-119,103,69,35,1,77
        bounds:Double:-1:true:true:true
        bounds:Double:5:true:true:true
        bounds:Double:9223372036854775807:true:true:true
        """ + "\n"
    #expect(result.stdout == expected)
  }
}
