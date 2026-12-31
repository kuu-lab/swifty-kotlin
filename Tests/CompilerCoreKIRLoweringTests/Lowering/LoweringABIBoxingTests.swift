#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringABIAndPropertyRegressionTests {
    @Test(arguments: [
        ("arenaLiteral", true), ("fallback", true), ("same", true),
        ("different", false), ("differentBefore", false), ("nonInt", false),
        ("copy", false), ("copyBefore", false), ("call", false), ("virtual", false),
    ], [false, true])
    func flowEmitTagDemandPreservesWholeBodyWriteConflicts(modeAndExpected: (String, Bool), linked: Bool) throws {
        let (mode, expected) = modeAndExpected
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        let flow = arena.appendTemporary(type: types.anyType)
        let value = arena.appendExpr(.intLiteral(37), type: types.intType)
        let tag = mode == "arenaLiteral" ? arena.appendExpr(.intLiteral(0), type: types.intType)
            : arena.appendTemporary(type: types.intType)
        let bridge = interner.intern(linked ? "selectedEmit" : "kk_flow_emit")
        let bridgeSymbol: SymbolID? = if linked {
            symbols.define(kind: .function, name: bridge, fqName: [bridge], declSite: nil, visibility: .public)
        } else { nil }
        if let bridgeSymbol { symbols.setExternalLinkName("kk_flow_emit", for: bridgeSymbol) }
        let unrelated = interner.intern("ordinaryThreeArgumentCall")
        let firstWrite = KIRInstruction.constValue(result: tag, value: .intLiteral(0))
        let same = KIRInstruction.constValue(result: tag, value: .intLiteral(0))
        let different = KIRInstruction.constValue(result: tag, value: .intLiteral(1))
        let call = KIRInstruction.call(symbol: bridgeSymbol, callee: bridge, arguments: [flow, value, tag], result: nil, canThrow: false)
        let writes: [KIRInstruction] = switch mode {
        case "arenaLiteral", "fallback": []
        case "same": [same]
        case "different", "differentBefore": [different]
        case "nonInt": [.constValue(result: tag, value: .boolLiteral(true))]
        case "copy", "copyBefore": [.copy(from: value, to: tag)]
        case "call": [.call(callee: unrelated, arguments: [], result: tag, canThrow: false)]
        case "virtual": [.virtualCall(callee: unrelated, receiver: flow, arguments: [], result: tag, canThrow: false, dispatch: .vtable(slot: 0))]
        default: fatalError(mode)
        }
        let ordinaryCall = KIRInstruction.call(callee: unrelated, arguments: [flow, value, tag], result: nil, canThrow: false)
        let literals = mode == "arenaLiteral" ? [] : [firstWrite]
        let body = [ordinaryCall, call] + (mode.hasSuffix("Before") ? writes + literals : literals + writes) + [call, .returnUnit]
        let caller = arena.appendDecl(.function(KIRFunction(symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"), params: [],
            returnType: types.unitType, body: body, isSuspend: false, isInline: false)))
        let module = KIRModule(files: [], arena: arena)
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let final = try #require(arena.decl(caller)?.function?.body)
        let calls = final.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, args, _, _, _, _, _) = instruction, callee == bridge else {return nil}
            return args
        }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { ($0[1] != value) == expected })
        let ordinary = try #require(loweringCalls(in: final).first { $0.callee == unrelated && $0.arguments.count == 3 })
        #expect(ordinary.arguments == [flow, value, tag])
    }

    @Test
    func testABILoweringBoxesAllPrimitiveTypesForAnyParameter() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let anyNullableType = types.make(.any(.nullable))

        // Define primitives and their expected static boxing callees.
        // .long/.ulong/.double resolve to the "_nonnull" callee variant here
        // because the source TypeKind's nullability is provably `.nonNull`:
        // see BoxingCalleeTable's nonNullOnlyBoxCalleeOverridesByPrimitive.
        let primitives: [(PrimitiveType, KIRExprKind)] = [
            (.byte, .intLiteral(-1)),
            (.short, .intLiteral(240)),
            (.int, .intLiteral(1)),
            (.byte, .intLiteral(1)),
            (.short, .intLiteral(1)),
            (.uint, .uintLiteral(1)),
            (.ubyte, .uintLiteral(1)),
            (.ushort, .uintLiteral(1)),
            (.boolean, .boolLiteral(true)),
            (.long, .longLiteral(1)),
            (.ulong, .ulongLiteral(1)),
            (.float, .floatLiteral(1)),
            (.double, .doubleLiteral(1)),
            (.char, .charLiteral(65)),
        ]

        for (index, (primitive, exprKind)) in primitives.enumerated() {
            let testArena = KIRArena()
            let primType = types.make(.primitive(primitive, .nonNull))

            let callerSym = SymbolID(rawValue: Int32(4000 + index * 10))
            let targetSym = SymbolID(rawValue: Int32(4001 + index * 10))
            let targetParamSym = SymbolID(rawValue: Int32(4002 + index * 10))
            let targetName = interner.intern("accept_\(primitive.rawValue)")

            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [anyNullableType], returnType: types.unitType, valueParameterSymbols: [targetParamSym]),
                for: targetSym
            )

            let argExpr = testArena.appendExpr(exprKind, type: primType)
            let resultExpr = testArena.appendExpr(.temporary(1), type: types.unitType)

            let callerFn = KIRFunction(
                symbol: callerSym,
                name: interner.intern("main"),
                params: [],
                returnType: types.unitType,
                body: [
                    .call(symbol: targetSym, callee: targetName, arguments: [argExpr], result: resultExpr, canThrow: false),
                    .returnUnit,
                ],
                isSuspend: false,
                isInline: false
            )
            let targetFn = KIRFunction(
                symbol: targetSym,
                name: targetName,
                params: [KIRParameter(symbol: targetParamSym, type: anyNullableType)],
                returnType: types.unitType,
                body: [.returnUnit],
                isSuspend: false,
                isInline: false
            )

            let callerID = testArena.appendDecl(.function(callerFn))
            _ = testArena.appendDecl(.function(targetFn))
            let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: testArena)

            let sema = makeSemaModule(symbols: symbols, types: types).ctx
            try runLowering(module: module, interner: interner, moduleName: "ABIBoxAll_\(index)", sema: sema)

            let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
            let abi = try loweringBoxingABI(.box, for: primitive, nonNull: true, staticPrimitive: true)
            let boxing = try requireLoweringRuntimeCall(abi, in: lowered.body, interner: interner)
            #expect(boxing.arguments == [argExpr])
            let boxed = try #require(boxing.result)
            let targetCall = try #require(loweringCalls(in: lowered.body).first { $0.symbol == targetSym })
            #expect(targetCall.arguments == [boxed])
            #expect(boxed != argExpr)
        }
    }

    @Test
    func testABILoweringPreservesRawEnumCopyAndPrimitiveReturn() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let name = interner.intern("OrdinalOwner")
        let owner = symbols.define(kind: .enumClass, name: name, fqName: [name],
                                   declSite: nil, visibility: .public, flags: [])
        let enumType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let paramSymbol = SymbolID(rawValue: 3750)
        let source = arena.appendExpr(.symbolRef(paramSymbol), type: enumType)
        let target = arena.appendTemporary(type: enumType)
        let returned = arena.appendExpr(.intLiteral(7), type: types.intType)
        let original: [KIRInstruction] = [
            .copy(from: source, to: target),
            .returnValue(returned),
        ]
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 3751), name: interner.intern("keepRaw"),
            params: [KIRParameter(symbol: paramSymbol, type: enumType)],
            returnType: types.intType, body: original,
            isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx

        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let body = try findKIRFunctionBody(named: "keepRaw", in: module, interner: interner)
        #expect(body == original)
    }

    @Test
    func testABILoweringBoxesCopyFromNonNullIntToNullableIntSlot() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let intType = types.make(.primitive(.int, .nonNull))
        let nullableIntType = types.make(.primitive(.int, .nullable))

        let fnSym = SymbolID(rawValue: 3800)
        let fromExpr = arena.appendExpr(.intLiteral(5), type: intType)
        let toExpr = arena.appendExpr(.temporary(1), type: nullableIntType)

        let function = KIRFunction(
            symbol: fnSym,
            name: interner.intern("copyNullableBox"),
            params: [],
            returnType: types.unitType,
            body: [
                .copy(from: fromExpr, to: toExpr),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )

        let fnID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [fnID])], arena: arena)

        let sema = makeSemaModule(types: types).ctx
        try runLowering(module: module, interner: interner, moduleName: "ABICopyNullableBox", sema: sema)

        let lowered = try findKIRFunction(named: "copyNullableBox", in: module, interner: interner)
        let abi = try loweringBoxingABI(.box, for: .int, nonNull: true, staticPrimitive: true)
        let boxing = try requireLoweringRuntimeCall(abi, in: lowered.body, interner: interner)
        #expect(boxing.arguments == [fromExpr])
        #expect(boxing.result == toExpr)
    }

    @Test
    func testABILoweringKeepsNarrowedIntAssignmentsRaw() throws {
        let source = """
        fun checksum(value: Int): Int {
            var result = value
            result += 2991
            result++
            return result
        }
        fun nullableResult(value: Int): Int? {
            var result: Int? = null
            result = value + 1
            return result
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "NarrowedIntCopy", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "checksum", in: module, interner: ctx.interner)
        let narrowCallee = try loweringCompilerCallee("int_narrow", interner: ctx.interner)
        let unboxCallee = ctx.interner.intern(try loweringBoxingABI(.unbox, for: .int, staticPrimitive: true).name)
        let narrowedResults = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                  callee == narrowCallee else { return nil }
            return result
        })
        #expect(narrowedResults.count >= 2)
        for instruction in body {
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == unboxCallee else { continue }
            // A raw integer can coincide with a live box address on Linux.
            #expect(arguments.allSatisfy { !narrowedResults.contains($0) },
                    "Narrowed arithmetic results must remain raw when assigned to Int locals")
        }

        let nullableBody = try findKIRFunctionBody(named: "nullableResult", in: module, interner: ctx.interner)
        let boxingABI = try loweringBoxingABI(.box, for: .int, nonNull: true, staticPrimitive: true)
        let boxingCalls = try requireLoweringRuntimeCalls(boxingABI, in: nullableBody, interner: ctx.interner)
        #expect(boxingCalls.allSatisfy { $0.result != nil },
                "Assignments to nullable Int locals must still box their arithmetic result")
    }

}

extension LoweringABIAndPropertyRegressionTests {
    @Test
    func testGenericObjectFieldGetUnboxesErasedDoubleBeforeComparison() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let fieldGet = interner.intern("kk_array_get_inbounds")
        let compare = interner.intern("kk_op_deq")
        let receiver = arena.appendTemporary(type: types.anyType)
        let offset = arena.appendExpr(.intLiteral(2), type: types.intType)
        let fieldValue = arena.appendTemporary(type: types.doubleType)
        let literal = arena.appendExpr(.doubleLiteral(2.0), type: types.doubleType)
        let comparison = arena.appendTemporary(type: types.booleanType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7190), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                .call(callee: fieldGet, arguments: [receiver, offset],
                      result: fieldValue, canThrow: false),
                .call(callee: compare, arguments: [fieldValue, literal],
                      result: comparison, canThrow: false),
                .returnUnit,
            ], isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let sema = makeSemaModule(types: types).ctx

        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let body = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        guard case let .call(_, actualGet, getArguments, boxedValue, _, _, _, _) = body[0],
              let boxedValue,
              case let .call(_, unbox, unboxArguments, unboxedValue, _, _, _, _) = body[1],
              case let .call(_, actualCompare, compareArguments, _, _, _, _, _) = body[2]
        else {
            Issue.record("Expected object field get, unbox, and comparison calls")
            return
        }
        #expect(actualGet == fieldGet)
        #expect(getArguments == [receiver, offset])
        #expect(boxedValue != fieldValue)
        #expect(unbox == interner.intern(try loweringBoxingABI(.unbox, for: .double, nonNull: true, staticPrimitive: true).name))
        #expect(unboxArguments == [boxedValue])
        #expect(unboxedValue == fieldValue)
        #expect(actualCompare == compare)
        #expect(compareArguments == [fieldValue, literal])
    }

    @Test(arguments: [
        PrimitiveType.byte, .short, .ubyte, .ushort, .int, .long, .uint, .ulong,
        .float, .double, .char, .boolean,
    ], [false, true])
    func testListGetUnboxesPrimitiveBeforeExtensionCall(primitive: PrimitiveType, hasSymbol: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let elementType = types.make(.primitive(primitive, .nonNull))
        let getCallee = interner.intern(try loweringRuntimeABI("list_get").name)
        let consumeCallee = interner.intern("consumeElement")
        let getSymbol = SymbolID(rawValue: 7201)
        if hasSymbol {
            // Indexed access can retain a specialized signature, even though
            // the runtime bridge still returns an erased, boxed element.
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [types.anyType, types.intType], returnType: elementType),
                for: getSymbol
            )
        }
        let list = arena.appendTemporary(type: types.anyType)
        let index = arena.appendExpr(.intLiteral(0), type: types.intType)
        let element = arena.appendTemporary(type: elementType)
        let thrown = arena.appendTemporary(type: types.nullableAnyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7200), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                .call(symbol: hasSymbol ? getSymbol : nil, callee: getCallee,
                      arguments: [list, index], result: element, canThrow: true, thrownResult: thrown),
                .jumpIfNotNull(value: thrown, target: 1),
                .call(callee: consumeCallee, arguments: [element],
                      result: nil, canThrow: false),
                .label(1),
                .returnUnit,
            ], isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let body = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        guard case let .call(_, actualGetCallee, getArgs, boxed, _, getThrown, _, _) = body[0],
              let boxed,
              case let .jumpIfNotNull(checkedThrown, _) = body[1],
              case let .call(_, unboxCallee, unboxArgs, unboxed, _, _, _, _) = body[2],
              case let .call(_, actualConsumeCallee, consumeArgs, _, _, _, _, _) = body[3]
        else {
            Issue.record("Expected get, exception check, unbox, then extension call")
            return
        }
        #expect(actualGetCallee == getCallee)
        #expect(getArgs == [list, index])
        #expect(boxed != element)
        #expect(getThrown == thrown && checkedThrown == thrown)
        let expectedUnbox = try loweringBoxingABI(.unbox, for: primitive, nonNull: true, staticPrimitive: true)
        #expect(unboxCallee == interner.intern(expectedUnbox.name))
        #expect(unboxArgs == [boxed])
        #expect(unboxed == element)
        #expect(actualConsumeCallee == consumeCallee)
        #expect(consumeArgs == [element])
        #expect(arena.exprType(element) == elementType)
    }

    @Test
    func testListGetPreservesNullableAndReferenceElements() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let getCallee = interner.intern(try loweringRuntimeABI("list_get").name)
        let list = arena.appendTemporary(type: types.anyType)
        let index = arena.appendExpr(.intLiteral(0), type: types.intType)
        let results = [types.makeNullable(types.shortType), types.nullableAnyType, types.stringType].map {
            arena.appendTemporary(type: $0)
        }
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7210), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: results.map { result in
                .call(callee: getCallee, arguments: [list, index],
                      result: result, canThrow: true)
            } + [.returnUnit], isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let sema = makeSemaModule(types: types).ctx
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let body = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        let calls = loweringCalls(in: body)
        #expect(calls.map(\.callee) == Array(repeating: getCallee, count: results.count))
        #expect(calls.map(\.result) == results.map { Optional($0) })
        #expect(calls.allSatisfy { $0.arguments == [list, index] && $0.canThrow })
    }
}

extension LoweringABIAndPropertyRegressionTests {
    // MARK: - Raw Boolean Return Callees

    @Test
    func testABILoweringSkipsUnboxForRawBooleanReturnCallee() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let boolType = types.make(.primitive(.boolean, .nonNull))

        let callerSym = SymbolID(rawValue: 7100)
        let targetSym = SymbolID(rawValue: 7101)

        let rawBooleanABI = try loweringRuntimeABI("set_contains")
        #expect(rawBooleanABI.returnsRawBoolean)
        let targetName = interner.intern(rawBooleanABI.name)

        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: boolType),
            for: targetSym
        )

        let resultExpr = arena.appendExpr(.temporary(0), type: boolType)

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(symbol: targetSym, callee: targetName, arguments: [], result: resultExpr, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let targetFn = KIRFunction(
            symbol: targetSym,
            name: targetName,
            params: [],
            returnType: boolType,
            // .returnUnit is intentional – this is a stub for testing caller-side
            // ABI instrumentation (box/unbox insertion); callee body is not under test.
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(targetFn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)

        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try runLowering(module: module, interner: interner, moduleName: "ABIRawBool", sema: sema)

        let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
        let calls = loweringCalls(in: lowered.body)
        #expect(calls.count == 1, "A raw Boolean result must not insert any unboxing call")
        #expect(calls.first?.symbol == targetSym)
        #expect(calls.first?.callee == targetName)
        #expect(calls.first?.result == resultExpr)
    }

    @Test
    func testABILoweringUnboxesBooleanReturnForNonSpecCallee() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let boolType = types.make(.primitive(.boolean, .nonNull))

        let callerSym = SymbolID(rawValue: 7200)
        let targetSym = SymbolID(rawValue: 7201)

        let targetName = interner.intern("acceptAndReturnBool")

        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: boolType),
            for: targetSym
        )

        let resultExpr = arena.appendExpr(.temporary(0), type: boolType)

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(symbol: targetSym, callee: targetName, arguments: [], result: resultExpr, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let targetFn = KIRFunction(
            symbol: targetSym,
            name: targetName,
            params: [],
            returnType: boolType,
            // .returnUnit is intentional – this is a stub for testing caller-side
            // ABI instrumentation (box/unbox insertion); callee body is not under test.
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(targetFn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)

        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try runLowering(module: module, interner: interner, moduleName: "ABIBoxedBool", sema: sema)

        let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
        let abi = try loweringBoxingABI(.unbox, for: .boolean, nonNull: true, staticPrimitive: true)
        let unboxing = try requireLoweringRuntimeCall(abi, in: lowered.body, interner: interner)
        let targetCall = try #require(loweringCalls(in: lowered.body).first { $0.symbol == targetSym })
        let boxed = try #require(targetCall.result)
        #expect(unboxing.arguments == [boxed])
        #expect(unboxing.result == resultExpr)
        #expect(boxed != resultExpr)
    }
}
#endif
