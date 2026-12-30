@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConsolePrintRewriteTests {
    enum Resolution: Sendable {
        case unresolved
        case invalid
        case missing
        case resolved(name: String, qualifier: [String])
    }

    struct Call: Sendable {
        let resolution: Resolution
        let callee: String
        let argumentCount: Int
        let shouldRewrite: Bool
        let stringArgument: Bool

        init(_ resolution: Resolution, _ callee: String, _ argumentCount: Int, shouldRewrite: Bool, stringArgument: Bool = false) {
            self.resolution = resolution
            self.callee = callee
            self.argumentCount = argumentCount
            self.shouldRewrite = shouldRewrite
            self.stringArgument = stringArgument
        }
    }

    static let calls: [Call] = [
        Call(.resolved(name: "print", qualifier: ["kotlin", "io"]), "alias", 0, shouldRewrite: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "print", 0, shouldRewrite: true),
        Call(.resolved(name: "print", qualifier: ["kotlin", "io"]), "println", 1, shouldRewrite: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "alias", 1, shouldRewrite: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "println", 1, shouldRewrite: false, stringArgument: true),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io"]), "println", 2, shouldRewrite: false),
        Call(.resolved(name: "println", qualifier: ["kotlin", "io", "Printer"]), "println", 1, shouldRewrite: false),
        Call(.resolved(name: "println", qualifier: ["example", "io"]), "println", 0, shouldRewrite: false),
        Call(.resolved(name: "print", qualifier: ["kotlin", "example"]), "print", 1, shouldRewrite: false),
        Call(.resolved(name: "println", qualifier: []), "println", 1, shouldRewrite: false),
        Call(.resolved(name: "render", qualifier: ["kotlin", "io"]), "print", 1, shouldRewrite: false),
        Call(.missing, "println", 0, shouldRewrite: false),
        Call(.invalid, "print", 1, shouldRewrite: true),
        Call(.unresolved, "println", 0, shouldRewrite: true),
        Call(.unresolved, "println", 1, shouldRewrite: true),
        Call(.unresolved, "println", 256, shouldRewrite: false),
        Call(.unresolved, "render", 1, shouldRewrite: false),
    ]

    @Test(arguments: [false, true], [false, true])
    func objectPrintKeepsOutputAndBranchRelationships(nullable: Bool, isPrintln: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ownerName = ["demo", "Renderer"].map(interner.intern)
        let owner = symbols.define(
            kind: .object, name: ownerName[1], fqName: ownerName, declSite: nil, visibility: .public
        )
        let receiverType = types.make(.classType(ClassType(
            classSymbol: owner, nullability: nullable ? .nullable : .nonNull
        )))
        let toStringName = interner.intern("toString")
        let toStringSymbol = symbols.define(
            kind: .function, name: toStringName, fqName: ownerName + [toStringName],
            declSite: nil, visibility: .public
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: types.makeNonNullable(receiverType), parameterTypes: [], returnType: types.stringType
        ), for: toStringSymbol)
        let arena = KIRArena()
        let argument = arena.appendTemporary(type: receiverType)
        let result = arena.appendTemporary(type: types.unitType)
        let printRange = makeRange(start: 1, end: 5)
        let returnRange = makeRange(start: 6, end: 7)
        let function = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 101), name: interner.intern("probe"),
            params: [], returnType: types.unitType,
            body: [
                .call(callee: interner.intern(isPrintln ? "println" : "print"), arguments: [argument], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false, instructionLocations: [printRange, returnRange]
        )))
        let module = KIRModule(files: [], arena: arena)
        try ConsolePrintLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let lowered = try #require(arena.decl(function)?.function)

        let stringResults = lowered.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(symbol, _, _, result, _, _, _, _) = instruction,
                  symbol == toStringSymbol else { return nil }
            return result
        }
        #expect(stringResults.count == 1)
        let stringResult = try #require(stringResults.first)
        func literalResults(_ text: String) -> [KIRExprID] {
            lowered.body.compactMap { instruction -> KIRExprID? in
                guard case let .constValue(result, .stringLiteral(name)) = instruction,
                      name == interner.intern(text) else { return nil }
                return result
            }
        }
        let newlines = literalResults("\n")
        #expect(newlines.count == (isPrintln ? (nullable ? 2 : 1) : 0))
        let nullTexts = literalResults("null")
        #expect(nullTexts.count == (nullable ? 1 : 0))
        let labels = lowered.body.compactMap { instruction -> Int32? in
            guard case let .label(label) = instruction else { return nil }
            return label
        }
        #expect(labels.count == (nullable ? 2 : 0))
        #expect(labels.count == Set(labels).count)
        let values = [argument, result, stringResult] + newlines + nullTexts
        #expect(values.count == Set(values).count)
        #expect(arena.exprType(stringResult) == types.stringType)
        #expect((newlines + nullTexts).allSatisfy { arena.exprType($0) == types.stringType })
        let rawPrint = KIRRuntimeFunction.printRaw.name(in: interner)
        func raw(_ text: KIRExprID) -> KIRInstruction {
            .call(callee: rawPrint, arguments: [text], result: nil, canThrow: false)
        }
        func tail(_ text: KIRExprID, newline: KIRExprID?) -> [KIRInstruction] {
            var expected = [raw(text)]
            if let newline {
                expected += [.constValue(result: newline, value: .stringLiteral(interner.intern("\n"))), raw(newline)]
            }
            expected.append(.constValue(result: result, value: .unit))
            return expected
        }
        let nonNullBody: [KIRInstruction] = [
            .call(symbol: toStringSymbol, callee: toStringName, arguments: [argument], result: stringResult, canThrow: false),
        ] + tail(stringResult, newline: newlines.last)
        var expected = nonNullBody
        if nullable {
            let nullText = try #require(nullTexts.first)
            let nonNullLabel = try #require(labels.first)
            let endLabel = try #require(labels.last)
            expected = [
                .jumpIfNotNull(value: argument, target: nonNullLabel),
                .constValue(result: nullText, value: .stringLiteral(interner.intern("null"))),
            ] + tail(nullText, newline: newlines.first)
                + [.jump(endLabel), .label(nonNullLabel)] + nonNullBody + [.label(endLabel)]
        }
        expected.append(.returnValue(result))
        #expect(lowered.body == expected)
        let expectedLocations: [SourceRange?] = Array(repeating: printRange, count: expected.count - 1) + [returnRange]
        #expect(lowered.instructionLocations == expectedLocations)
    }

    @Test
    func multipleNullablePrintsAllocateAfterAllOriginalLabels() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ownerName = ["demo", "Renderer"].map(interner.intern)
        let owner = symbols.define(
            kind: .object, name: ownerName[1], fqName: ownerName, declSite: nil, visibility: .public
        )
        let receiverType = types.make(.classType(ClassType(classSymbol: owner, nullability: .nullable)))
        let toStringName = interner.intern("toString")
        let toString = symbols.define(
            kind: .function, name: toStringName, fqName: ownerName + [toStringName],
            declSite: nil, visibility: .public
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: types.makeNonNullable(receiverType), parameterTypes: [], returnType: types.stringType
        ), for: toString)
        let arena = KIRArena()
        let argument = arena.appendTemporary(type: receiverType)
        let firstRange = makeRange(start: 1, end: 5)
        let middleRange = makeRange(start: 6, end: 7)
        let secondRange = makeRange(start: 8, end: 12)
        let returnRange = makeRange(start: 13, end: 14)
        let function = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 101), name: interner.intern("probe"), params: [],
            returnType: types.unitType, body: [
                .call(callee: interner.intern("println"), arguments: [argument], result: nil, canThrow: false),
                .jump(200), .label(200),
                .call(callee: interner.intern("print"), arguments: [argument], result: nil, canThrow: false),
                .returnUnit,
            ], isSuspend: false, isInline: false,
            instructionLocations: [firstRange, middleRange, middleRange, secondRange, returnRange]
        )))
        let module = KIRModule(files: [], arena: arena)
        try ConsolePrintLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let lowered = try #require(arena.decl(function)?.function)
        let labels = lowered.body.compactMap { instruction -> Int32? in
            if case let .label(label) = instruction { return label }
            return nil
        }
        #expect(labels == [201, 202, 200, 203, 204])
        let nonNullTargets = lowered.body.compactMap { instruction -> Int32? in
            if case let .jumpIfNotNull(value, target) = instruction, value == argument { return target }
            return nil
        }
        #expect(nonNullTargets == [201, 203])
        let jumps = lowered.body.compactMap { instruction -> Int32? in
            if case let .jump(target) = instruction { return target }
            return nil
        }
        #expect(jumps == [202, 200, 204])
        #expect(kirCalls(to: toString, in: lowered.body).count == 2)
        let originalLabel = try #require(lowered.body.firstIndex(of: .label(200)))
        #expect(lowered.instructionLocations[originalLabel] == middleRange)
        for (label, expectedRange) in [(201, firstRange), (202, firstRange), (203, secondRange), (204, secondRange)] {
            let index = try #require(lowered.body.firstIndex(of: .label(Int32(label))))
            #expect(lowered.instructionLocations[index] == expectedRange)
        }
        #expect(lowered.instructionLocations.last == returnRange)
    }

    @Test(arguments: calls)
    func followsRewritePlanInLowering(_ call: Call) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let symbol: SymbolID? = switch call.resolution {
        case .unresolved: nil
        case .invalid: .invalid
        case .missing: SymbolID(rawValue: 100)
        case let .resolved(name, qualifier):
            symbols.define(
                kind: .function,
                name: interner.intern(name),
                fqName: (qualifier + [name]).map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: []
            )
        }
        let arena = KIRArena()
        let value = arena.appendTemporary(type: call.stringArgument ? types.stringType : types.intType)
        let result = arena.appendTemporary(type: types.unitType)
        let instruction = KIRInstruction.call(
            symbol: symbol,
            callee: interner.intern(call.callee),
            arguments: Array(repeating: value, count: call.argumentCount),
            result: result,
            canThrow: false
        )
        let function = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 101),
            name: interner.intern("probe"),
            params: [],
            returnType: types.unitType,
            body: [instruction, .returnValue(result)],
            isSuspend: false,
            isInline: false
        )))
        let module = KIRModule(files: [], arena: arena)
        try ConsolePrintLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let lowered = try #require(arena.decl(function)?.function)

        if call.shouldRewrite {
            #expect(!lowered.body.contains(instruction))
            #expect(lowered.body.contains(.constValue(result: result, value: .unit)))
        } else {
            #expect(lowered.body == [instruction, .returnValue(result)])
        }
    }
}
