import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kClassCompanionMetadataReturnsCanonicalTypedClass() throws {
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
      WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_companion_object", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_companion_object", argumentCount: 2))
    for (i, name) in [
      "get", "create", "register", "nested", "badRegister", "object", "isType", "edge",
    ].enumerated() {
      let p = param(
        name == "register" || name == "nested"
          ? 3 : ["create", "badRegister", "isType", "edge"].contains(name) ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "get": result = call("__kk_kclass_companion_object", a, &body)
      case "create": result = call("__kk_kclass_create", a, &body)
      case "register": result = call("__kk_kclass_register_companion", a, &body)
      case "nested": result = call("__kk_kclass_register_nested_class", a, &body)
      case "badRegister": result = call("__kk_kclass_register_companion", a, &body)
      case "object": result = call("kk_object_new", [int(11), a[0]], &body)
      case "edge": result = call("kk_type_register_super", a, &body)
      default: result = call("kk_op_is", a, &body)
      }
      body.append(.returnValue(result))
      function(Int32(30 + i), name, p, body)
    }
    for (i, name) in ["Default.Companion", "Named.Custom", "Other"].enumerated() {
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
        const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
        const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
        const typeNames=['KClass','KClassifier','KAnnotatedElement','KDeclarationContainer'].map(s=>'kotlin.reflect.'+s);
        const types=typeNames.map(token);
        const d=token('Default'),n=token('Named'),x=token('NoCompanion'),dc=token('Default.Companion'),nc=token('Named.Custom'),oc=token('Other');
        const dn=e.name0(),nn=e.name1(),on=e.name2();
        const dclass=e.create(d,on),nclass=e.create(n,on),xclass=e.create(x,on);
        const expectedD=e.create(dc,dn),expectedN=e.create(nc,nn);
        e.register(d,dc,dn);e.register(n,nc,nn);e.nested(d,oc,on);
        const rows=[[dclass,expectedD],[nclass,expectedN],[xclass,nil]];
        let old=true;
        for(const [k,expected] of rows){
         const v=e.get(k);if(v!==0n)old=false;
         console.log([v===expected,v===expected,...types.map(t=>e.isType(v,t)===1n)].join(':'));
        }
        check(!old,"zero companion stub");
        check(e.get(dclass)===expectedD,'unrelated nested row');
        e.register(d,0n,on);e.badRegister(d,oc);check(e.get(dclass)===expectedD,'zero/incomplete ignored');
        e.register(d,oc,on);check(e.get(dclass)===e.create(oc,on),'last valid registration wins');
        const late=e.create(765n,on);check(e.get(late)===nil,'missing prior registration');
        e.register(765n,nc,nn);check(e.get(late)===expectedN,'late registration');
        for(const v of [0n,nil,9223372036854775807n,e.object(42n)])check(e.get(v)===nil,'invalid KClass');
        check(e.get(e.create(d|256n,on))===nil,'exact token incl nullable bit');
        check(e.isType(expectedD,token('kotlin.String'))===0n,'KClass not String');
        const src=hash('Custom'),dst=hash('Parent');e.edge(src,dst);
        check(e.isType(e.object(src),token('Parent'))===1n,'ordinary nominal graph preserved');
        check(e.isType(e.object(src),token('kotlin.reflect.KClass'))===0n,'ordinary object not KClass');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        true:true:true:true:true:true
        true:true:true:true:true:true
        true:true:false:false:false:false
        """)
  }
}
