@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumEntriesRewriteTests {
    enum Entries: CaseIterable {
        case syntheticWithBothGetters
        case syntheticWithCompanionGetter
        case syntheticWithoutGetter
        case mismatchedGetter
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

        symbols.setPropertyType(types.anyType, for: property)
        for (getter, owner) in [(classGetter, enumSymbol), (companionGetter, companion)] {
            guard let getter else { continue }
            symbols.setParentSymbol(owner, for: getter)
            symbols.insertFlags([.synthetic, .static], for: getter)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [], returnType: entries == .mismatchedGetter ? types.intType : types.anyType
            ), for: getter)
        }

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
        let sharedLocations = locations.withUnsafeBufferPointer { original in
            lowered.instructionLocations.withUnsafeBufferPointer { original.baseAddress == $0.baseAddress }
        }
        #expect(sharedLocations)

        let expectedGetter: SymbolID?
        switch entries {
        case .syntheticWithBothGetters:
            expectedGetter = classGetter
        case .syntheticWithCompanionGetter:
            expectedGetter = companionGetter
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
            let sharedBody = body.withUnsafeBufferPointer { original in
                lowered.body.withUnsafeBufferPointer { original.baseAddress == $0.baseAddress }
            }
            #expect(sharedBody)
            for result in results {
                #expect(arena.expr(result) == .symbolRef(property))
            }
        }
    }

    @Test(arguments: [0, 1, 4])
    func repairsMisalignedLocationsWithoutRebuildingUnchangedBody(locationCount: Int) throws {
        let (sema, _, types, interner) = makeSemaModule()
        let arena = KIRArena()
        let first = arena.appendTemporary(type: types.intType)
        let second = arena.appendTemporary(type: types.intType)
        let body: [KIRInstruction] = [
            .constValue(result: first, value: .intLiteral(1)),
            .constValue(result: second, value: .intLiteral(2)),
            .returnUnit,
        ]
        let fileID = FileID(rawValue: 0)
        let locations: [SourceRange?] = (0..<locationCount).map { index in
            SourceRange(start: SourceLocation(file: fileID, offset: index),
                        end: SourceLocation(file: fileID, offset: index + 1))
        }
        var input = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("unchanged"),
            params: [], returnType: types.unitType, body: body, isSuspend: false, isInline: false
        )
        // Model a misaligned sidecar from an earlier transformation rather
        // than bypassing KIRFunction's public initializer invariant.
        input.instructionLocations = locations
        let function = arena.appendDecl(.function(input))
        let module = KIRModule(files: [KIRFile(fileID: fileID, decls: [function])], arena: arena)

        try EnumEntriesLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let lowered = try #require(arena.decl(function)?.function)
        let expected = body.indices.map { $0 < locations.count ? locations[$0] : nil }
        #expect(lowered.instructionLocations == expected)
        #expect(lowered.body == body)
        let sharedBody = body.withUnsafeBufferPointer { original in
            lowered.body.withUnsafeBufferPointer { original.baseAddress == $0.baseAddress }
        }
        #expect(sharedBody)
    }
}

@Suite
struct ExternalObjectPropertyLoweringTests {
    @Test(arguments: [SymbolKind.package, .object], [false, true])
    func externalGetterUsesOwnerReceiverOnlyForObjects(ownerKind: SymbolKind, symbolReference: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let ownerName = interner.intern("Owner")
        let owner = symbols.define(
            kind: ownerKind, name: ownerName, fqName: [ownerName],
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        let name = interner.intern("value")
        let property = symbols.define(
            kind: .property, name: name, fqName: [ownerName, name],
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        symbols.setParentSymbol(owner, for: property)
        symbols.setPropertyType(types.intType, for: property)
        symbols.setExternalLinkName("external_value", for: property)
        let result = arena.appendTemporary(type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("caller"),
            params: [], returnType: types.intType,
            body: [
                symbolReference ? .constValue(result: result, value: .symbolRef(property))
                    : .loadGlobal(result: result, symbol: property),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let id = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [id])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try PropertyLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let lowered = try #require(arena.decl(id)?.function)
        let calls = loweringCalls(in: lowered.body)
        let call = try #require(calls.first)
        #expect(calls.count == 1)
        #expect(interner.resolve(call.callee) == "external_value")
        #expect(call.result == result)
        #expect(call.arguments.count == (ownerKind == .object ? 1 : 0))
        if ownerKind == .object {
            let receiver = try #require(call.arguments.first)
            #expect(arena.expr(receiver) == .symbolRef(owner))
            #expect(lowered.body.contains(.constValue(result: receiver, value: .symbolRef(owner))))
        }
    }
}

