@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BoxingCalleeTableTests {
    private let primitives: [PrimitiveType] = [
        .int, .byte, .short, .uint, .ubyte, .ushort,
        .long, .ulong, .boolean, .float, .double, .char,
    ]

    @Test
    func testPrimitiveNameLookupUsesRuntimeTable() throws {
        for primitive in primitives {
            let box = try loweringBoxingABI(.box, for: primitive)
            let unbox = try loweringBoxingABI(.unbox, for: primitive)
            #expect(BoxingCalleeTable.boxCalleeName(for: primitive) == box.name)
            #expect(BoxingCalleeTable.unboxCalleeName(for: primitive) == unbox.name)
            for abi in [box, unbox] {
                #expect(abi.parameters.count == 1 && abi.parameters.first?.type == .intptr)
                #expect(abi.returnType == .intptr)
                #expect(!abi.isThrowing)
            }
        }
    }

    @Test
    func testInternedTypeLookupUsesSharedTable() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let table = BoxingCalleeTable(interner: interner)

        for primitive in primitives {
            let type = types.make(.primitive(primitive, .nonNull))
            let box = try loweringBoxingABI(.box, for: primitive, nonNull: true)
            let unbox = try loweringBoxingABI(.unbox, for: primitive, nonNull: true)
            #expect(table.boxCallee(for: type, types: types, requireNonNull: true) == interner.intern(box.name))
            #expect(table.unboxCallee(for: type, types: types, requireNonNull: true) == interner.intern(unbox.name))
        }

        // Nullable Long/ULong/Double must keep the null-aware box variant:
        // their raw bits can collide with the runtime null sentinel.
        for primitive in [PrimitiveType.long, .ulong, .double] {
            let nullableType = types.make(.primitive(primitive, .nullable))
            let box = try loweringBoxingABI(.box, for: primitive)
            #expect(table.boxCallee(for: nullableType, types: types, requireNonNull: false) == interner.intern(box.name))
        }

        let nullableInt = types.make(.primitive(.int, .nullable))
        #expect(table.boxCallee(for: nullableInt, types: types, requireNonNull: true) == nil)
        #expect(table.unboxCallee(for: nullableInt, types: types, requireNonNull: true) == nil)

        let stringType = types.make(.stringStruct(.nonNull))
        let stringBox = try loweringRuntimeABI("string_from_flat")
        let stringUnbox = try loweringRuntimeABI("string_to_flat")
        #expect(table.boxCallee(for: stringType, types: types, requireNonNull: true) == interner.intern(stringBox.name))
        #expect(table.unboxCallee(for: stringType, types: types, requireNonNull: true) == interner.intern(stringUnbox.name))

        let nullableString = types.make(.stringStruct(.nullable))
        #expect(table.boxCallee(for: nullableString, types: types, requireNonNull: true) == nil)
        #expect(table.unboxCallee(for: nullableString, types: types, requireNonNull: true) == nil)
    }

    @Test
    func testStaticPrimitiveLookupUsesTaggedHandleABI() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let table = BoxingCalleeTable(interner: interner)

        for primitive in primitives {
            let type = types.make(.primitive(primitive, .nonNull))
            let box = try loweringBoxingABI(.box, for: primitive, nonNull: true, staticPrimitive: true)
            let unbox = try loweringBoxingABI(.unbox, for: primitive, nonNull: true, staticPrimitive: true)
            #expect(
                table.boxCallee(for: type, types: types, requireNonNull: true, preferStaticPrimitive: true)
                    == interner.intern(box.name)
            )
            #expect(
                table.unboxCallee(for: type, types: types, requireNonNull: true, preferStaticPrimitive: true)
                    == interner.intern(unbox.name)
            )
        }
    }

    @Test(arguments: [false, true])
    func testNullableDoubleUnboxingKeepsNullAwareCallee(preferStaticPrimitive: Bool) throws {
        let interner = StringInterner()
        let table = BoxingCalleeTable(interner: interner)
        let callee = table.unboxCallee(
            for: .primitive(.double, .nullable),
            requireNonNull: false,
            preferStaticPrimitive: preferStaticPrimitive
        )
        let abi = try loweringBoxingABI(.unbox, for: .double, staticPrimitive: preferStaticPrimitive)
        #expect(callee == interner.intern(abi.name))
    }
}

@Suite("Boxing decision planner")
struct BoxingDecisionPlannerTests {
    private func decide(
        _ category: Int, _ sourcePrimitive: Int,
        targetNonNullPrimitive: Bool = false, targetPrimitive: Int = 15,
        targetNullablePrimitive: Bool = false, stringStruct: Bool = false
    ) -> (unbox: Bool, boxForCopy: Bool) {
        LeanBoxingDecisionPlanner.decisions(
            sourceCategory: category, sourcePrimitive: sourcePrimitive,
            targetIsPrimitiveNonNull: targetNonNullPrimitive, targetPrimitive: targetPrimitive,
            targetIsPrimitiveNullable: targetNullablePrimitive, targetIsNonNullStringStruct: stringStruct
        )
    }

