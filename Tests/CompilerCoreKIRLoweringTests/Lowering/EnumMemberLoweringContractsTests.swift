@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

struct EnumStringConversionSelectionTests {
    @Test(arguments: [false, true])
    func enumOrdinalBoxingPreservesMissingAndPresentHelperSelection(synthetic: Bool) throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let types = TypeSystem()
        let name = interner.intern("OrdinalHelperFixture")
        let owner = symbols.define(
            kind: .enumClass, name: name, fqName: [name], declSite: nil, visibility: .public,
            flags: synthetic ? [.synthetic] : []
        )
        let info = try #require(symbols.symbol(owner))
        let helperName = NameMangler.enumOrdinalToNameHelperName(for: info, interner: interner)
        #expect(enumBoxingHasOrdinalNameHelper(info, symbols: symbols, interner: interner) == !synthetic)
        if !synthetic {
            _ = symbols.define(
                kind: .property, name: helperName, fqName: [name, helperName],
                declSite: nil, visibility: .public
            )
        }
        let helper: SymbolID? = synthetic ? symbols.define(
            kind: .function, name: helperName, fqName: [name, helperName],
            declSite: nil, visibility: .public
        ) : nil
        #expect(enumBoxingHasOrdinalNameHelper(info, symbols: symbols, interner: interner))

