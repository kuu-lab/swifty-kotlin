import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func jobKeyCompanionPreservesIdentityAndKeyConformance() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            [("key", "kk_job_key", 0), ("nonCancellable", "kk_non_cancellable_instance", 0),
             ("isType", "kk_op_is", 2)],
            arena: arena, type: type, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const token=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return BigInt.asIntN(64,(((h&((1n<<55n)-1n))||1n)<<9n)|6n)};
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            for(let i=0;i<2;i++) {
              const e=(await WebAssembly.instantiate(mod,{})).exports;
              const a=e.key(),b=e.key(),n=e.nonCancellable();
              check(a!==0n&&a===b&&a===e.key(),'canonical Job.Key');
              check(e.isType(a,token('kotlin.coroutines.CoroutineContext.Key'))===1n,'Key interface');
              check(e.isType(a,token('kotlinx.coroutines.Job.Key'))===1n,'Job.Key nominal identity');
              check(e.isType(a,token('kotlinx.coroutines.Job'))===0n,'key is not a job');
              check(a!==n&&n===e.nonCancellable(),'distinct noncancellable singleton');
              console.log('ok');
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\nok\n")
    }

    @Test func jobKeyCompanionRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_job_key", argumentCount: 0))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let context = WasmModuleContext(
                kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for arity in [1, 2] { _ = context.emittedHelperIndex(for: "kk_job_key", argumentCount: arity) }
            #expect(context.unresolvedCallees == [1, 2].map {
                WasmStubRecord(callee: "kk_job_key", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }

    @Test func rawJobKeyGetterUsesActualJobIdentityWithoutReplacingSourceOverride() throws {
        let emission = try makeJobOverrideEmission(rawWrapper: ("rawKey", "kk_job_key_get", 1))
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
            const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n), nil=-(1n<<63n);
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            for(let i=0;i<2;i++) {
              const e=(await WebAssembly.instantiate(mod,{})).exports;
              const nc=e.nonCancellable(),key=e.key();
              check(key!==0n&&e.rawKey(nc)===key,'runtime NonCancellable key');
              const customID=hash('test.CustomJob'),middleID=hash('test.MiddleJob');
              e.edge(customID,middleID); e.edge(middleID,hash('kotlinx.coroutines.Job'));
              const custom=e.object(2n,customID),otherKey=e.object(2n,hash('test.CustomKey'));
              e.installOverride(custom,otherKey);
              check(e.isType(custom,token('kotlinx.coroutines.Job'))===1n,'source transitive Job type');
              check(e.rawKey(custom)===key,'raw bridge uses canonical Job key');
              check(e.sourceKey(custom)===otherKey&&otherKey!==key,'source override preserved');
              const foreign=e.object(2n,hash('test.Foreign'));
              for(const x of [foreign,key,otherKey,0n,nil]) check(e.rawKey(x)===nil,'invalid receiver returns null');
              check(e.rawKey(nc)===e.key(),'singleton identity preserved');
              console.log('ok');
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\nok\n")
    }

    @Test func rawJobKeyGetterRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_job_key_get", argumentCount: 1))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for arity in [0, 2] { _ = ctx.emittedHelperIndex(for: "kk_job_key_get", argumentCount: arity) }
            #expect(ctx.unresolvedCallees == [0, 2].map {
                WasmStubRecord(callee: "kk_job_key_get", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }

    @Test func rawJobRuntimePredicateUsesActualSingletonAndPreservesSourceOverride() throws {
        let emission = try makeJobOverrideEmission(rawWrapper: ("runtime", "__kk_job_is_runtime", 1))
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
            const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n), nil=-(1n<<63n);
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            for(let i=0;i<2;i++) {
              const e=(await WebAssembly.instantiate(mod,{})).exports;
              const customID=hash('test.CustomJob'),middleID=hash('test.MiddleJob');
              e.edge(customID,middleID);e.edge(middleID,hash('kotlinx.coroutines.Job'));
              const custom=e.object(2n,customID),otherKey=e.object(2n,hash('test.CustomKey'));
              e.installOverride(custom,otherKey);
              check(e.isType(custom,token('kotlinx.coroutines.Job'))===1n,'nominal source Job');
              check(e.runtime(custom)===0n&&e.runtime(0n)===0n,'source and zero before singleton creation');
              const nc=e.nonCancellable(),key=e.key();
              check(nc!==0n&&e.runtime(nc)===1n&&e.nonCancellable()===nc,'actual runtime singleton');
              check(e.runtime(custom)===0n&&e.sourceKey(custom)===otherKey&&otherKey!==key,'source override preserved');
              const foreign=e.object(2n,hash('test.Foreign'));
              for(const x of [foreign,key,otherKey,0n,nil]) check(e.runtime(x)===0n,'not a runtime Job');
              check(e.runtime(nc)===1n,'singleton identity preserved');
              console.log('ok');
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\nok\n")
    }

    @Test func rawJobRuntimePredicateRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_job_is_runtime", argumentCount: 1))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for arity in [0, 2] { _ = ctx.emittedHelperIndex(for: "__kk_job_is_runtime", argumentCount: arity) }
            #expect(ctx.unresolvedCallees == [0, 2].map {
                WasmStubRecord(callee: "__kk_job_is_runtime", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }

    private func makeJobOverrideEmission(rawWrapper: (String, String, Int)) throws -> WasmEmissionResult {
        let arena = KIRArena(), type = TypeSystem().anyType
        let keySymbol = SymbolID(rawValue: 900)
        let symbols = SymbolTable()
        let overrideName = "customElementKey"
        let overrideSymbol = symbols.define(
            kind: .function, name: interner.intern(overrideName), fqName: [interner.intern(overrideName)],
            declSite: nil, visibility: .public, flags: [])
        symbols.setExternalLinkName("linked.custom.element.key", for: overrideSymbol)
        let value = arena.appendExpr(.unit)
        let override = makeFunction(
            symbol: overrideSymbol, name: overrideName,
            params: [KIRParameter(symbol: SymbolID(rawValue: 901), type: type)],
            body: [.loadGlobal(result: value, symbol: keySymbol), .returnValue(value)])
        var fixture = WasmRuntimeKIRFixture(
            arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: keySymbol, type: type))),
                                  arena.appendDecl(.function(override))], buildWrapper: makeFunction)
        let wrappers: [(String, String, Int)] = [
            ("key", "kk_job_key", 0), rawWrapper,
            ("nonCancellable", "kk_non_cancellable_instance", 0), ("object", "kk_object_new", 2),
            ("edge", "__kk_type_register_iface", 2), ("isType", "kk_op_is", 2),
        ]
        for (i, w) in wrappers.enumerated() {
            let p = fixture.param(w.2)
            let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(a, p).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = fixture.call(w.1, a, &body)
            body.append(.returnValue(result))
            fixture.function(Int32(10 + i), w.0, p, body)
        }
        let elementID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.coroutines.CoroutineContext.Element")
        let p = fixture.param(2)
        let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var body: [KIRInstruction] = zip(a, p).map { .constValue(result: $0.0, value: .symbolRef($0.1.symbol)) }
        body.append(.storeGlobal(value: a[1], symbol: keySymbol))
        let address = arena.appendExpr(.unit)
        body.append(.constValue(result: address, value: .externSymbolAddress(interner.intern("linked.custom.element.key"))))
        _ = fixture.call("kk_object_register_itable_iface", [a[0], fixture.int(elementID), fixture.int(0)], &body)
        _ = fixture.call("kk_object_register_itable_method", [a[0], fixture.int(0), fixture.int(3), address], &body)
        body.append(.returnValue(a[0]))
        fixture.function(50, "installOverride", p, body)
        let receiverParam = fixture.param(1)
        let receiver = arena.appendExpr(.symbolRef(receiverParam[0].symbol))
        let result = arena.appendExpr(.unit)
        fixture.function(51, "sourceKey", receiverParam, [
            .constValue(result: receiver, value: .symbolRef(receiverParam[0].symbol)),
            .virtualCall(symbol: nil, callee: interner.intern("key"), receiver: receiver, arguments: [],
                         result: result, canThrow: false, thrownResult: nil,
                         dispatch: .itableDynamic(interfaceTypeID: elementID, methodSlot: 3)),
            .returnValue(result),
        ])
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        return try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
    }
}