    @Test("Authoritative decisions match the fallback across the finite case space")
    func parityWithFallback() throws {
        let transport = try #require(LeanParser.wordTransport)
        var checked = 0
        for category in 0...5 {
            for sourcePrimitive in [2, 3, 4, 5, 15] {
                for targetNonNull in [false, true] {
                    for targetNullable in [false, true] {
                        for targetPrimitive in [2, 4, 15] {
                            for stringStruct in [false, true] {
                                let lean = decide(
                                    category, sourcePrimitive,
                                    targetNonNullPrimitive: targetNonNull, targetPrimitive: targetPrimitive,
                                    targetNullablePrimitive: targetNullable, stringStruct: stringStruct
                                )
                                let legacy = LeanBoxingDecisionPlanner.fallback(
                                    sourceCategory: category, sourcePrimitive: sourcePrimitive,
                                    targetIsPrimitiveNonNull: targetNonNull, targetPrimitive: targetPrimitive,
                                    targetIsPrimitiveNullable: targetNullable, targetIsNonNullStringStruct: stringStruct
                                )
                                let result = try transport.call(BoxingDecisionInput(
                                    sourceCategory: UInt64(category), sourcePrimitive: UInt64(sourcePrimitive),
                                    targetIsPrimitiveNonNull: targetNonNull, targetPrimitive: UInt64(targetPrimitive),
                                    targetIsPrimitiveNullable: targetNullable, targetIsNonNullStringStruct: stringStruct
                                ))
                                #expect((result.unbox, result.boxForCopy) == legacy)
                                #expect(lean == legacy, "cat \(category) sp \(sourcePrimitive) tnp \(targetNonNull) tp \(targetPrimitive) tnpl \(targetNullable) ss \(stringStruct)")
                                checked += 1
                            }
                        }
                    }
                }
            }
        }
        #expect(checked == 720)
    }

    @Test func batchMatchesIndividualDecisions() throws {
        let transport = try #require(LeanParser.wordTransport)
        let rows = [2, 4, 15].map { primitive in
            BoxingDecisionInput(sourceCategory: 4, sourcePrimitive: UInt64(primitive),
                                targetIsPrimitiveNonNull: true, targetPrimitive: UInt64(primitive),
                                targetIsPrimitiveNullable: false, targetIsNonNullStringStruct: false)
        }
        let expected = try rows.map { try transport.call($0) }
        #expect(try transport.call(rows) == expected)
        #expect(try transport.call([BoxingDecisionInput]()).isEmpty)
    }

    @Test("Sentinel exceptions: double/float skip non-null unboxing; int/long do not")
    func sentinelExceptions() {
        #expect(!decide(4, 5, targetNonNullPrimitive: true, targetPrimitive: 5).unbox)
        #expect(!decide(4, 4, targetNonNullPrimitive: true, targetPrimitive: 4).unbox)
        #expect(decide(4, 2, targetNonNullPrimitive: true, targetPrimitive: 2).unbox)
        #expect(decide(4, 3, targetNonNullPrimitive: true, targetPrimitive: 3).unbox)
    }

    @Test("Any unboxes to primitives and the String aggregate but not references")
    func anyExceptions() {
        #expect(decide(0, 15, targetNonNullPrimitive: true, targetPrimitive: 2).unbox)
        #expect(decide(0, 15, stringStruct: true).unbox)
        #expect(!decide(0, 15).unbox)
    }

    @Test("Boxing for copy fires only for non-null primitive into same nullable primitive")
    func boxingForCopyCases() {
        #expect(decide(4, 2, targetPrimitive: 2, targetNullablePrimitive: true).boxForCopy)
        #expect(!decide(3, 2, targetPrimitive: 2, targetNullablePrimitive: true).boxForCopy)
        #expect(!decide(4, 2, targetPrimitive: 3, targetNullablePrimitive: true).boxForCopy)
    }
}