        let arena = KIRArena()
        let ordinal = arena.appendExpr(.intLiteral(1), type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        var body: [KIRInstruction] = []
        emitEnumOrdinalBoxCall(
            ordinal: ordinal, classSymbol: owner, result: result, types: types,
            symbols: symbols, interner: interner, arena: arena, into: &body
        )
        let call = try #require(body.first { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == helperName
        })
        guard case let .call(chosen, _, arguments, nameResult, canThrow, _, _, _) = call
        else { Issue.record("Expected enum ordinal-to-name call"); return }
        #expect(chosen == helper)
        #expect(arguments.count == 1)
        #expect(!canThrow)
        let nameValue = try #require(nameResult)
        #expect(arena.exprType(nameValue) == types.stringType)
    }

    @Test
    func producerFallbackPreservesLatestWritesAndTypePriority() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        let enumName = interner.intern("Example")
        let owner = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName],
                                   declSite: nil, visibility: .public)
        let enumType = types.make(.classType(ClassType(classSymbol: owner)))
        let toString = interner.intern("toString")
        let target = symbols.define(kind: .function, name: toString, fqName: [enumName, toString],
                                    declSite: nil, visibility: .public)
        symbols.setParentSymbol(owner, for: target)
        let produce = interner.intern("produce")
        let producer = symbols.define(kind: .function, name: produce, fqName: [produce],
                                      declSite: nil, visibility: .public)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: enumType), for: producer)
        let conversion = LoweringTestRuntime.callee("any_member_to_string", interner: interner)
        let missing = arena.appendTemporary()
        let raw = arena.appendTemporary(), alias = arena.appendTemporary()
        let typedCopy = arena.appendTemporary(type: enumType)
        let typedAnonymous = arena.appendTemporary(type: enumType)
        let typedNoProducer = arena.appendTemporary(type: enumType)
        var conversions: [(result: KIRExprID, rewritten: Bool)] = []
        func stringify(_ value: KIRExprID, rewritten: Bool) -> KIRInstruction {
            let result = arena.appendTemporary(type: types.stringType)
            conversions.append((result, rewritten))
            return .call(callee: conversion, arguments: [value], result: result, canThrow: false)
        }
        let body: [KIRInstruction] = [
            stringify(missing, rewritten: false),
            .call(symbol: producer, callee: produce, arguments: [], result: raw, canThrow: false),
            stringify(raw, rewritten: true),
            .copy(from: raw, to: alias),
            stringify(alias, rewritten: true),
            .call(callee: produce, arguments: [], result: raw, canThrow: false),
            stringify(alias, rewritten: false),
            .copy(from: raw, to: typedCopy),
            stringify(typedCopy, rewritten: true),
            .call(callee: produce, arguments: [], result: typedAnonymous, canThrow: false),
            .virtualCall(symbol: producer, callee: produce, receiver: raw, arguments: [],
                         result: typedAnonymous, canThrow: false, dispatch: .vtable(slot: 0)),
            stringify(typedAnonymous, rewritten: false),
            stringify(typedNoProducer, rewritten: true),
            .returnUnit,
        ]
        let declaration = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 9_000), name: interner.intern("caller"), params: [],
            returnType: types.unitType, body: body, isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [], arena: arena)
        try EnumNameAccessLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let function = try #require(arena.decl(declaration)?.function)
        let calls = loweringCalls(in: function.body)
        for expected in conversions {
            let call = try #require(calls.first { $0.result == expected.result })
            #expect(call.symbol == (expected.rewritten ? target : nil))
            #expect(call.callee == (expected.rewritten ? toString : conversion))
        }
    }

    @Test
    func overridesSelectTheFirstAvailableTarget() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let toString = interner.intern("toString")
        let className = interner.intern("Example")
        let classID = symbols.define(
            kind: .enumClass, name: className, fqName: [className], declSite: nil, visibility: .public
        )
        let classSymbol = try #require(symbols.symbol(classID))
        let baseID = symbols.define(
            kind: .function, name: toString,
            fqName: [interner.intern("kotlin"), interner.intern("Enum"), toString],
            declSite: nil, visibility: .public
        )
        let baseMember = try #require(symbols.symbol(baseID))

        func select() -> SymbolID? {
            enumToStringOverrideHelper(for: classSymbol, symbols: symbols, interner: interner)?.symbol
        }

        func addDispatchHelper(for member: SemanticSymbol) -> SymbolID {
            let name = NameMangler.enumEntryDispatchHelperName(for: member, interner: interner)
            return symbols.define(
                kind: .function, name: name, fqName: [className, name],
                declSite: nil, visibility: .public, flags: .synthetic
            )
        }

        #expect(select() == nil)
        let baseDispatch = addDispatchHelper(for: baseMember)
        #expect(select() == baseDispatch)

        let directOverride = symbols.define(
            kind: .function, name: toString, fqName: [className, toString],
            declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(classID, for: directOverride)
        #expect(select() == directOverride)

        let classDispatch = addDispatchHelper(for: try #require(symbols.symbol(directOverride)))
        #expect(select() == classDispatch)
    }

    @Test(arguments: [0, 1, 2, 3], [false, true])
    func enumEntryDispatchRequiresMatchingOwnerBaseAndFunction(bits: Int, isFunction: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let symbols = fixture.symbols
        let owner = defineSemanticSymbol(in: fixture, kind: .enumClass, fqName: ["EnumDispatchOwner"])
        let other = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["OtherDispatchOwner"])
        let base = SymbolID(rawValue: -123)
        #expect(symbols.symbol(base) == nil)
        let info = try #require(symbols.symbol(owner))
        let name = NameMangler.enumEntryDispatchHelperName(for: base, interner: fixture.interner)
        let candidate = symbols.define(
            kind: isFunction ? .function : .property, name: name, fqName: info.fqName + [name],
            declSite: nil, visibility: .public
        )
        symbols.setParentSymbol((bits & 1) == 0 ? owner : other, for: candidate)
        symbols.setEnumEntryDispatchBaseSymbol((bits & 2) == 0 ? base : SymbolID(rawValue: -124), for: candidate)
        let selected = kirEnumEntryDispatchHelper(for: base, in: owner, sema: fixture.sema, interner: fixture.interner)
        #expect(selected == (bits == 0 && isFunction ? candidate : nil))
        #expect(kirEnumEntryDispatchHelper(for: base, in: other, sema: fixture.sema, interner: fixture.interner) == nil)
    }
}

@Suite("Enum entry constructor initialization lowering")
struct EnumEntryConstructorInitializationLoweringTests {
    @Test
    func loweringUsesLeanPlanForWideNamedDefaultsAndEarlierReferences() throws {
        var parameters = (0 ..< 63).map { index in
            switch index {
            case 1: "val p1: Int = next()"
            default: "val p\(index): Int = \(index)"
            }
        }
        parameters.append("vararg val items: Int")
        parameters.append("val linked: Int = p1")
        let source = """
        fun next(): Int = 1
        enum class E(\(parameters.joined(separator: ", "))) {
            A(p62 = next(), p0 = next())
        }
        """

        let ctx = try loweringContext(from: source, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "Unexpected diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        let module = try #require(ctx.kir)
        let nextSymbol = ctx.interner.intern("next")
        let ensureInit = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "$enumEnsureInit$"
        })
        let nextCalls = ensureInit.body.filter { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == nextSymbol
        }
        #expect(nextCalls.count == 3)
    }
}

