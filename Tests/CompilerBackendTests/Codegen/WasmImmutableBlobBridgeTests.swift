import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func immutableBlobCopiesTruncatedShortsAndRetainsNominalIdentity() throws {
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
      ("array", "kk_array_new", 1),
      ("tag", "kk_array_tag_type", 2),
      ("set", "kk_array_set", 3),
      ("blob", "__kk_immutable_blob_of", 2),
      ("size", "__kk_byteArray_size", 1),
      ("get", "kk_native_byteArray_getByteAt", 2),
      ("setByte", "kk_native_byteArray_setByteAt", 3),
      ("typeID", "kk_object_type_id", 1),
      ("isType", "kk_op_is", 2)
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_immutable_blob_of", argumentCount: 2))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_immutable_blob_of", argumentCount: 1))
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
        const make=(values,tag=false)=>{const a=e.array(BigInt(values.length));if(tag)e.tag(a,28510539081609069n);values.forEach((v,i)=>e.set(a,BigInt(i),BigInt(v)));return a};
        const vals=[-32768,-257,-256,-129,-128,-1,0,1,127,128,255,256,257,32767];
        const rows=(a)=>Array.from({length:Number(e.size(a))},(_,i)=>e.get(a,BigInt(i))).join(',');
        for(const tagged of [false,true]){
         const a=make(vals,tagged),b=e.blob(a,BigInt(vals.length)),c=e.blob(a,1n);
         console.log(`${tagged}:${b!==a&&b!==c}:${e.size(b)}:${rows(b)}:${rows(c)}`);
         e.set(a,0n,99n);console.log(`copy:${e.get(b,0n)}:${e.get(c,0n)}:${e.get(e.blob(a,999n),0n)}`);
         console.log(`type:${e.typeID(b)===18210716975239696n}:${e.isType(b,(18210716975239696n<<9n)|6n)!==0n}:${e.isType(b,(23823722262093537n<<9n)|6n)===0n}`);
         let readTrap=false,writeTrap=false;try{e.get(b,BigInt(vals.length))}catch(x){readTrap=x instanceof WebAssembly.RuntimeError}try{e.setByte(b,0n,1n)}catch(x){writeTrap=x instanceof WebAssembly.RuntimeError}
         console.log(`scope:${readTrap}:${writeTrap}:${e.get(b,0n)===0n}`);
        }
        const z=e.blob(e.array(0n),0n),zz=e.blob(e.array(0n),0n);
        console.log(`empty:${z!==0n&&z!==zz}:${e.size(z)}`);
        console.log(`null:${e.blob(0n,0n)===0n}`);
        const all=e.array(65536n);e.tag(all,28510539081609069n);for(let i=0;i<65536;i++)e.set(all,BigInt(i),BigInt(i-32768));const b=e.blob(all,65536n);
        let matches=0; for(let i=0;i<65536;i++)if(e.get(b,BigInt(i))===BigInt.asIntN(8,BigInt(i-32768)))matches++;
        console.log(`exhaustive:${matches}:${e.size(b)}`);
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    let expected = """
        false:true:14:0,-1,0,127,-128,-1,0,1,127,-128,-1,0,1,-1:0,-1,0,127,-128,-1,0,1,127,-128,-1,0,1,-1
        copy:0:0:99
        type:true:true:true
        scope:true:true:true
        true:true:14:0,-1,0,127,-128,-1,0,1,127,-128,-1,0,1,-1:0,-1,0,127,-128,-1,0,1,127,-128,-1,0,1,-1
        copy:0:0:99
        type:true:true:true
        scope:true:true:true
        empty:true:0
        null:true
        exhaustive:65536:65536
        """ + "\n"
    #expect(result.stdout == expected)
  }
}