private extension LeanBoxingDecisionPlanner {
    static func fallback(
        sourceCategory: Int,
        sourcePrimitive: Int,
        targetIsPrimitiveNonNull: Bool,
        targetPrimitive: Int,
        targetIsPrimitiveNullable: Bool,
        targetIsNonNullStringStruct: Bool
    ) -> (unbox: Bool, boxForCopy: Bool) {
        let unbox: Bool
        switch sourceCategory {
        case catAnyOrNullableAny:
            unbox = targetIsPrimitiveNonNull || targetIsNonNullStringStruct
        case catNonValueClassReference, catTypeParam:
            unbox = targetIsPrimitiveNonNull
        case catPrimitiveNullable:
            unbox = targetIsPrimitiveNonNull && targetPrimitive == sourcePrimitive
        case catPrimitiveNonNull:
            unbox = targetIsPrimitiveNonNull && targetPrimitive == sourcePrimitive
                && sourcePrimitive != 4 && sourcePrimitive != 5
        default:
            unbox = false
        }
        let boxForCopy = sourceCategory == catPrimitiveNonNull
            && targetIsPrimitiveNullable && targetPrimitive == sourcePrimitive
        return (unbox, boxForCopy)
    }
}

@Suite
struct ImplicitPrimitiveConversionTests {
    @Test
    func testImplicitCharCodeUsesTheSameBridgeAsExplicitReceiverReads() throws {
        let source = """
        fun Char.implicitCode(): Int = code
        fun Char.explicitCode(): Int = this.code
        operator fun Char.times(other: Int): Int = code * other
        val Char.codeProperty: Int get() = code
        fun Char.parameterCode(code: Int): Int = code
        fun Char.localCode(): Int { val code = 7; return code }
        class CodeOwner(val code: Int) {
            fun memberCode(): Int = code
        }
        """

        let ctx = try kirContext(from: source, emit: .kirDump)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let propertySymbol = try #require(ctx.symbol("codeProperty"))
        let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        let getter = try #require(findAllKIRFunctions(in: module).first { $0.symbol == getterSymbol })
        var functions = try ["implicitCode", "explicitCode", "times"].map {
            try findKIRFunction(named: $0, in: module, interner: ctx.interner)
        }
        functions.append(getter)

        for function in functions {
            let name = ctx.interner.resolve(function.name)
            let reads = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      callee == LoweringTestRuntime.callee("char_code", interner: ctx.interner)
                else { return nil }
                return arguments
            }
            #expect(reads.count == 1, "\(name) must unbox Char.code exactly once")
            let arguments = try #require(reads.first)
            #expect(arguments.count == 1)
            let receiver = try #require(arguments.first)
            #expect(module.arena.exprType(receiver) == sema.types.charType)
        }