#if canImport(Testing)
@Suite
struct EnumConstructorPropertyCallTests {
    @Test
    func constructorPropertyWirePreservesAccessAndUTF8Names() {
        #expect(LeanParser.enumConstructorPropertyParse(
            callee: "$enumConstructorProperty$-2147483648$value", argumentCount: 1, symbolIsNil: true
        ) == EnumConstructorPropertyParseOutcome.match(EnumConstructorPropertyPlaceholder(
            access: .getter, classIDBits: 2147483648,
            propertyName: "value", helperName: "$enumConstructorProperty$value"
        )))
        #expect(LeanParser.enumConstructorPropertyParse(
            callee: "$enumPropertySetter$7$日本語", argumentCount: 2, symbolIsNil: true
        ) == EnumConstructorPropertyParseOutcome.match(EnumConstructorPropertyPlaceholder(
            access: .setter, classIDBits: 7,
            propertyName: "日本語", helperName: "$enumPropertySetter$日本語"
        )))
        #expect(LeanParser.enumConstructorPropertyParse(
            callee: "$enumConstructorProperty$7$value", argumentCount: 2, symbolIsNil: true
        ) == EnumConstructorPropertyParseOutcome.noMatch)
    }

    @Test(arguments: [false, true])
    func placeholderParseMemoKeepsUnresolvedIDsAndExactInputShape(synchronized: Bool) throws {
        let interner = StringInterner()
        let memo = EnumConstructorPropertyParseMemo(interner: interner, synchronized: synchronized)
        let pending = InternedString(rawValue: Int32(interner.internedStringCount))
        #expect(memo.parse(callee: pending, argumentCount: 1, symbolIsNil: true) == .noMatch)
        let composed = interner.intern("$enumConstructorProperty$7$é")
        #expect(pending == composed)
        let decomposed = interner.intern("$enumConstructorProperty$7$e\u{301}")
        #expect(composed != decomposed)
        // A transport-invalid count is nil, not a successful noMatch.
        #expect(memo.parse(callee: composed, argumentCount: -1, symbolIsNil: true) == nil)
        #expect(memo.parse(callee: composed, argumentCount: -1, symbolIsNil: true) == nil)
        for callee in [composed, decomposed] {
            let name = interner.resolve(callee)
            let expected = try #require(LeanParser.enumConstructorPropertyParse(
                callee: name, argumentCount: 1, symbolIsNil: true
            ))
            guard case let .match(placeholder) = expected else {
                Issue.record("Expected a real placeholder parse"); continue
            }
            for _ in 0..<4 {
                let parsed = try #require(memo.parse(callee: callee, argumentCount: 1, symbolIsNil: true))
                guard case let .match(observed) = parsed else {
                    Issue.record("Previously unresolved or repeated name must parse"); continue
                }
                #expect(Array(observed.propertyName.utf8) == Array(placeholder.propertyName.utf8))
                #expect(Array(observed.helperName.utf8) == Array(placeholder.helperName.utf8))
                #expect(memo.parse(callee: callee, argumentCount: 2, symbolIsNil: true) == .noMatch)
                #expect(memo.parse(callee: callee, argumentCount: 1, symbolIsNil: false) == .noMatch)
            }
        }
        let separate = StringInterner()
        let other = separate.intern("ordinary")
        #expect(other == composed)
        #expect(EnumConstructorPropertyParseMemo(interner: separate, synchronized: synchronized)
            .parse(callee: other, argumentCount: 1, symbolIsNil: true) == .noMatch)
    }

    private struct EnumFixture {
        let sema: SemaModule
        let symbols: SymbolTable
        let types: TypeSystem
        let interner: StringInterner
        let ownerName: InternedString
        let ownerSymbol: SymbolID
        let getterHelperSymbol: SymbolID?
        let setterHelperSymbol: SymbolID?
    }

    private func makeEnumFixture(
        propertyName: String = "value",
        defineProperty: Bool = true,
        defineGetterHelper: Bool = true,
        defineSetterHelper: Bool = true,
        ownerKind: SymbolKind = .enumClass
    ) -> EnumFixture {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        let ownerName = interner.intern("E")
        let ownerSymbol = symbols.define(
            kind: ownerKind,
            name: ownerName,
            fqName: [ownerName],
            declSite: nil,
            visibility: .public
        )

        if defineProperty {
            let property = interner.intern(propertyName)
            let propertySymbol = symbols.define(
                kind: .property,
                name: property,
                fqName: [ownerName, property],
                declSite: nil,
                visibility: .public
            )
            symbols.setPropertyType(types.stringType, for: propertySymbol)
        }

        func defineHelper(_ name: String) -> SymbolID {
            let helper = interner.intern(name)
            return symbols.define(
                kind: .function,
                name: helper,
                fqName: [ownerName, helper],
                declSite: nil,
                visibility: .public
            )
        }

        let getterHelper = defineGetterHelper
            ? defineHelper(EnumPropertyHelperNames.getterPrefix + propertyName)
            : nil
        let setterHelper = defineSetterHelper
            ? defineHelper(EnumPropertyHelperNames.setterPrefix + propertyName)
            : nil
        return EnumFixture(
            sema: sema,
            symbols: symbols,
            types: types,
            interner: interner,
            ownerName: ownerName,
            ownerSymbol: ownerSymbol,
            getterHelperSymbol: getterHelper,
            setterHelperSymbol: setterHelper
        )
    }

    private struct LoweredPlaceholder {
        let original: KIRInstruction
        let body: [KIRInstruction]
        let arena: KIRArena
    }

    private func lowerPlaceholder(
        fixture: EnumFixture,
        access: EnumConstructorPropertyAccess,
        ownerRawValue: Int32? = nil,
        propertyName: String = "value",
        useExistingResult: Bool = false
    ) throws -> LoweredPlaceholder {
        let arena = KIRArena()
        let receiver = arena.appendExpr(.intLiteral(0), type: fixture.types.intType)
        var arguments = [receiver]
        if access == .setter {
            arguments.append(arena.appendExpr(.intLiteral(1), type: fixture.types.intType))
        }
        let existingResult = useExistingResult ? arena.appendTemporary(type: fixture.types.stringType) : nil
        let ownerID = ownerRawValue ?? fixture.ownerSymbol.rawValue
        let calleeText = "\(access.prefix)\(ownerID)$\(propertyName)"
        let original = KIRInstruction.call(
            symbol: nil,
            callee: fixture.interner.intern(calleeText),
            arguments: arguments,
            result: existingResult,
            canThrow: false,
            isSuperCall: false
        )
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 9_000),
            name: fixture.interner.intern("caller"),
            params: [],
            returnType: fixture.types.unitType,
            body: [original, .returnUnit],
            isSuspend: false,
            isInline: false
        )
        let declaration = arena.appendDecl(.function(caller))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
            arena: arena
        )
        let context = makeKIRContext(interner: fixture.interner, sema: fixture.sema)
        try EnumNameAccessLoweringPass().run(module: module, ctx: context)
        guard case let .function(lowered)? = module.arena.decl(declaration) else {
            throw NSError(domain: "EnumConstructorPropertyCallLeanMigrationTests", code: 1)
        }
        return LoweredPlaceholder(original: original, body: lowered.body, arena: arena)
    }

    @Test(arguments: [false, true])
    func repeatedPlaceholderCallsRetainPerCallRewriteAndRejectionAcrossFunctions(parallel: Bool) throws {
        let fixture = makeEnumFixture()
        let arena = KIRArena()
        let receiver = arena.appendExpr(.intLiteral(0), type: fixture.types.intType)
        let value = arena.appendExpr(.intLiteral(1), type: fixture.types.intType)
        let getter = fixture.interner.intern("\(EnumPropertyHelperNames.getterPrefix)\(fixture.ownerSymbol.rawValue)$value")
        let result = arena.appendTemporary(type: fixture.types.stringType)
        let selected = SymbolID(rawValue: 8_000)
        let wrongArity = KIRInstruction.call(callee: getter, arguments: [receiver, value], result: nil, canThrow: false)
        let selectedCall = KIRInstruction.call(symbol: selected, callee: getter, arguments: [receiver], result: nil, canThrow: false)
        let original: [KIRInstruction] = [
            .call(callee: getter, arguments: [receiver], result: nil, canThrow: false),
            wrongArity, selectedCall,
            .call(callee: getter, arguments: [receiver], result: result, canThrow: false),
            .returnUnit,
        ]
        let count = parallel ? 6 : 3
        let declarations = (0..<count).map { index in
            arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: Int32(9_000 + index)), name: fixture.interner.intern("caller\(index)"),
                params: [], returnType: fixture.types.unitType, body: original, isSuspend: false, isInline: false
            )))
        }
        let module = KIRModule(files: [], arena: arena)
        arena.isParallelTransformActive = parallel
        defer { arena.isParallelTransformActive = false }
        try EnumNameAccessLoweringPass().run(module: module, ctx: makeKIRContext(interner: fixture.interner, sema: fixture.sema))
        var temporaries: Set<KIRExprID> = []
        for declaration in declarations {
            let body = try #require(arena.decl(declaration)?.function).body
            #expect(body[1] == wrongArity)
            #expect(body[2] == selectedCall)
            guard case let .call(first, _, _, temporary?, _, _, _, _) = body[0],
                  case let .call(second, _, _, existing?, _, _, _, _) = body[3] else {
                Issue.record("Expected both valid calls to rewrite"); continue
            }
            #expect(first == fixture.getterHelperSymbol)
            #expect(second == fixture.getterHelperSymbol)
            #expect(existing == result)
            #expect(arena.exprType(temporary) == fixture.types.stringType)
            #expect(temporaries.insert(temporary).inserted)
        }
        #expect(temporaries.count == count)
    }

    @Test
    func rewriteUsesStableIDFreeHelperAndAnyForUnresolvedGetterProperty() throws {
        let fixture = makeEnumFixture(defineProperty: false)
        let lowered = try lowerPlaceholder(fixture: fixture, access: .getter)
        let rewritten = lowered.body[0]
        guard case let .call(symbol, callee, arguments, result, canThrow, _, isSuperCall, _) = rewritten else {
            Issue.record("expected a rewritten call, got \(rewritten)")
            return
        }

        #expect(symbol == fixture.getterHelperSymbol)
        #expect(fixture.interner.resolve(callee) == EnumPropertyHelperNames.getterPrefix + "value")
        #expect(!fixture.interner.resolve(callee).contains("\(fixture.ownerSymbol.rawValue)$"))
        #expect(arguments.count == 1)
        #expect(canThrow == false)
        #expect(isSuperCall == false)
        let resultID = try #require(result)
        #expect(lowered.arena.exprType(resultID) == fixture.types.anyType)
    }

    @Test
    func rewriteUsesUnitForSetterTemporary() throws {
        let fixture = makeEnumFixture()
        let lowered = try lowerPlaceholder(fixture: fixture, access: .setter)
        guard case let .call(symbol, callee, arguments, result, _, _, _, _) = lowered.body[0] else {
            Issue.record("expected a rewritten setter call, got \(lowered.body[0])")
            return
        }

        #expect(symbol == fixture.setterHelperSymbol)
        #expect(fixture.interner.resolve(callee) == EnumPropertyHelperNames.setterPrefix + "value")
        #expect(arguments.count == 2)
        let resultID = try #require(result)
        #expect(lowered.arena.exprType(resultID) == fixture.types.unitType)
    }

    @Test
    func rewriteReusesAnExistingResultForGetterAndSetter() throws {
        for access in [EnumConstructorPropertyAccess.getter, .setter] {
            let fixture = makeEnumFixture()
            let lowered = try lowerPlaceholder(
                fixture: fixture,
                access: access,
                useExistingResult: true
            )
            guard case let .call(_, _, _, originalResult, _, _, _, _) = lowered.original,
                  case let .call(_, _, _, rewrittenResult, _, _, _, _) = lowered.body[0]
            else {
                Issue.record("expected original and rewritten calls for \(access)")
                continue
            }
            #expect(rewrittenResult == originalResult)
            #expect(rewrittenResult != nil)
        }
    }

    @Test
    func unresolvedOwnerNonEnumOwnerAndMissingHelperPreserveTheOriginalCall() throws {
        let unknownOwnerFixture = makeEnumFixture()
        let unknownOwner = try lowerPlaceholder(
            fixture: unknownOwnerFixture,
            access: .getter,
            ownerRawValue: Int32.max
        )
        #expect(unknownOwner.body[0] == unknownOwner.original)

        let nonEnumFixture = makeEnumFixture(ownerKind: .class)
        let nonEnumOwner = try lowerPlaceholder(fixture: nonEnumFixture, access: .getter)
        #expect(nonEnumOwner.body[0] == nonEnumOwner.original)

        let missingHelperFixture = makeEnumFixture(defineGetterHelper: false)
        let missingHelper = try lowerPlaceholder(fixture: missingHelperFixture, access: .getter)
        #expect(missingHelper.body[0] == missingHelper.original)
    }
}
#endif
