import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func nullableStringBoundariesUseUTF16UnitsAndDistinguishZeroFromNull() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
        let wrappers: [(String, String, Int)] = [
            ("first", "__kk_string_firstOrNull_flat", 1),
            ("last", "__kk_string_lastOrNull_flat", 1),
            ("single", "__kk_string_singleOrNull_flat", 1),
            ("length", "kk_string_length", 1),
            ("get", "kk_string_get", 2),
            ("char", "__kk_wasm_char_to_string", 1),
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
        appendStringBoundaryLiterals(arena: arena, fixture: &fixture)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let wasi = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: nil)
        #expect(wasi.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-(1n<<63n);
            const format=x=>x===nil?'null':String(x);
            const inputs=[e.s0(),e.char(0n),e.s1(),e.s2(),e.s3(),e.s4(),e.s5(),e.char(55357n),e.char(56832n),e.s6(),e.s7()];
            for(const s of inputs){
              const n=e.length(s),a=e.first(s),b=e.last(s),c=e.single(s);
              if(a!==(n===0n?nil:e.get(s,0n))||b!==(n===0n?nil:e.get(s,n-1n))||c!==(n===1n?a:nil))throw Error('boundary mismatch');
              if(a!==e.first(s)||b!==e.last(s)||c!==e.single(s))throw Error('cache changed result');
              console.log([n,a,b,c].map(format).join(':'));
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        // Pinned Kotlin 2.4.20 source UTF-16 oracle.
        #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0:null:null:null
        1:0:0:0
        1:65:65:65
        2:65:66:null
        1:233:233:233
        1:12354:12354:12354
        2:55357:56832:null
        1:55357:55357:55357
        1:56832:56832:56832
        4:65:90:null
        2:101:769:null
        """)
    }

    @Test func nullableStringBoundariesRejectInvalidArity() {
        assertStringBoundaryArity(callees: ["__kk_string_firstOrNull_flat", "__kk_string_lastOrNull_flat", "__kk_string_singleOrNull_flat"])
    }

    @Test func throwingStringBoundariesUseUTF16UnitsAndTypedFailures() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let error = SymbolID(rawValue: 80)
        var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: error, type: type)))],
            buildWrapper: makeFunction)
        let wrappers: [(String, String, Int, Bool)] = [
            ("first", "__kk_string_first_flat", 1, true),
            ("last", "__kk_string_last_flat", 1, true),
            ("single", "__kk_string_single_flat", 1, true),
            ("length", "kk_string_length", 1, false),
            ("char", "__kk_wasm_char_to_string", 1, false),
            ("message", "__kk_throwable_message", 1, false),
            ("isType", "kk_op_is", 2, false),
        ]
        for (i, w) in wrappers.enumerated() {
            let p = fixture.param(w.2)
            let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(a, p).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let thrown = w.3 ? arena.appendExpr(.unit) : nil
            let result = fixture.call(w.1, a, &body, thrown: thrown)
            if let thrown { body.append(.storeGlobal(value: thrown, symbol: error)) }
            body.append(.returnValue(result))
            fixture.function(Int32(i + 1), w.0, p, body)
        }
        let last = arena.appendExpr(.unit)
        fixture.function(10, "error", [], [.loadGlobal(result: last, symbol: error), .returnValue(last)])
        appendStringBoundaryLiterals(arena: arena, fixture: &fixture)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let wasi = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: nil)
        #expect(wasi.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const e=(await WebAssembly.instantiate(mod,{})).exports;
            const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
            const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
            const read=(p,o)=>new DataView(e.memory.buffer).getBigInt64(Number(p)+o,true);
            const string=p=>new TextDecoder().decode(new Uint8Array(e.memory.buffer,Number(read(p,0)),Number(read(p,16))));
            function outcome(call,s){
              const v=call(s),err=e.error();
              if(err===0n)return String(v);
              if(v!==0n)throw Error('throw must return integer failure value');
              let k;
              for(const name of ['NoSuchElementException','IllegalArgumentException'])
                if(e.isType(err,token('kotlin.'+name))===1n)k=name;
              if(!k||e.isType(err,token('kotlin.Throwable'))!==1n)throw Error('typed failure');
              return k+':'+string(e.message(err));
            }
            const inputs=[e.s0(),e.char(0n),e.s1(),e.s2(),e.s3(),e.s4(),e.s5(),e.char(55357n),e.char(56832n),e.s6(),e.s7()];
            for(const s of inputs){
              const n=e.length(s);
              const row=[String(n),outcome(e.first,s),outcome(e.last,s),outcome(e.single,s)].join('|');
              if(row!==[String(n),outcome(e.first,s),outcome(e.last,s),outcome(e.single,s)].join('|'))throw Error('repeated outcome');
              console.log(row);
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        // Pinned Kotlin 2.4.20 source UTF-16 oracle.
        #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0|NoSuchElementException:Char sequence is empty.|NoSuchElementException:Char sequence is empty.|NoSuchElementException:Char sequence is empty.
        1|0|0|0
        1|65|65|65
        2|65|66|IllegalArgumentException:Char sequence has more than one element.
        1|233|233|233
        1|12354|12354|12354
        2|55357|56832|IllegalArgumentException:Char sequence has more than one element.
        1|55357|55357|55357
        1|56832|56832|56832
        4|65|90|IllegalArgumentException:Char sequence has more than one element.
        2|101|769|IllegalArgumentException:Char sequence has more than one element.
        """)
    }

    @Test func throwingStringBoundariesRejectInvalidArity() {
        assertStringBoundaryArity(callees: ["__kk_string_first_flat", "__kk_string_last_flat", "__kk_string_single_flat"])
    }

    private func appendStringBoundaryLiterals(arena: KIRArena, fixture: inout WasmRuntimeKIRFixture) {
        // Lone surrogates are constructed by the existing Char → String
        // runtime helper rather than by a lossy host Unicode conversion.
        for (i, text) in ["", "A", "AB", "é", "あ", "😀", "A😀Z", "e\u{0301}"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            fixture.function(Int32(20 + i), "s" + String(i), [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
    }

    private func assertStringBoundaryArity(callees: [String]) {
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for callee in callees {
                #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 1))
                for arity in [0, 2] { _ = ctx.emittedHelperIndex(for: callee, argumentCount: arity) }
            }
            #expect(ctx.unresolvedCallees == callees.flatMap { callee in
                [0, 2].map { WasmStubRecord(callee: callee, argumentCount: $0, target: target, reason: .invalidArity) }
            })
        }
    }
}
