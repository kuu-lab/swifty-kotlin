@testable import CompilerBackend
@testable import CompilerCore
import Testing
import RuntimeABI

extension WasmCodegenTests {
    private func emitRangeHelpers(_ helpers: [(String, String, Int)]) throws -> [UInt8] {
        let arena = KIRArena()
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
        return emission.bytes
    }

    @Test
    func intRangeProbeRecognizesOnlyFactoryAllocatedIntRanges() throws {
        let bytes = try emitRangeHelpers([
            ("probe", "__kk_int_range_box_or_null", 1),
            ("closed", "__kk_op_rangeTo", 2),
            ("open", "__kk_op_rangeUntil", 2),
            ("contains", "__kk_range_contains", 2),
            ("empty", "__kk_range_isEmpty", 1),
            ("down", "__kk_op_downTo", 2),
            ("long", "__kk_long_rangeTo", 2),
            ("char", "__kk_char_rangeTo", 2),
            ("uint", "__kk_uint_rangeTo", 2),
            ("ulong", "__kk_ulong_rangeTo", 2),
            ("float", "__kk_float_rangeUntil", 2),
            ("double", "__kk_double_rangeUntil", 2),
            ("other", "kk_object_new", 2),
            ("array", "kk_array_new", 1),
        ])
        guard nodePath() != nil else { return }
        let nominal = WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.IntRange")
        let run = try runUnderNode(bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const e = instance.exports;
        const sentinel = -(1n << 63n), nominal = \(nominal)n;
        function check(ok, message) { if (!ok) throw new Error(message); }
        const closed = e.closed(-2n,3n), open = e.open(-2n,3n), empty = e.open(0n,-2147483648n);
        for (const r of [closed,open,empty]) check(e.probe(r) === r, "factory " + r);
        check(e.contains(closed,3n) === 1n && e.contains(open,3n) === 0n, "endpoints");
        check(e.empty(empty) === 1n, "exclusive minimum");
        const other = e.other(5n,nominal), array = e.array(5n);
        for (const r of [other,array,0n,1n,-1n,sentinel,closed+1n,closed+(1n<<32n),closed-(1n<<32n),
                         e.down(3n,1n),e.long(1n,3n),e.char(1n,3n),e.uint(1n,3n),e.ulong(1n,3n),
                         e.float(0n,0n),e.double(0n,0n)]) {
            check(e.probe(r) === sentinel, "invalid " + r);
        }
        const short = e.other(1n,nominal);
        const view = new DataView(e.memory.buffer);
        const meta = r => view.getBigInt64(Number(r)-8,true);
        check(meta(other) === 5n && meta(array) === 5n, "layout and length");
        check(view.getBigInt64(Number(open)-16,true) === nominal, "nominal identity");
        view.setBigInt64(Number(short)-8,meta(open),true);
        check(e.probe(short) === sentinel, "truncated object");
        view.setBigInt64(Number(open)-16,nominal+1n,true);
        check(e.probe(open) === sentinel, "wrong type");
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
    }

    @Test
    func floatingRangeBridgesUseOrderedIEEEComparisonsAndTypedProbes() throws {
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
        let bytes = try emitRangeHelpers(helpers)
        guard nodePath() != nil else { return }
        let closedToken = (WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.ClosedRange") << 9) | 6
        let openToken = (WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.OpenEndRange") << 9) | 6
        let floatingToken = (WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.ClosedFloatingPointRange") << 9) | 6
        let userRangeType = WasmRuntimeHelpers.stableNominalTypeID("example.UserRange")
        let run = try runUnderNode(bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const e = instance.exports;
        const dv = new DataView(new ArrayBuffer(8));
        const dBits = n => { dv.setFloat64(0,n,true); return dv.getBigInt64(0,true); };
        const fBits = n => { dv.setFloat32(0,n,true); return BigInt(dv.getUint32(0,true)); };
        const bool = n => n === 1n;
        const nullWord = -(1n << 63n);
        const openStart = \(RuntimeFloatingRangeEndpointSelector.openStart.rawValue)n;
        const openEnd = \(RuntimeFloatingRangeEndpointSelector.openEndExclusive.rawValue)n;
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
                        for (const code of [nullWord,-1n,0n,1n,4n,(1n<<63n)-1n]) {
                            check(e.probeEndpoint(r,code)===nullWord,"open legacy/unknown endpoint must defer");
                        }
                        const s=e.probeEndpoint(r,openStart), t=e.probeEndpoint(r,openEnd);
                        check(s!==nullWord && t!==nullWord,"explicit open endpoints must be boxed");
                        check(rawBits(e[prefix+"Unbox"](s))===start &&
                              rawBits(e[prefix+"Unbox"](t))===end,"open endpoint unboxing");
                    } else {
                        const s=e.probeEndpoint(r,0n), t=e.probeEndpoint(r,1n);
                        check(s!==nullWord && t!==nullWord,"closed endpoints must be boxed");
                        check(rawBits(e[prefix+"Unbox"](s))===start &&
                              rawBits(e[prefix+"Unbox"](t))===end,"endpoint unboxing");
                        for (const code of [nullWord,-1n,openStart,openEnd,4n,(1n<<63n)-1n]) {
                            check(rawBits(e[prefix+"Unbox"](e.probeEndpoint(r,code)))===end,"closed legacy nonzero endpoint");
                        }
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
            for (const code of [0n,1n,openStart,openEnd,4n]) {
                check(e.probeEndpoint(value,code)===nullWord,"non-runtime endpoint must defer");
            }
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

extension WasmCodegenTests {
    @Test
    func wasmRangeBoxHelpersPreserveNominalTypes() {
        let families = [
            ("IntRange", ["__kk_op_rangeTo", "__kk_op_rangeUntil"]),
            ("LongRange", ["__kk_long_rangeTo", "__kk_long_rangeUntil"]),
            ("CharRange", ["__kk_char_rangeTo", "__kk_char_rangeUntil"]),
            ("UIntRange", ["__kk_uint_rangeTo", "__kk_uint_rangeUntil"]),
            ("ULongRange", ["__kk_ulong_rangeTo", "__kk_op_ulong_rangeUntil"]),
            ("IntProgression", ["__kk_op_downTo", "__kk_op_step", "__kk_int_progression_fromClosedRange"]),
            ("LongProgression", ["__kk_long_progression_fromClosedRange"]),
            ("CharProgression", ["__kk_char_range_step", "__kk_char_progression_fromClosedRange"]),
            ("UIntProgression", ["__kk_uint_downTo", "__kk_uint_step", "__kk_uint_progression_fromClosedRange"]),
            ("ULongProgression", ["__kk_ulong_downTo", "__kk_ulong_step", "__kk_ulong_progression_fromClosedRange"]),
        ]
        for (type, helpers) in families {
            for helper in helpers {
                #expect(wasmRangeBoxNominalNameWithLean(helper) == "kotlin.ranges.\(type)")
            }
        }
        for helper in ["", "__kk_uint_range_step", "__kk_ulong_range_step", "__kk_ulong_rangeUntil", "__kk_uint_rangeTo_", "範囲😀", "__kk_uint_rangeTo\0"] {
            #expect(wasmRangeBoxNominalNameWithLean(helper) == "kotlin.ranges.IntProgression")
        }
    }

    @Test
    func wasmRangeBoxesPassRuntimeIsChecksUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []

        func literal(_ value: Int64) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.constValue(result: result, value: .intLiteral(value)))
            return result
        }

        func call(_ helper: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(helper), arguments: arguments, result: result, canThrow: false))
            return result
        }

        let one = literal(1)
        let three = literal(3)
        let charA = literal(97)
        let charC = literal(99)
        let boxes = [
            (call("__kk_op_rangeTo", [one, three]), "IntRange", "CharRange"),
            (call("__kk_long_rangeUntil", [one, three]), "LongRange", "IntRange"),
            (call("__kk_char_rangeTo", [charA, charC]), "CharRange", "IntRange"),
            (call("__kk_uint_rangeUntil", [one, three]), "UIntRange", "ULongRange"),
            (call("__kk_op_ulong_rangeUntil", [one, three]), "ULongRange", "UIntRange"),
            (call("__kk_op_downTo", [three, one]), "IntProgression", "IntRange"),
            (call("__kk_long_progression_fromClosedRange", [one, three, one]), "LongProgression", "IntProgression"),
            (call("__kk_char_progression_fromClosedRange", [charA, charC, one]), "CharProgression", "CharRange"),
            (call("__kk_uint_downTo", [three, one]), "UIntProgression", "UIntRange"),
            (call("__kk_ulong_progression_fromClosedRange", [literal(0), one, three, one]), "ULongProgression", "ULongRange"),
        ]

        let intRange = boxes[0].0
        let same = call("__kk_op_rangeTo", [one, three])
        let different = call("__kk_op_rangeTo", [one, literal(4)])
        let empty = call("__kk_op_rangeTo", [three, one])
        let otherEmpty = call("__kk_op_rangeUntil", [literal(0), literal(Int64(Int32.min))])
        let large = call("__kk_op_rangeTo", [literal(Int64(Int32.max) - 1), literal(Int64(Int32.max))])
        let intProgression = call("__kk_int_progression_fromClosedRange", [one, three, one])
        var nextCheckLabel: Int32 = 100
        func requireRaw(_ value: KIRExprID, expected: Int64) {
            let expectedValue = literal(expected)
            body.append(.jumpIfEqual(lhs: value, rhs: expectedValue, target: nextCheckLabel))
            body.append(.returnUnit)
            body.append(.label(nextCheckLabel))
            nextCheckLabel += 1
        }
        for (lhs, rhs, expected) in [
            (intRange, intRange, Int64(1)), (intRange, same, 1), (intRange, different, 0),
            (empty, otherEmpty, 1), (empty, intRange, 0),
            (intRange, intProgression, 0), (intRange, boxes[1].0, 0),
        ] {
            let matches = call("kk_any_member_equals", [lhs, rhs])
            let structural = call("kk_structural_eq", [lhs, rhs])
            requireRaw(matches, expected: expected)
            requireRaw(structural, expected: expected)
        }
        for (range, expected) in [(intRange, Int64(34)), (same, 34), (empty, -1), (otherEmpty, -1), (large, -63)] {
            requireRaw(call("kk_any_member_hashCode", [range]), expected: expected)
        }

        for (box, expectedType, differentType) in boxes {
            for type in [expectedType, differentType] {
                let typeID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.\(type)")
                let token = RuntimeTypeCheckToken.encode(base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: typeID)
                let matches = call("kk_op_is", [box, literal(token)])
                let text = call("kk_any_to_string", [matches, one])
                body.append(println(interner.intern("__kk_println_raw"), text))
            }
        }
        // Raw unsigned endpoints crossing the signed bit boundary must use
        // unsigned comparison in the shared emptiness bridge, without iterating.
        let zero = literal(0)
        let high = literal(Int64.min)
        let belowHigh = literal(Int64.max)
        let allOnes = literal(-1)
        let emptinessCases = [
            call("__kk_ulong_rangeTo", [zero, allOnes]),
            call("__kk_ulong_rangeTo", [allOnes, zero]),
            call("__kk_ulong_rangeTo", [belowHigh, high]),
            call("__kk_ulong_rangeTo", [high, belowHigh]),
            call("__kk_ulong_downTo", [high, belowHigh]),
            call("__kk_ulong_downTo", [belowHigh, high]),
            call("__kk_ulong_rangeTo", [high, high]),
            call("__kk_long_rangeTo", [high, belowHigh]),
            call("__kk_long_rangeTo", [belowHigh, high]),
        ]
        for box in emptinessCases {
            let empty = call("__kk_range_isEmpty", [box])
            let text = call("kk_any_to_string", [empty, one])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try #require(try runUnderNode(emit(module, entry: mainSymbol)))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == String(repeating: "1\n0\n", count: boxes.count)
            + "0\n1\n0\n1\n0\n1\n0\n0\n1\n")
    }
}

extension WasmCodegenTests {
    @Test
    func unsignedRangeIntrinsicSelection() {
        let uintReceivers: [WasmUnsignedRangeReceiver] = [
            .uint, .ubyte, .ushort,
            .nominal(["kotlin", "ranges", "UIntRange"]),
            .nominal(["kotlin", "ranges", "UIntProgression"]),
            .nominal(["kotlin", "ranges", "UIntProgression", "Companion"]),
        ]
        let ulongReceivers: [WasmUnsignedRangeReceiver] = [
            .ulong,
            .nominal(["kotlin", "ranges", "ULongRange"]),
            .nominal(["kotlin", "ranges", "ULongProgression"]),
            .nominal(["kotlin", "ranges", "ULongProgression", "Companion"]),
        ]
        let unsupportedReceivers: [WasmUnsignedRangeReceiver] = [
            .nominal(["custom", "ranges", "UIntRange"]),
            .nominal(["kotlin.ranges", "ULongProgression", "Companion"]),
            .nominal(["kotlin", "ranges", "UIntRange", "Companion"]),
            .nominal(["kotlin", "ranges", "IntRange"]),
        ]
        let members = [
            ("iterator", 1, "__kk_uint_range_iterator", "__kk_ulong_range_iterator"),
            ("step", 1, "__kk_uint_range_step", "__kk_ulong_range_step"),
            ("step", 2, "__kk_uint_step", "__kk_ulong_step"),
            ("rangeTo", 2, "__kk_uint_rangeTo", "__kk_ulong_rangeTo"),
            ("until", 2, "__kk_uint_rangeUntil", "__kk_op_ulong_rangeUntil"),
            ("rangeUntil", 2, "__kk_uint_rangeUntil", "__kk_op_ulong_rangeUntil"),
            ("downTo", 2, "__kk_uint_downTo", "__kk_ulong_downTo"),
            ("fromClosedRange", 4, "__kk_uint_progression_fromClosedRange", "__kk_ulong_progression_fromClosedRange"),
        ]
        for (member, arity, uintHelper, ulongHelper) in members {
            for receiver in uintReceivers {
                #expect(selectWasmUnsignedRangeIntrinsicWithLean(
                    receiver: receiver, member: member, argumentCount: arity
                ) == uintHelper)
            }
            for receiver in ulongReceivers {
                #expect(selectWasmUnsignedRangeIntrinsicWithLean(
                    receiver: receiver, member: member, argumentCount: arity
                ) == ulongHelper)
            }
            for receiver in unsupportedReceivers {
                #expect(selectWasmUnsignedRangeIntrinsicWithLean(
                    receiver: receiver, member: member, argumentCount: arity
                ) == nil)
            }
        }
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .uint, member: "step", argumentCount: 3) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .ulong, member: "fromClosedRange", argumentCount: 3) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .uint, member: "contains", argumentCount: 2) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .uint, member: "step", argumentCount: -1) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .uint, member: "step\0", argumentCount: 1) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .ulong, member: "範囲😀", argumentCount: 1) == nil)
    }

    @Test
    func unsignedRangeIntrinsicEmitsAndRunsULongRangeUntil() throws {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let member = interner.intern("rangeUntil")
        let rangeUntil = symbols.define(
            kind: .function, name: member,
            fqName: ["kotlin", "ranges", "rangeUntil"].map(interner.intern),
            declSite: nil, visibility: .public
        )
        symbols.setFunctionSignature(
            FunctionSignature(receiverType: types.ulongType, parameterTypes: [types.ulongType], returnType: types.anyType),
            for: rangeUntil
        )
        let main = symbols.define(
            kind: .function, name: interner.intern("main"), fqName: [interner.intern("main")],
            declSite: nil, visibility: .public
        )
        let arena = KIRArena()
        let start = arena.appendExpr(.unit)
        let end = arena.appendExpr(.unit)
        let range = arena.appendExpr(.unit)
        let last = arena.appendExpr(.unit)
        let primitiveFlag = arena.appendExpr(.unit)
        let text = arena.appendExpr(.unit)
        var body: [KIRInstruction] = [
            .constValue(result: start, value: .ulongLiteral(10)),
            .constValue(result: end, value: .ulongLiteral(13)),
            .call(symbol: rangeUntil, callee: member, arguments: [start, end], result: range, canThrow: false, thrownResult: nil),
            .call(callee: interner.intern("__kk_range_last"), arguments: [range], result: last, canThrow: false),
            .constValue(result: primitiveFlag, value: .intLiteral(1)),
            .call(callee: interner.intern("kk_any_to_string"), arguments: [last, primitiveFlag], result: text, canThrow: false),
            println(interner.intern("__kk_println_raw"), text),
        ]

        func literal(_ value: Int64) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.constValue(result: result, value: .intLiteral(value)))
            return result
        }
        func call(_ name: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
            return result
        }
        let zero = literal(0), max = literal(-1)
        let below = literal(Int64.max - 1), above = literal(Int64.min + 2)
        let inside = literal(Int64.min), odd = literal(Int64.min + 1)
        let rangeCrossing = call("__kk_ulong_rangeTo", [below, above])
        let emptyRange = call("__kk_ulong_rangeTo", [max, zero])
        let up = call("__kk_ulong_progression_fromClosedRange", [zero, below, above, literal(2)])
        let down = call("__kk_ulong_progression_fromClosedRange", [zero, above, below, literal(-2)])
        let signed = call("__kk_long_rangeTo", [literal(-2), literal(2)])
        for (carrier, value) in [
            (rangeCrossing, inside), (rangeCrossing, max), (emptyRange, zero),
            (up, inside), (up, odd), (down, inside), (down, odd),
            (signed, literal(-1)), (signed, literal(3)),
        ] {
            let contains = call("__kk_range_contains", [carrier, value])
            let rendered = call("kk_any_to_string", [contains, primitiveFlag])
            body.append(println(interner.intern("__kk_println_raw"), rendered))
        }
        body.append(.returnUnit)
        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let result = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: types,
            entrySymbol: main, target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(result.bytes.starts(with: [0x00, 0x61, 0x73, 0x6D]))
        if let run = try runUnderNode(result.bytes) {
            #expect(run.status == 0)
            #expect(run.stdout == "12\n1\n0\n0\n1\n0\n1\n0\n1\n0\n")
        }
    }
}
