import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func nativeByteArrayIntegralAccessorsPreserveLittleEndianSlots() throws {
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
      ("getShort", "kk_native_byteArray_getShortAt", 2),
      ("setShort", "kk_native_byteArray_setShortAt", 3),
      ("getInt", "kk_native_byteArray_getIntAt", 2),
      ("setInt", "kk_native_byteArray_setIntAt", 3),
      ("getLong", "kk_native_byteArray_getLongAt", 2),
      ("setLong", "kk_native_byteArray_setLongAt", 3),
      ("getUByte", "kk_native_byteArray_getUByteAt", 2),
      ("setUByte", "kk_native_byteArray_setUByteAt", 3),
      ("getUShort", "kk_native_byteArray_getUShortAt", 2),
      ("setUShort", "kk_native_byteArray_setUShortAt", 3),
      ("getUInt", "kk_native_byteArray_getUIntAt", 2),
      ("setUInt", "kk_native_byteArray_setUIntAt", 3),
      ("getULong", "kk_native_byteArray_getULongAt", 2),
      ("setULong", "kk_native_byteArray_setULongAt", 3),
      ("getChar", "kk_native_byteArray_getCharAt", 2),
      ("setChar", "kk_native_byteArray_setCharAt", 3)
    ]
    for (_, name, arity) in wrappers.dropFirst(2) {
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
        const entries=[["Byte",1],["Short",2],["Int",4],["Long",8],["UByte",1],["UShort",2],["UInt",4],["ULong",8],["Char",2]];
        const values=[0n,-1n,0x0123456789ABCDEFn,-9223372036854775808n,9223372036854775807n];
        for(const [kind,width] of entries){
         for(const value of values){
          const a=e.newArray(12n); if(value!==0n)e.tag(a,23823722262093537n); for(let i=0n;i<12n;i++)e.setByte(a,i,77n);
          const result=e['set'+kind](a,3n,value);
          const read=e['get'+kind](a,3n);
          const bytes=Array.from({length:12},(_,i)=>e.getByte(a,BigInt(i))).join(',');
          console.log(`${kind}:${value}:${result}:${read}:${bytes}`);
         }
         const a=e.tag(e.newArray(12n),23823722262093537n);for(let i=0n;i<12n;i++)e.setByte(a,i,77n);
         for(const index of [-1n,BigInt(13-width),9223372036854775807n]){
          let getTrap=false,setTrap=false;try{e['get'+kind](a,index)}catch(x){getTrap=x instanceof WebAssembly.RuntimeError}try{e['set'+kind](a,index,16n)}catch(x){setTrap=x instanceof WebAssembly.RuntimeError}
          console.log(`bounds:${kind}:${index}:${getTrap}:${setTrap}:${Array.from({length:12},(_,i)=>e.getByte(a,BigInt(i))).every(x=>x===77n)}`);
         }
        }
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    let expected = """
        Byte:0:0:0:77,77,77,0,77,77,77,77,77,77,77,77
        Byte:-1:0:-1:77,77,77,-1,77,77,77,77,77,77,77,77
        Byte:81985529216486895:0:-17:77,77,77,-17,77,77,77,77,77,77,77,77
        Byte:-9223372036854775808:0:0:77,77,77,0,77,77,77,77,77,77,77,77
        Byte:9223372036854775807:0:-1:77,77,77,-1,77,77,77,77,77,77,77,77
        bounds:Byte:-1:true:true:true
        bounds:Byte:12:true:true:true
        bounds:Byte:9223372036854775807:true:true:true
        Short:0:0:0:77,77,77,0,0,77,77,77,77,77,77,77
        Short:-1:0:-1:77,77,77,-1,-1,77,77,77,77,77,77,77
        Short:81985529216486895:0:-12817:77,77,77,-17,-51,77,77,77,77,77,77,77
        Short:-9223372036854775808:0:0:77,77,77,0,0,77,77,77,77,77,77,77
        Short:9223372036854775807:0:-1:77,77,77,-1,-1,77,77,77,77,77,77,77
        bounds:Short:-1:true:true:true
        bounds:Short:11:true:true:true
        bounds:Short:9223372036854775807:true:true:true
        Int:0:0:0:77,77,77,0,0,0,0,77,77,77,77,77
        Int:-1:0:-1:77,77,77,-1,-1,-1,-1,77,77,77,77,77
        Int:81985529216486895:0:-1985229329:77,77,77,-17,-51,-85,-119,77,77,77,77,77
        Int:-9223372036854775808:0:0:77,77,77,0,0,0,0,77,77,77,77,77
        Int:9223372036854775807:0:-1:77,77,77,-1,-1,-1,-1,77,77,77,77,77
        bounds:Int:-1:true:true:true
        bounds:Int:9:true:true:true
        bounds:Int:9223372036854775807:true:true:true
        Long:0:0:0:77,77,77,0,0,0,0,0,0,0,0,77
        Long:-1:0:-1:77,77,77,-1,-1,-1,-1,-1,-1,-1,-1,77
        Long:81985529216486895:0:81985529216486895:77,77,77,-17,-51,-85,-119,103,69,35,1,77
        Long:-9223372036854775808:0:-9223372036854775808:77,77,77,0,0,0,0,0,0,0,-128,77
        Long:9223372036854775807:0:9223372036854775807:77,77,77,-1,-1,-1,-1,-1,-1,-1,127,77
        bounds:Long:-1:true:true:true
        bounds:Long:5:true:true:true
        bounds:Long:9223372036854775807:true:true:true
        UByte:0:0:0:77,77,77,0,77,77,77,77,77,77,77,77
        UByte:-1:0:255:77,77,77,-1,77,77,77,77,77,77,77,77
        UByte:81985529216486895:0:239:77,77,77,-17,77,77,77,77,77,77,77,77
        UByte:-9223372036854775808:0:0:77,77,77,0,77,77,77,77,77,77,77,77
        UByte:9223372036854775807:0:255:77,77,77,-1,77,77,77,77,77,77,77,77
        bounds:UByte:-1:true:true:true
        bounds:UByte:12:true:true:true
        bounds:UByte:9223372036854775807:true:true:true
        UShort:0:0:0:77,77,77,0,0,77,77,77,77,77,77,77
        UShort:-1:0:65535:77,77,77,-1,-1,77,77,77,77,77,77,77
        UShort:81985529216486895:0:52719:77,77,77,-17,-51,77,77,77,77,77,77,77
        UShort:-9223372036854775808:0:0:77,77,77,0,0,77,77,77,77,77,77,77
        UShort:9223372036854775807:0:65535:77,77,77,-1,-1,77,77,77,77,77,77,77
        bounds:UShort:-1:true:true:true
        bounds:UShort:11:true:true:true
        bounds:UShort:9223372036854775807:true:true:true
        UInt:0:0:0:77,77,77,0,0,0,0,77,77,77,77,77
        UInt:-1:0:4294967295:77,77,77,-1,-1,-1,-1,77,77,77,77,77
        UInt:81985529216486895:0:2309737967:77,77,77,-17,-51,-85,-119,77,77,77,77,77
        UInt:-9223372036854775808:0:0:77,77,77,0,0,0,0,77,77,77,77,77
        UInt:9223372036854775807:0:4294967295:77,77,77,-1,-1,-1,-1,77,77,77,77,77
        bounds:UInt:-1:true:true:true
        bounds:UInt:9:true:true:true
        bounds:UInt:9223372036854775807:true:true:true
        ULong:0:0:0:77,77,77,0,0,0,0,0,0,0,0,77
        ULong:-1:0:-1:77,77,77,-1,-1,-1,-1,-1,-1,-1,-1,77
        ULong:81985529216486895:0:81985529216486895:77,77,77,-17,-51,-85,-119,103,69,35,1,77
        ULong:-9223372036854775808:0:-9223372036854775808:77,77,77,0,0,0,0,0,0,0,-128,77
        ULong:9223372036854775807:0:9223372036854775807:77,77,77,-1,-1,-1,-1,-1,-1,-1,127,77
        bounds:ULong:-1:true:true:true
        bounds:ULong:5:true:true:true
        bounds:ULong:9223372036854775807:true:true:true
        Char:0:0:0:77,77,77,0,0,77,77,77,77,77,77,77
        Char:-1:0:65535:77,77,77,-1,-1,77,77,77,77,77,77,77
        Char:81985529216486895:0:52719:77,77,77,-17,-51,77,77,77,77,77,77,77
        Char:-9223372036854775808:0:0:77,77,77,0,0,77,77,77,77,77,77,77
        Char:9223372036854775807:0:65535:77,77,77,-1,-1,77,77,77,77,77,77,77
        bounds:Char:-1:true:true:true
        bounds:Char:11:true:true:true
        bounds:Char:9223372036854775807:true:true:true
        """ + "\n"
    #expect(result.stdout == expected)
  }
}
