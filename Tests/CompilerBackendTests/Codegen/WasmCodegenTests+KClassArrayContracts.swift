import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kClassArrayIdentityUsesCanonicalComponentWithoutReplacingErasedClass() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    let wrappers: [(String, String, Int)] = [
      ("create", "__kk_kclass_create", 2),
      ("createArray", "__kk_kclass_create_array", 3),
      ("component", "__kk_array_component_type", 2),
      ("object", "kk_object_new", 2),
      ("isOpen", "__kk_kclass_is_open", 1),
      ("isFinal", "__kk_kclass_is_final", 1),
      ("register", "__kk_kclass_register_metadata", 8),
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_create_array", argumentCount: 3))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_create_array", argumentCount: 2))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_create_array", argumentCount: 4))
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result = fixture.call(w.1, a, &body)
      body.append(.returnValue(result))
      fixture.function(Int32(i + 1), w.0, p, body)
    }
    let lit = KIRExprKind.stringLiteral(interner.intern("kotlin.Array"))
    let name = arena.appendExpr(lit)
    fixture.function(30, "name", [], [.constValue(result: name, value: lit), .returnValue(name)])
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    let result = try runUnderNode(emission.bytes, script: """
      import fs from 'node:fs';
      const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
      const e=(await WebAssembly.instantiate(mod,{})).exports;
      const check=(ok,msg)=>{if(!ok)throw Error(msg)};
      const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
      const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
      const arr=token('kotlin.Array'),name=e.name(),nil=-9223372036854775808n;
      const i=e.component(3n,0n),s=e.component(2n,0n),a=e.component(1n,0n),n=e.component(arr,i);
      const n2=e.component(arr,s);
      check(i!==s&&i!==a&&n!==n2&&i!==0n,'distinct component descriptors');
      const ki=e.createArray(arr,name,i),ks=e.createArray(arr,name,s),ka=e.createArray(arr,name,a),kn=e.createArray(arr,name,n);
      console.log([ki===e.createArray(arr,name,i),ki===ks,ki===ka,kn===ki].join(':'));
      check(kn!==e.createArray(arr,name,n2)&&kn===e.createArray(arr,name,e.component(arr,i)),'canonical nested component');
      const plain=e.create(arr,name);
      check([ki,ks,ka,kn].every(x=>x!==plain)&&e.create(arr,name)===plain,'specialized-first keeps erased cache');
      for(const bad of [0n,nil,9223372036854775807n,e.object(3n,42n),i+1n]){
        check(e.createArray(arr,name,bad)===plain,'invalid descriptor degrades to erased class');
      }
      const nullable=e.createArray(arr|256n,name,i);
      check(nullable!==ki&&nullable===e.createArray(arr|256n,name,i),'exact owner token incl nullable bit');
      const secondToken=token('Other');
      const other=e.createArray(secondToken,name,i);
      check(other!==ki&&other===e.createArray(secondToken,name,i),'exact token keyed cache');
      // Reuse the existing token metadata list. Specialized cache rows must
      // not shadow either earlier or later real metadata registrations.
      e.register(arr,name,name,0n,512n,0n,0n,0n);
      for(const k of [plain,ki,ks,ka,kn])check(e.isOpen(k)===1n&&e.isFinal(k)===0n,'late metadata shared');
      const extra=e.createArray(arr,name,e.component(4n,0n));
      check(e.isOpen(extra)===1n&&e.isOpen(ki)===1n,'cache row cannot shadow metadata');
      e.register(arr,name,name,0n,256n,0n,0n,0n);
      for(const k of [plain,ki,ks,ka,kn,extra])check(e.isOpen(k)===0n&&e.isFinal(k)===1n,'latest metadata wins');
      check(e.createArray(arr,name,i)===ki&&e.create(arr,name)===plain,'metadata does not alter identity');
      """)
    let run = try #require(result)
    #expect(run.status == 0, Comment(rawValue: run.stderr))
    #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true:false:false:false")
  }
}
