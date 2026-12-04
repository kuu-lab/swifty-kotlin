@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumEntriesRewriteTests {
    enum Entries: CaseIterable {
        case syntheticWithBothGetters
        case syntheticWithCompanionGetter
        case syntheticWithoutGetter
        case syntheticWithoutEnumOwner
        case userDeclared
        case differentName
        case wrongKind
    }

    @Test(arguments: Entries.allCases)
    func rewritesOnlySyntheticEnumEntriesForEachInstruction(_ entries: Entries) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumName = interner.intern("Direction")
        let companionName = interner.intern("Companion")
        let entriesName = interner.intern("entries")
        let getterName = interner.intern("entries$get")
        let enumSymbol = symbols.define(
            kind: .enumClass, name: enumName, fqName: [enumName], declSite: nil, visibility: .public
        )
        let companion = symbols.define(
            kind: .object, name: companionName, fqName: [enumName, companionName], declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(enumSymbol, for: companion)
        symbols.setCompanionObjectSymbol(companion, for: enumSymbol)

        let propertyName = entries == .differentName ? interner.intern("other") : entriesName
        let property = symbols.define(
            kind: entries == .wrongKind ? .field : .property,
            name: propertyName, fqName: [enumName, companionName, propertyName],
            declSite: nil, visibility: .public, flags: entries == .userDeclared ? [] : [.synthetic]
        )
        if entries != .syntheticWithoutEnumOwner {
            symbols.setParentSymbol(companion, for: property)
        }

        let classGetter = entries == .syntheticWithoutGetter || entries == .syntheticWithCompanionGetter
            ? nil
            : symbols.define(
                kind: .function, name: getterName, fqName: [enumName, getterName], declSite: nil, visibility: .public
            )
        let companionGetter = entries == .syntheticWithoutGetter
            ? nil
            : symbols.define(
                kind: .function, name: getterName, fqName: [enumName, companionName, getterName],
                declSite: nil, visibility: .public
            )

        let arena = KIRArena()
        let callResult = arena.appendExpr(.symbolRef(property), type: types.anyType)
        let constResult = arena.appendExpr(.symbolRef(property), type: types.anyType)
        let globalResult = arena.appendExpr(.symbolRef(property), type: types.anyType)
        let literalResult = arena.appendTemporary(type: types.intType)
        let body: [KIRInstruction] = [
            .call(symbol: property, callee: propertyName, arguments: [], result: callResult, canThrow: false),
            .constValue(result: constResult, value: .symbolRef(property)),
            .loadGlobal(result: globalResult, symbol: property),
            .call(symbol: property, callee: propertyName, arguments: [], result: nil, canThrow: false),
            .call(callee: entriesName, arguments: [], result: nil, canThrow: false),
            .constValue(result: literalResult, value: .intLiteral(1)),
        ]
        let fileID = FileID(rawValue: 0)
        let locations: [SourceRange?] = body.indices.map { index in
            SourceRange(
                start: SourceLocation(file: fileID, offset: index),
                end: SourceLocation(file: fileID, offset: index + 1)
            )
        }
        let functionName = interner.intern("readEntries")
        let function = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 100), name: functionName, params: [], returnType: types.unitType,
            body: body, isSuspend: false, isInline: false, instructionLocations: locations
        )))
        let module = KIRModule(files: [KIRFile(fileID: fileID, decls: [function])], arena: arena)

        try EnumEntriesLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let lowered = try #require(arena.decl(function)?.function)
        #expect(lowered.instructionLocations == locations)

        let expectedGetter: SymbolID?
        switch entries {
        case .syntheticWithBothGetters:
            expectedGetter = try #require(classGetter)
        case .syntheticWithCompanionGetter:
            expectedGetter = try #require(companionGetter)
        default:
            expectedGetter = nil
        }
        let results = [callResult, constResult, globalResult]
        if let expectedGetter {
            let generatedResult = try #require(loweringCalls(in: lowered.body)
                .filter { $0.symbol == expectedGetter }.last?.result)
            #expect(arena.expr(generatedResult) == .temporary(generatedResult.rawValue))
            #expect(arena.exprType(generatedResult) == types.anyType)
            #expect(!results.contains(generatedResult))
            let rewritten = (results + [generatedResult]).map { result in
                KIRInstruction.call(
                    symbol: expectedGetter, callee: getterName, arguments: [], result: result, canThrow: false
                )
            }
            #expect(lowered.body == rewritten + Array(body.suffix(2)))
            for result in results {
                #expect(arena.expr(result) == .temporary(result.rawValue))
            }
        } else {
            #expect(lowered.body == body)
            for result in results {
                #expect(arena.expr(result) == .symbolRef(property))
            }
        }
    }
}
