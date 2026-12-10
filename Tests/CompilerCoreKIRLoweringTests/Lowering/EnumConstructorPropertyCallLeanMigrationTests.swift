#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumConstructorPropertyCallLeanMigrationTests {
    private func referenceParse(
        callee: String,
        argumentCount: Int,
        symbolIsNil: Bool
    ) -> EnumConstructorPropertyPlaceholder? {
        guard symbolIsNil else { return nil }
        let access: EnumConstructorPropertyAccess
        if argumentCount == 1, callee.hasPrefix(EnumPropertyHelperNames.getterPrefix) {
            access = .getter
        } else if argumentCount == 2, callee.hasPrefix(EnumPropertyHelperNames.setterPrefix) {
            access = .setter
        } else {
            return nil
        }

        let remainder = String(callee.dropFirst(access.prefix.count))
        guard let separatorIndex = remainder.firstIndex(of: "$"),
              let classID = Int32(remainder[..<separatorIndex])
        else { return nil }
        let propertyName = String(remainder[remainder.index(after: separatorIndex)...])
        guard !propertyName.isEmpty else { return nil }
        return EnumConstructorPropertyPlaceholder(
            access: access,
            classIDBits: UInt32(bitPattern: classID),
            propertyName: propertyName,
            helperName: access.prefix + propertyName
        )
    }

    private func leanParse(
        callee: String,
        argumentCount: Int,
        symbolIsNil: Bool
    ) throws -> EnumConstructorPropertyParseOutcome {
        try #require(LeanParser.enumConstructorPropertyParse(
            callee: callee,
            argumentCount: argumentCount,
            symbolIsNil: symbolIsNil
        ))
    }

    private func typeBits(_ type: TypeID) -> UInt32 {
        UInt32(bitPattern: type.rawValue)
    }

    private func rewritePlan(
        access: EnumConstructorPropertyAccess,
        classIsEnum: Bool = true,
        helperFound: Bool = true,
        resultExists: Bool = false,
        propertyTypeAvailable: Bool = false,
        propertyType: TypeID,
        anyType: TypeID,
        unitType: TypeID
    ) throws -> EnumConstructorPropertyRewritePlan {
        try #require(LeanParser.enumConstructorPropertyRewritePlan(
            access: access,
            classIsEnum: classIsEnum,
            helperFound: helperFound,
            resultExists: resultExists,
            propertyTypeAvailable: propertyTypeAvailable,
            propertyType: propertyType,
            anyType: anyType,
            unitType: unitType
        ))
    }

    @Test
    func placeholderParseMatchesLegacyInt32SeparatorAndArityDecisions() throws {
        let getter = EnumPropertyHelperNames.getterPrefix
        let setter = EnumPropertyHelperNames.setterPrefix
        let cases: [(callee: String, argumentCount: Int, symbolIsNil: Bool)] = [
            ("\(getter)42$rgb", 1, true),
            ("\(setter)-1$value", 2, true),
            ("\(getter)\(Int32.max)$value", 1, true),
            ("\(getter)\(Int32.min)$value", 1, true),
            ("\(getter)2147483648$value", 1, true),
            ("\(getter)-2147483649$value", 1, true),
            ("\(getter)+42$value", 1, true),
            ("\(getter)00000000000000000000000000000000000042$value", 1, true),
            ("\(getter)7$", 1, true),
            ("\(getter)7", 1, true),
            ("\(getter)7$a$b$c", 1, true),
            ("\(getter)7$$leadingSeparator", 1, true),
            ("\(getter)x$rgb", 1, true),
            ("\(getter)42$rgb", 0, true),
            ("\(getter)42$rgb", 2, true),
            ("\(setter)42$rgb", 1, true),
            ("\(setter)42$rgb", 3, true),
            ("\(getter)42$rgb", 1, false),
            ("\(setter)42$rgb", 2, false),
            ("$otherHelper$42$rgb", 1, true),
        ]

        for testCase in cases {
            let outcome = try leanParse(
                callee: testCase.callee,
                argumentCount: testCase.argumentCount,
                symbolIsNil: testCase.symbolIsNil
            )
            if let expected = referenceParse(
                callee: testCase.callee,
                argumentCount: testCase.argumentCount,
                symbolIsNil: testCase.symbolIsNil
            ) {
                #expect(outcome == .match(expected), "callee: \(testCase.callee)")
            } else {
                #expect(outcome == .noMatch, "callee: \(testCase.callee)")
            }
        }

        let longProperty = String(repeating: "p", count: 600)
        let longCallee = "\(getter)7$\(longProperty)"
        let longOutcome = try leanParse(callee: longCallee, argumentCount: 1, symbolIsNil: true)
        #expect(longOutcome == .match(EnumConstructorPropertyPlaceholder(
            access: .getter,
            classIDBits: 7,
            propertyName: longProperty,
            helperName: getter + longProperty
        )))
    }

    @Test
    func int32BoundaryParsingIsTransportedAsTwoComplementBits() throws {
        let getter = EnumPropertyHelperNames.getterPrefix
        let maxOutcome = try leanParse(callee: "\(getter)2147483647$value", argumentCount: 1, symbolIsNil: true)
        #expect(maxOutcome == .match(EnumConstructorPropertyPlaceholder(
            access: .getter,
            classIDBits: 2_147_483_647,
            propertyName: "value",
            helperName: "\(getter)value"
        )))

        let minOutcome = try leanParse(callee: "\(getter)-2147483648$value", argumentCount: 1, symbolIsNil: true)
        #expect(minOutcome == .match(EnumConstructorPropertyPlaceholder(
            access: .getter,
            classIDBits: 2_147_483_648,
            propertyName: "value",
            helperName: "\(getter)value"
        )))

        #expect(try leanParse(callee: "\(getter)2147483648$value", argumentCount: 1, symbolIsNil: true) == .noMatch)
        #expect(try leanParse(callee: "\(getter)-2147483649$value", argumentCount: 1, symbolIsNil: true) == .noMatch)
    }

    @Test
    func rewritePlanCoversAccessorTypeFallbackExistingResultAndResolutionFailures() throws {
        let types = TypeSystem()
        let propertyType = types.stringType

        let unresolvedGetter = try rewritePlan(
            access: .getter,
            propertyTypeAvailable: false,
            propertyType: propertyType,
            anyType: types.anyType,
            unitType: types.unitType
        )
        #expect(unresolvedGetter == EnumConstructorPropertyRewritePlan(
            rewrite: true,
            useExistingResult: false,
            resultTypeBits: typeBits(types.anyType)
        ))

        let resolvedGetter = try rewritePlan(
            access: .getter,
            propertyTypeAvailable: true,
            propertyType: propertyType,
            anyType: types.anyType,
            unitType: types.unitType
        )
        #expect(resolvedGetter.resultTypeBits == typeBits(propertyType))

        let setter = try rewritePlan(
            access: .setter,
            propertyTypeAvailable: true,
            propertyType: propertyType,
            anyType: types.anyType,
            unitType: types.unitType
        )
        #expect(setter == EnumConstructorPropertyRewritePlan(
            rewrite: true,
            useExistingResult: false,
            resultTypeBits: typeBits(types.unitType)
        ))

        for access in [EnumConstructorPropertyAccess.getter, .setter] {
            let existing = try rewritePlan(
                access: access,
                resultExists: true,
                propertyTypeAvailable: true,
                propertyType: propertyType,
                anyType: types.anyType,
                unitType: types.unitType
            )
            #expect(existing == EnumConstructorPropertyRewritePlan(
                rewrite: true,
                useExistingResult: true,
                resultTypeBits: 0
            ))
        }

        for access in [EnumConstructorPropertyAccess.getter, .setter] {
            let missingClass = try rewritePlan(
                access: access,
                classIsEnum: false,
                propertyType: propertyType,
                anyType: types.anyType,
                unitType: types.unitType
            )
            let missingHelper = try rewritePlan(
                access: access,
                helperFound: false,
                propertyType: propertyType,
                anyType: types.anyType,
                unitType: types.unitType
            )
            #expect(missingClass == EnumConstructorPropertyRewritePlan(rewrite: false, useExistingResult: false, resultTypeBits: 0))
            #expect(missingHelper == EnumConstructorPropertyRewritePlan(rewrite: false, useExistingResult: false, resultTypeBits: 0))
        }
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