        for name in ["parameterCode", "localCode", "memberCode"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(!body.contains {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return callee == LoweringTestRuntime.callee("char_code", interner: ctx.interner)
                }
                return false
            }, "\(name) must preserve the shadowing declaration")
        }
    }

    @Test
    func testSmallSignedIntegerToUShortCallsUseExistingRuntimeBridge() throws {
        let source = """
        fun byteExplicit(value: Byte): UShort = value.toUShort()
        fun shortExplicit(value: Short): UShort = value.toUShort()
        fun byteSafe(value: Byte?): UShort? = value?.toUShort()
        fun shortSafe(value: Short?): UShort? = value?.toUShort()
        fun intSafe(value: Int?): UShort? = value?.toUShort()
        fun Byte.byteImplicit(): UShort = toUShort()
        fun Short.shortImplicit(): UShort = toUShort()
        fun Byte.byteThis(): UShort = this.toUShort()
        fun Short.shortThis(): UShort = this.toUShort()
        """

        let ctx = try kirContext(from: source, emit: .kirDump)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        for name in [
            "byteExplicit", "shortExplicit", "byteSafe", "shortSafe",
            "byteImplicit", "shortImplicit", "byteThis", "shortThis",
            "intSafe",
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            #expect(calls.filter { $0 == LoweringTestRuntime.name("int_to_ushort") }.count == 1, "\(name): \(calls)")
            #expect(!calls.contains("toUShort"), "\(name) must not emit an unresolved conversion")
            if name.hasSuffix("Safe") {
                let guardIndex = try #require(body.firstIndex { if case .jumpIfNotNull = $0 { return true }; return false })
                let callIndex = try #require(body.firstIndex {
                    if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                        return callee == LoweringTestRuntime.callee("int_to_ushort", interner: ctx.interner)
                    }
                    return false
                })
                #expect(guardIndex < callIndex, "\(name) must guard the conversion")
                #expect(body.contains { if case .constValue(_, .null) = $0 { return true }; return false })
            }
        }
    }

    @Test
    func testImplicitSmallIntegerConversionsBindAndLowerToRealBridgesOrCopies() throws {
        let source = """
        fun Byte.byteInt(): Int = toInt()
        fun Byte.byteShort(): Short = toShort()
        fun Byte.byteUnsigned(): UInt = toUInt()
        fun Byte.byteFloat(): Float = toFloat()
        fun Short.shortInt(): Int = toInt()
        fun Short.shortByte(): Byte = toByte()
        fun Short.shortDouble(): Double = toDouble()
        fun Short.shortUByte(): UByte = toUByte()
        """
        let expectedLinks: [(function: String, link: String?)] = [
            ("byteInt", nil),
            ("byteShort", nil),
            ("byteUnsigned", LoweringTestRuntime.name("int_to_uint")),
            ("byteFloat", LoweringTestRuntime.name("int_to_float")),
            ("shortInt", nil),
            ("shortByte", LoweringTestRuntime.name("int_to_byte")),
            ("shortDouble", LoweringTestRuntime.name("int_to_double_bits")),
            ("shortUByte", LoweringTestRuntime.name("int_to_ubyte")),
        ]

        let ctx = try kirContext(from: source, emit: .kirDump)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        for entry in expectedLinks {
            let body = try findKIRFunctionBody(named: entry.function, in: module, interner: ctx.interner)
            let links = body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            #expect(!LoweringTestRuntime.operations(in: links).contains("primitive_identity"), "\(entry.function) must never call a missing ABI symbol")
            if let expected = entry.link {
                #expect(links.contains(expected), "\(entry.function) must use \(expected); got \(links)")
            } else {
                #expect(body.contains { if case .copy = $0 { return true }; return false }, "\(entry.function) must copy its receiver")
            }
        }
    }

    @Test
    func testImplicitPrimitiveIdentitiesNeverEmitRuntimeCalls() throws {
        let source = """
        fun Byte.idByte(): Byte = toByte()
        fun Short.idShort(): Short = toShort()
        fun Int.idInt(): Int = toInt()
        fun Long.idLong(): Long = toLong()
        fun Float.idFloat(): Float = toFloat()
        fun Double.idDouble(): Double = toDouble()
        fun Char.idChar(): Char = toChar()
        fun UByte.idUByte(): UByte = toUByte()
        fun UShort.idUShort(): UShort = toUShort()
        fun UInt.idUInt(): UInt = toUInt()
        fun ULong.idULong(): ULong = toULong()
        """

        let ctx = try kirContext(from: source, emit: .kirDump)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for name in [
            "idByte", "idShort", "idInt", "idLong", "idFloat", "idDouble",
            "idChar", "idUByte", "idUShort", "idUInt", "idULong",
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            #expect(calls.isEmpty, "\(name) must be an identity copy; calls: \(calls)")
            #expect(body.contains { if case .copy = $0 { return true }; return false }, "\(name) must copy its receiver")
        }
    }

    @Test
    func testImplicitConversionRejectsInvalidReceiverAndArguments() throws {
        for source in [
            "fun Boolean.invalid(): Int = toInt()",
            "fun Byte.invalidArity(): UInt = toUInt(1)",
        ] {
            let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)])
            #expect(ctx.diagnostics.hasError, "\(source) must remain invalid")
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(!errors.isEmpty, "\(source) must be rejected")
        }
    }
}

struct IntroducedAtVersionComparisonTests {
    @Test
    func equivalentSpellingsNumericLengthsAndQualifierRanksDriveWrapperSets() throws {
        let source = """
        @file:OptIn(ExperimentalVersionOverloading::class)

        fun sameRank(
            value: Int = 0,
            @IntroducedAt("1rc1") first: Int = 1,
            @IntroducedAt("1cr1") second: Int = 2,
        ): Int = value + first + second

        fun numericLengths(
            value: Int = 0,
            @IntroducedAt("0000000000000000000000000000000000000002") two: Int = 2,
            @IntroducedAt("10") ten: Int = 10,
        ): Int = value + two + ten

        fun unknownQualifier(
            value: Int = 0,
            @IntroducedAt("1zz") unknown: Int = 1,
            @IntroducedAt("1") release: Int = 2,
        ): Int = value + unknown + release

        fun releaseCandidate(
            value: Int = 0,
            @IntroducedAt("1rc1") rc: Int = 1,
            @IntroducedAt("1ga") release: Int = 2,
        ): Int = value + rc + release
        """
        let ctx = try loweringContext(from: source, moduleName: "IntroducedAtVersionComparison", emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)

        func syntheticParameterCounts(_ name: String) -> [Int] {
            module.arena.declarations.compactMap { declaration in
                guard case let .function(function) = declaration,
                      function.name == ctx.interner.intern(name),
                      let sema = ctx.sema,
                      sema.symbols.symbol(function.symbol)?.flags.contains(.synthetic) == true,
                      let signature = sema.symbols.functionSignature(for: function.symbol)
                else { return nil }
                return signature.parameterTypes.count
            }.sorted()
        }

        #expect(syntheticParameterCounts("sameRank") == [1])
        #expect(syntheticParameterCounts("numericLengths") == [1, 2])
        #expect(syntheticParameterCounts("unknownQualifier") == [1, 2])
        #expect(syntheticParameterCounts("releaseCandidate") == [1, 2])
    }
}
