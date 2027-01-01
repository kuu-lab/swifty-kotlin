import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func synchronousSemaphorePreservesPermitAccountingAndLeavesSuspendAcquireUnsupported() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))],
      buildWrapper: makeFunction)
    let wrappers: [(String, String, Int, Bool)] = [
      ("create", "__kk_semaphore_create", 1, false),
      ("available", "__kk_semaphore_availablePermits", 1, false),
      ("take", "__kk_semaphore_tryAcquire", 1, false),
      ("release", "kk_semaphore_release", 1, true),
      ("suspendAcquire", "kk_semaphore_acquire", 2, false),
      ("object", "kk_object_new", 2, false),
      ("isType", "kk_op_is", 2, false),
      ("message", "__kk_throwable_message", 1, false),
      ("length", "kk_string_length", 1, false),
      ("char", "kk_string_get", 2, false),
      ("mutex", "__kk_mutex_create", 0, false),
    ]
    for (_, name, arity, _) in wrappers.prefix(4) {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))
    }
    for (i, wrapper) in wrappers.enumerated() {
      let parameters = fixture.param(wrapper.2)
      let arguments = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(arguments, parameters).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = wrapper.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(wrapper.1, arguments, &body, thrown: thrown)
      if let thrown { body.append(.storeGlobal(value: thrown, symbol: lastError)) }
      body.append(.returnValue(result))
      fixture.function(Int32(i + 1), wrapper.0, parameters, body)
    }
    let error = arena.appendExpr(.unit)
    fixture.function(40, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(Set(emission.stubbedCallees) == ["kk_semaphore_acquire"])
    let result = try runUnderNode(emission.bytes, script: """
      import fs from 'node:fs';
      const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
      const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-9223372036854775808n;
      const check=(ok,msg)=>{if(!ok)throw Error(msg)};
      const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
      const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
      const read=s=>String.fromCharCode(...Array.from({length:Number(e.length(s))},(_,i)=>Number(e.char(s,BigInt(i)))));
      const release=h=>{const v=e.release(h),x=e.lastError();check(v===0n,'raw Unit result');if(!x)return 'ok';check(e.isType(x,token('kotlin.IllegalStateException'))===1n,'exception type');return 'IllegalStateException:'+read(e.message(x))};
      const b=v=>v===1n, count=h=>e.available(h);
      const a=e.create(3n),c=e.create(1n),large=e.create(2147483647n);
      check(a!==c&&a!==large&&c!==large,'separate handles');
      check(b(e.take(a)),'factory initially acquired permit');
      console.log([count(a),count(c),count(large)].join(':'));
      console.log([b(e.take(a)),b(e.take(a)),b(e.take(a)),count(a),count(c)].join(':'));
      console.log([release(a),count(a),b(e.take(a)),count(a)].join(':'));
      console.log([release(c),count(c),b(e.take(c)),b(e.take(c)),count(c),release(c),count(c)].join(':'));
      console.log([b(e.take(large)),count(large),release(large),count(large)].join(':'));
      // Raw checked arithmetic, distinct from the pinned JVM implementation's extreme overflow.
      check(release(large)==='IllegalStateException:The number of released permits cannot be greater than 2147483647'&&count(large)===2147483647n,'Int.MAX_VALUE over-release never overflows');
      console.log([release(a),release(a),release(a),count(a),release(a),count(a)].join(':'));
      const traps=f=>{try{f();return false}catch(err){return err instanceof WebAssembly.RuntimeError}};
      const rawZero=e.create(0n);check(count(rawZero)===0n&&!b(e.take(rawZero))&&release(rawZero)==='IllegalStateException:The number of released permits cannot be greater than 0','raw zero contract');
      for(const v of [-1n,2147483648n,nil,9223372036854775807n])check(traps(()=>e.create(v)),'invalid raw permits');
      for(const h of [0n,nil,e.object(4n,7777n),e.mutex(),9223372036854775807n,a+1n]){
        check(traps(()=>count(h))&&traps(()=>e.take(h))&&traps(()=>e.release(h)),'invalid receiver traps');
      }
      check(traps(()=>e.suspendAcquire(a,0n))&&count(a)===3n,'unsupported suspend does not mutate');
      check(b(e.take(a))&&release(a)==='ok'&&e.lastError()===0n,'success clears previous exception');
      const f=(await WebAssembly.instantiate(mod,{})).exports,fa=f.create(1n);
      check(f.take(fa)===1n&&f.available(fa)===0n&&count(a)===3n,'instance isolation');
      """)
    let run = try #require(result)
    #expect(run.status == 0, Comment(rawValue: run.stderr))
    // Kotlin 2.4.20 / kotlinx-coroutines 1.8.0 synchronous public reference.
    #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
      2:1:2147483647
      true:true:false:0:1
      ok:1:true:0
      IllegalStateException:The number of released permits cannot be greater than 1:1:true:false:0:ok:1
      true:2147483646:ok:2147483647
      ok:ok:ok:3:IllegalStateException:The number of released permits cannot be greater than 3:3
      """)
  }
}
