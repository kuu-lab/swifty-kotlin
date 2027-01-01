import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func kPropertyStubExtendedConstructorsReserveCompleteBody() throws {
        // Validate the emitted allocation before executing the constructors.
        // This keeps the baseline check purely structural.
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            ctx.thrownGlobal = ctx.module.addGlobal(initialValue: 0, name: "thrown")
            ctx.heapGlobal = ctx.module.addGlobal(initialValue: 0, name: "heap")
            ctx.dataEndGlobal = ctx.module.addGlobal(initialValue: 0, name: "dataEnd")
            for (callee, arity, slots): (String, Int, Int64) in [
                ("__kk_kproperty_stub_create", 2, 4),
                ("__kk_kproperty_stub_create_local", 4, 6),
                ("__kk_kproperty_stub_create_member", 4, 6),
            ] {
                var reason = WasmStubReason.implementationUnavailable
                let body = try #require(WasmRuntimeHelpers.emittedBody(
                    for: callee, argumentCount: arity, context: ctx, failureReason: &reason))
                let allocation = try #require(ctx.helperIndexByName["kk_object_new/2"])
                var expected = WasmCode()
                expected.u(1)
                expected.u(1)
                expected.op(WasmValType.i64.rawValue)
                expected.i64Const(slots)
                expected.i64Const(WasmModuleContext.WasmLayout.kpropertyStubTypeID)
                expected.call(allocation)
                #expect(Array(body.bytes.prefix(expected.bytes.count)) == expected.bytes, Comment(rawValue: callee))
            }
            #expect(ctx.unresolvedCallees.isEmpty)
        }
    }

    @Test func kPropertyStubExtendedConstructorsPreserveOrdinaryFields() throws {
        // This test is executed only after the allocation-shape test passes.
        let arena = KIRArena()
        let type = TypeSystem().anyType
        var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
        let wrappers: [(String, String, Int)] = [
            ("basic", "__kk_kproperty_stub_create", 2),
            ("local", "__kk_kproperty_stub_create_local", 4),
            ("member", "__kk_kproperty_stub_create_member", 4),
        ]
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
        for (i, text) in ["a", "b", "read", "write", "Int", "local-id"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            fixture.function(Int32(20 + i), "s" + String(i), [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const e=(await WebAssembly.instantiate(mod,{})).exports;
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            const read=(h,o)=>new DataView(e.memory.buffer).getBigInt64(Number(h)+o,true);
            const type=e.s4(),identity=e.s5();
            const basic=e.basic(e.s0(),type);
            check(read(basic,-8)===4n&&read(basic,16)===e.s0()&&read(basic,24)===type,'basic unchanged');
            for(const [construct,name,third,marker,mutable] of [
              [e.local,e.s0(),identity,1n,0n],[e.local,e.s1(),identity,1n,1n],
              [e.member,e.s2(),1n,0n,0n],[e.member,e.s3(),1n,0n,1n],
            ]){
              const h=construct(name,type,third,mutable);
              check(read(h,-8)===6n,'complete body');
              check(read(h,16)===name&&read(h,24)===type,'name and return type unchanged');
              check(read(h,32)===marker&&read(h,40)===mutable,'local marker and mutability unchanged');
            }
            console.log('ok');
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\n")
    }
}
