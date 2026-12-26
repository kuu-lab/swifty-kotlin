@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func floatingRangeBridgesUseOrderedIEEEComparisonsAndTypedProbes() throws {
        let arena = KIRArena()
        var helpers: [(String, String, Int)] = []
        for (prefix, width) in [("d", "double"), ("f", "float")] {
            helpers += [
                (prefix + "Closed", "__kk_" + width + "_rangeTo", 2),
                (prefix + "Open", "__kk_" + width + "_rangeUntil", 2),
                (prefix + "Start", "__kk_" + width + "_range_start", 1),
                (prefix + "End", "__kk_" + width + "_range_endInclusive", 1),
                (prefix + "Contains", "__kk_" + width + "_range_contains", 2),
                (prefix + "Empty", "__kk_" + width + "_range_isEmpty", 1),
                (prefix + "Less", "__kk_" + width + "_range_lessThanOrEquals", 3),
                (prefix + "Box", "__kk_wasm_box_" + width, 1),
                (prefix + "Unbox", "__kk_wasm_unbox_" + width, 1),
            ]
        }
        helpers += [
            ("probeEndpoint", "__kk_floating_range_endpoint_or_null", 2),
            ("probeContains", "__kk_floating_range_contains_or_null", 2),
            ("probeEmpty", "__kk_floating_range_isEmpty_or_null", 1),
            ("probeLess", "__kk_floating_range_lessThanOrEquals_or_null", 3),
            ("other", "kk_object_new", 2),
            ("isType", "kk_op_is", 2),
        ]
        let declarations = helpers.enumerated().map { index, helper in
            let parameters = (0..<helper.2).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(index * 4 + $0 + 100)), type: TypeID(rawValue: 0))
            }
            let inputs = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
            let result = arena.appendExpr(.unit)
            let body: [KIRInstruction] = zip(inputs, parameters).map {
                .constValue(result: $0, value: .symbolRef($1.symbol))
            }
            return arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)),
                name: helper.0, params: parameters,
                body: body + [
                    .call(callee: interner.intern(helper.1), arguments: inputs, result: result, canThrow: false),
                    .returnValue(result),
                ]
            )))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let diagnostics = DiagnosticEngine()
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let closedToken = (WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.ClosedRange") << 9) | 6
        let openToken = (WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.OpenEndRange") << 9) | 6
        let floatingToken = (WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.ClosedFloatingPointRange") << 9) | 6
        let userRangeType = WasmRuntimeHelpers.stableNominalTypeID("example.UserRange")
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const e = instance.exports;
        const dv = new DataView(new ArrayBuffer(8));
        const dBits = n => { dv.setFloat64(0,n,true); return dv.getBigInt64(0,true); };
        const fBits = n => { dv.setFloat32(0,n,true); return BigInt(dv.getUint32(0,true)); };
        const bool = n => n === 1n;
        const nullWord = -(1n << 63n);
        function check(ok, message) { if (!ok) throw new Error(message); }
        const cases = [
            [-1,3,-1],[-1,3,3],[4,-1,0],[0,-0,-0],[NaN,3,1],[-1,NaN,1],[-1,3,NaN],
            [-Infinity,Infinity,Infinity],[Infinity,Infinity,Infinity],[-Infinity,-Infinity,-Infinity]
        ];
        for (const [a,b,v] of cases) {
            for (const [prefix,bits,rawBits] of [
                ["d",dBits, x=>BigInt.asIntN(64,x)],["f",fBits, x=>BigInt.asIntN(32,x)]
            ]) {
                for (const open of [false,true]) {
                    const r=e[prefix+(open?"Open":"Closed")](bits(a),bits(b));
                    const start=rawBits(e[prefix+"Start"](r)), end=rawBits(e[prefix+"End"](r));
                    const contains=e[prefix+"Contains"](r,bits(v)), empty=e[prefix+"Empty"](r);
                    const less=e[prefix+"Less"](r,bits(a),bits(b));
                    const boxedV=e[prefix+"Box"](bits(v));
                    check(e.probeContains(r,boxedV)===contains,"boxed contains probe");
                    check(e.probeEmpty(r)===empty,"empty probe");
                    check(e.probeLess(r,e[prefix+"Box"](bits(a)),e[prefix+"Box"](bits(b)))===less,"less probe");
                    if(open) {
                        check(e.probeEndpoint(r,0n)===nullWord,"open endpoint must defer");
                    } else {
                        const s=e.probeEndpoint(r,0n), t=e.probeEndpoint(r,1n);
                        check(s!==nullWord && t!==nullWord,"closed endpoints must be boxed");
                        check(rawBits(e[prefix+"Unbox"](s))===start &&
                              rawBits(e[prefix+"Unbox"](t))===end,"endpoint unboxing");
                    }
                    const closedType=bool(e.isType(r,\(closedToken)n));
                    const openType=bool(e.isType(r,\(openToken)n));
                    const floatingType=bool(e.isType(r,\(floatingToken)n));
                    check(floatingType===!open,"floating interface identity");
                    console.log([prefix+(open?"o":"c"),start,end,bool(contains),bool(empty),
                                 ...(open?[]:[bool(less)]),closedType,openType].join(":"));
                }
            }
        }
        // The Native bridge also accepts the opposite width when boxed.
        const crossD = e.dClosed(e.fBox(fBits(-1)),e.fBox(fBits(3)));
        check(e.dStart(crossD)===dBits(-1) && e.dEnd(crossD)===dBits(3),"Float box to Double endpoints");
        check(e.dContains(crossD,e.fBox(fBits(2)))===1n,"Float box to Double membership");
        const crossF = e.fClosed(e.dBox(dBits(-1)),e.dBox(dBits(3)));
        check(e.fStart(crossF)===fBits(-1) && e.fEnd(crossF)===fBits(3),"Double box to Float endpoints");
        check(e.fContains(crossF,e.dBox(dBits(2)))===1n,"Double box to Float membership");
        const userRange = e.other(5n, \(userRangeType)n);
        for (const value of [userRange,0n,nullWord,7n]) {
            check(e.probeContains(value,0n)===nullWord,"non-runtime contains must defer");
            check(e.probeEmpty(value)===nullWord,"non-runtime empty must defer");
            check(e.probeLess(value,0n,0n)===nullWord,"non-runtime comparison must defer");
            check(e.probeEndpoint(value,0n)===nullWord,"non-runtime endpoint must defer");
        }
        let trapped=false;
        try { e.dContains(userRange,0n); } catch (err) { trapped=err instanceof WebAssembly.RuntimeError; }
        check(trapped,"wrong concrete range receiver must trap");
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == """
        dc:-4616189618054758400:4613937818241073152:true:false:true:true:false
        do:-4616189618054758400:4613937818241073152:true:false:false:true
        fc:-1082130432:1077936128:true:false:true:true:false
        fo:-1082130432:1077936128:true:false:false:true
        dc:-4616189618054758400:4613937818241073152:true:false:true:true:false
        do:-4616189618054758400:4613937818241073152:false:false:false:true
        fc:-1082130432:1077936128:true:false:true:true:false
        fo:-1082130432:1077936128:false:false:false:true
        dc:4616189618054758400:-4616189618054758400:false:true:false:true:false
        do:4616189618054758400:-4616189618054758400:false:true:false:true
        fc:1082130432:-1082130432:false:true:false:true:false
        fo:1082130432:-1082130432:false:true:false:true
        dc:0:-9223372036854775808:true:false:true:true:false
        do:0:-9223372036854775808:false:true:false:true
        fc:0:-2147483648:true:false:true:true:false
        fo:0:-2147483648:false:true:false:true
        dc:9221120237041090560:4613937818241073152:false:true:false:true:false
        do:9221120237041090560:4613937818241073152:false:true:false:true
        fc:2143289344:1077936128:false:true:false:true:false
        fo:2143289344:1077936128:false:true:false:true
        dc:-4616189618054758400:9221120237041090560:false:true:false:true:false
        do:-4616189618054758400:9221120237041090560:false:true:false:true
        fc:-1082130432:2143289344:false:true:false:true:false
        fo:-1082130432:2143289344:false:true:false:true
        dc:-4616189618054758400:4613937818241073152:false:false:true:true:false
        do:-4616189618054758400:4613937818241073152:false:false:false:true
        fc:-1082130432:1077936128:false:false:true:true:false
        fo:-1082130432:1077936128:false:false:false:true
        dc:-4503599627370496:9218868437227405312:true:false:true:true:false
        do:-4503599627370496:9218868437227405312:false:false:false:true
        fc:-8388608:2139095040:true:false:true:true:false
        fo:-8388608:2139095040:false:false:false:true
        dc:9218868437227405312:9218868437227405312:true:false:true:true:false
        do:9218868437227405312:9218868437227405312:false:true:false:true
        fc:2139095040:2139095040:true:false:true:true:false
        fo:2139095040:2139095040:false:true:false:true
        dc:-4503599627370496:-4503599627370496:true:false:true:true:false
        do:-4503599627370496:-4503599627370496:false:true:false:true
        fc:-8388608:-8388608:true:false:true:true:false
        fo:-8388608:-8388608:false:true:false:true

        """)
    }
}
