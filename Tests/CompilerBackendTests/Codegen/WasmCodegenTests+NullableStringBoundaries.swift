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
        // Lone surrogates are constructed by the existing Char → String
        // runtime helper rather than by a lossy host Unicode conversion.
        for (i, text) in ["", "A", "AB", "é", "あ", "😀", "A😀Z", "e\u{0301}"].enumerated() {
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
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            let callees = ["__kk_string_firstOrNull_flat", "__kk_string_lastOrNull_flat", "__kk_string_singleOrNull_flat"]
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
