@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct EnumLazyInitTriggerTests {
    @Test
    func importedEnumRegistrationIgnoresCompanionOnlyAndInvalidInitializers() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let context = KIRLoweringContext()
        let ensureName = interner.intern(EnumPropertyHelperNames.ensureInitName)
        let specs: [(String, SymbolKind?, SymbolFlags, String?, Bool)] = [
            ("Both", .function, [.importedLibrary], "importedEnumInit", false),
            ("CompanionOnly", nil, [], nil, false),
            ("LocalFunction", .function, [], "localEnumInit", false),
            ("MissingLink", .function, [.importedLibrary], nil, false),
            ("EmptyLink", .function, [.importedLibrary], "", false),
            ("NotFunction", .field, [.importedLibrary], "wrongKind", false),
            ("AlreadyRegistered", .function, [.importedLibrary], "ignoredImportedInit", true),
        ]
        var expected: [SymbolID: SymbolID] = [:]
        for (name, kind, flags, externalLink, registered) in specs {
            let ownerName = interner.intern(name)
            let owner = symbols.define(kind: .enumClass, name: ownerName, fqName: [ownerName],
                                       declSite: nil, visibility: .public, flags: [.importedLibrary])
            let companionName = interner.intern("Companion")
            let companion = symbols.define(kind: .object, name: companionName, fqName: [ownerName, companionName],
                                           declSite: nil, visibility: .public, flags: [.importedLibrary])
            symbols.setParentSymbol(owner, for: companion)
            symbols.setCompanionObjectSymbol(companion, for: owner)
            let companionInitName = interner.intern("companionInit")
            let companionInit = symbols.define(kind: .function, name: companionInitName,
                                               fqName: [ownerName, companionName, companionInitName],
                                               declSite: nil, visibility: .public, flags: [.importedLibrary])
            symbols.setExternalLinkName(name + "CompanionInit", for: companionInit)
            symbols.setObjectLazyInitializerSymbol(companionInit, for: companion)
            if let kind {
                let candidate = symbols.define(kind: kind, name: ensureName, fqName: [ownerName, ensureName],
                                               declSite: nil, visibility: .public, flags: flags)
                if let externalLink { symbols.setExternalLinkName(externalLink, for: candidate) }
                if name == "Both" { expected[owner] = candidate }
            }
            if registered {
                let existingName = interner.intern("existingInit")
                let existing = symbols.define(kind: .function, name: existingName, fqName: [ownerName, existingName],
                                              declSite: nil, visibility: .public)
                context.registerEnumLazyInit(for: owner, symbol: existing, name: existingName)
                expected[owner] = existing
            }
        }
        KIRLoweringDriver(ctx: context).registerImportedEnumEnsureInitializers(sema: sema, interner: interner)
        #expect(context.enumLazyInitByOwner.mapValues { $0.symbol } == expected)
        for (owner, symbol) in expected {
            #expect(context.enumLazyInitByOwner[owner]?.name == symbols.symbol(symbol)?.name)
        }
    }

    @Test(arguments: [false, true])
    func entryReadsAndCompanionCallsPreserveOrder(hasEnumStorage: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let context = KIRLoweringContext()
        let arena = KIRArena()

        func define(_ kind: SymbolKind, _ path: String...) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(
                kind: kind, name: fqName.last!, fqName: fqName, declSite: nil, visibility: .public
            )
        }
        func call(_ symbol: SymbolID) -> KIRInstruction {
            .call(symbol: symbol, callee: symbols.symbol(symbol)!.name, arguments: [], result: nil, canThrow: true)
        }
        let owner = define(.enumClass, "E")
        let entry = define(.field, "E", "A")
        let companion = define(.object, "E", "Companion")
        let block = define(.object, "E", "$CompanionBlocks")
        let nested = define(.object, "E", "Nested")
        for child in [entry, companion, block, nested] {
            symbols.setParentSymbol(owner, for: child)
        }
        symbols.setCompanionObjectSymbol(companion, for: owner)

        let enumInit = define(.function, "enumInit")
        let companionInit = define(.function, "companionInit")
        let importedCompanionInit = define(.function, "importedCompanionInit")
        let blockInit = define(.function, "importedBlockInit")
        let nestedInit = define(.function, "nestedInit")
        if hasEnumStorage {
            context.registerEnumLazyInit(for: owner, symbol: enumInit, name: symbols.symbol(enumInit)!.name)
            context.registerObjectLazyInit(
                for: companion, ensureInitSymbol: companionInit, ensureInitName: symbols.symbol(companionInit)!.name
            )
            symbols.setObjectLazyInitializerSymbol(importedCompanionInit, for: companion)
        }
        symbols.setObjectLazyInitializerSymbol(blockInit, for: block)
        symbols.setObjectLazyInitializerSymbol(nestedInit, for: nested)

        let read = arena.appendTemporary(type: types.intType)
        let entryReference = KIRInstruction.constValue(result: read, value: .symbolRef(entry))
        let entryLoad = KIRInstruction.loadGlobal(result: read, symbol: entry)
        let original = [call(nestedInit), entryReference, call(companionInit), entryLoad, call(blockInit)]
        let locations = original.indices.map { index in
            let start = SourceLocation(file: FileID(rawValue: 0), offset: index)
            return SourceRange(start: start, end: start)
        }

        func addFunction(_ symbol: SymbolID) -> KIRDeclID {
            arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: symbols.symbol(symbol)!.name, params: [], returnType: types.unitType,
                body: original, isSuspend: false, isInline: false, instructionLocations: locations.map(Optional.some)
            )))
        }

        let entryAccess = addFunction(define(.function, "entryAccess"))
        let companionInitializer = addFunction(hasEnumStorage ? companionInit : blockInit)
        let enumInitializer = addFunction(enumInit)
        KIRLoweringDriver(ctx: context).insertEnumLazyInitTriggers(arena: arena, sema: sema, interner: interner)

        func check(_ decl: KIRDeclID, prefixes: [[SymbolID]]) throws {
            guard case let .function(function) = arena.decl(decl) else {
                Issue.record("Missing rewritten KIR function")
                return
            }
            let expected = original.indices.flatMap { index in
                prefixes[index].map { Optional($0) } + [nil]
            }
            try #require(function.body.count == expected.count)
            var originalIndex = 0
            for (index, prefix) in expected.enumerated() {
                #expect(function.instructionLocations[index] == locations[originalIndex])
                let instruction = function.body[index]
                if let prefix {
                    guard case let .call(symbol, callee, arguments, result, canThrow, thrown, _, _) = instruction else {
                        Issue.record("Missing initializer call")
                        return
                    }
                    #expect(symbol == prefix)
                    #expect(callee == symbols.symbol(prefix)?.name)
                    #expect(arguments.isEmpty && result != nil && canThrow && thrown == nil)
                } else {
                    #expect(instruction == original[originalIndex])
                    originalIndex += 1
                }
            }
        }

        if hasEnumStorage {
            try check(
                entryAccess, prefixes: [[], [enumInit, companionInit], [enumInit], [enumInit, companionInit], [enumInit]]
            )
            try check(companionInitializer, prefixes: [[], [enumInit], [enumInit], [enumInit], [enumInit]])
            try check(enumInitializer, prefixes: [[], [], [], [], []])
        } else {
            try check(entryAccess, prefixes: [[], [blockInit], [], [blockInit], []])
            try check(companionInitializer, prefixes: [[], [], [], [], []])
        }
    }
}

@Suite
struct EnumLazyInitGuardTests {
    private struct Fixture {
        let sema: SemaModule
        let symbols: SymbolTable
        let types: TypeSystem
        let interner: StringInterner
        let arena: KIRArena
        let enumSymbol: SymbolID
        let entrySymbol: SymbolID
        let companionSymbol: SymbolID
    }

    private func makeFixture(
        enumFlags: SymbolFlags = [],
        entryFlags: SymbolFlags = [],
        companionFlags: SymbolFlags = []
    ) -> Fixture {
        let (sema, symbols, types, interner) = makeSemaModule()
        let package = interner.intern("test")
        let enumName = interner.intern("E")
        let enumSymbol = symbols.define(
            kind: .enumClass, name: enumName, fqName: [package, enumName],
            declSite: nil, visibility: .public, flags: enumFlags
        )
        let entryName = interner.intern("A")
        let entrySymbol = symbols.define(
            kind: .field, name: entryName, fqName: [package, enumName, entryName],
            declSite: nil, visibility: .public, flags: entryFlags
        )
        let companionName = interner.intern("Companion")
        let companionSymbol = symbols.define(
            kind: .object, name: companionName, fqName: [package, enumName, companionName],
            declSite: nil, visibility: .public, flags: companionFlags
        )
        symbols.setParentSymbol(enumSymbol, for: entrySymbol)
        symbols.setParentSymbol(enumSymbol, for: companionSymbol)
        symbols.setCompanionObjectSymbol(companionSymbol, for: enumSymbol)
        return Fixture(
            sema: sema, symbols: symbols, types: types, interner: interner, arena: KIRArena(),
            enumSymbol: enumSymbol, entrySymbol: entrySymbol, companionSymbol: companionSymbol
        )
    }

    private func defineFunction(_ fixture: Fixture, name: InternedString, flags: SymbolFlags = []) -> SymbolID {
        fixture.symbols.define(
            kind: .function, name: name,
            fqName: [fixture.interner.intern("test"), name],
            declSite: nil, visibility: .public, flags: flags
        )
    }

    private func addLocalFunction(_ fixture: Fixture, symbol: SymbolID, name: InternedString) {
        _ = fixture.arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: name, params: [], returnType: fixture.types.unitType,
            body: [], isSuspend: false, isInline: false
        )))
    }

    private func emittedInstructions(_ fixture: Fixture, includeEntryMarker: Bool = true) -> [KIRInstruction] {
        var instructions: [KIRInstruction] = []
        emitEnumLazyInitGuard(
            enumSymbol: fixture.enumSymbol,
            entryFieldSymbols: includeEntryMarker ? [fixture.entrySymbol] : [],
            sema: fixture.sema,
            arena: fixture.arena,
            interner: fixture.interner,
            instructions: &instructions
        )
        return instructions
    }

    private func selectedCallSymbol(_ instructions: [KIRInstruction]) -> SymbolID? {
        guard let first = instructions.first,
              case let .call(symbol, _, _, _, _, _, _, _) = first
        else { return nil }
        return symbol
    }

    @Test
    func enumEnsureInitCarriesEntryBeforeCompanionInitialization() {
        let fixture = makeFixture()
        let ensureName = fixture.interner.intern("$enumEnsureInit$")
        let ensureInit = fixture.symbols.define(
            kind: .function, name: ensureName,
            fqName: fixture.symbols.symbol(fixture.enumSymbol)!.fqName + [ensureName],
            declSite: nil, visibility: .private
        )
        let localName = fixture.interner.intern("__companion_lazy_init_\(fixture.companionSymbol.rawValue)")
        let localInit = defineFunction(fixture, name: localName)
        addLocalFunction(fixture, symbol: localInit, name: localName)
        let importedName = fixture.interner.intern("importedCompanionInit")
        let importedInit = defineFunction(fixture, name: importedName, flags: [.importedLibrary])
        fixture.symbols.setObjectLazyInitializerSymbol(importedInit, for: fixture.companionSymbol)

        #expect(selectedCallSymbol(emittedInstructions(fixture)) == ensureInit)
    }

    @Test
    func storageFreeEnumUsesLocalCompanionInitializer() {
        let fixture = makeFixture()
        let localName = fixture.interner.intern("__companion_lazy_init_\(fixture.companionSymbol.rawValue)")
        let localInit = defineFunction(fixture, name: localName)
        let otherName = fixture.interner.intern("otherLocalInit")
        let other = defineFunction(fixture, name: otherName)
        _ = fixture.arena.appendDecl(.global(KIRGlobal(symbol: fixture.entrySymbol, type: fixture.types.intType)))
        addLocalFunction(fixture, symbol: other, name: otherName)
        addLocalFunction(fixture, symbol: localInit, name: localName)
        addLocalFunction(fixture, symbol: other, name: localName)

        #expect(selectedCallSymbol(emittedInstructions(fixture)) == localInit)
    }

    @Test(arguments: [false, true])
    func enumCollectionsKeepNominalOwnerAndResultType(entries: Bool) throws {
        let fixture = makeFixture()
        let owner = try #require(fixture.symbols.symbol(fixture.enumSymbol))
        let runtime: BuildKIRRuntimeOperation = entries ? .enumMakeEntriesListCached : .enumMakeValuesArray
        let runtimeName = runtimeCallee(runtime)
        let enumType = fixture.types.make(.classType(ClassType(classSymbol: fixture.enumSymbol)))
        let resultFQName = (entries ? ["kotlin", "enums", "EnumEntries"] : ["kotlin", "Array"]).map(fixture.interner.intern)
        let resultNominal = fixture.symbols.define(kind: entries ? .interface : .class,
            name: resultFQName.last!, fqName: resultFQName, declSite: nil, visibility: .public)
        let boundType = fixture.types.make(.classType(ClassType(classSymbol: resultNominal, args: [.invariant(enumType)])))
        var instructions: [KIRInstruction] = []
        let result = emitEnumEntryCollection(nominalSymbol: owner, boundType: boundType,
            runtimeCalleeName: runtimeName, sema: fixture.sema,
            arena: fixture.arena, interner: fixture.interner, instructions: &instructions)
        #expect(fixture.arena.exprType(result) == boundType)
        let call = try #require(kirCalls(in: instructions).last { fixture.interner.resolve($0.callee) == runtimeName })
        #expect(call.result == result && !call.canThrow)
        try #require(call.arguments.count == 3)
        #expect(fixture.arena.expr(call.arguments[1]) == .intLiteral(1))
        let ownerID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: fixture.enumSymbol,
            symbols: fixture.symbols, interner: fixture.interner)
        #expect(fixture.arena.expr(call.arguments[2]) == .intLiteral(ownerID))
        #expect(instructions.contains {
            if case let .constValue(_, .symbolRef(symbol)) = $0 { return symbol == fixture.entrySymbol }
            return false
        })
    }

    @Test
    func sourceForwardEnumUsesEntryMarkerUntilItsInitializerIsLowered() throws {
        let fixture = makeFixture()
        let instructions = emittedInstructions(fixture)
        let first = try #require(instructions.first)
        guard case let .constValue(_, value) = first,
              case let .symbolRef(symbol) = value
        else {
            Issue.record("Expected a forward-reference entry marker")
            return
        }
        #expect(symbol == fixture.entrySymbol)
    }

    @Test
    func klibEnumUsesImportedCompanionInitializer() {
        let fixture = makeFixture(enumFlags: [.importedLibrary], entryFlags: [.importedLibrary], companionFlags: [.importedLibrary])
        let importedName = fixture.interner.intern("importedCompanionInit")
        let importedInit = defineFunction(fixture, name: importedName, flags: [.importedLibrary])
        fixture.symbols.setObjectLazyInitializerSymbol(importedInit, for: fixture.companionSymbol)

        #expect(selectedCallSymbol(emittedInstructions(fixture)) == importedInit)
    }

    @Test
    func enumValuesMarkerAloneAdmitsReifiedAndConcreteCallShapes() throws {
        let f = makeKIRDirectLoweringFixture()
        let selected = defineSemanticSymbol(in: f, kind: .function, fqName: ["probe"])
        let parameter = defineSemanticSymbol(in: f, kind: .typeParameter, fqName: ["probe", "T"], flags: [.reifiedTypeParameter])
        let parameterType = f.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let enumOwner = defineSemanticSymbol(in: f, kind: .enumClass, fqName: ["pkg", "E"])
        let concrete = f.types.make(.classType(ClassType(classSymbol: enumOwner)))
        let array = defineSemanticSymbol(in: f, kind: .class, fqName: ["kotlin", "Array"])
        let resultType = f.types.make(.classType(ClassType(classSymbol: array, args: [.invariant(concrete)])))
        let token = f.kirArena.appendTemporary(type: f.types.intType)
        f.driver.ctx.setLocalValue(token, for: SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter))
        let markers: [StdlibSpecialCallKind?] = [nil, .enumEntries, .enumValues]
        let substitutions: [[TypeID]?] = [nil, [], [.invalid], [parameterType], [concrete]]
        let range = makeRange()
        let callee = appendTypedExpr(.nameRef(f.interner.intern("probe"), range), type: nil, fixture: f)
        for marker in markers {
            for substitution in substitutions {
                let type = substitution?.first
                let call = appendTypedExpr(.call(callee: callee, typeArgs: [], args: [], range: range),
                    type: resultType, fixture: f)
                if let substitution {
                    f.bindings.bindCall(call, binding: CallBinding(chosenCallee: selected,
                        substitutedTypeArguments: substitution, parameterMapping: [:]))
                }
                if let marker { f.bindings.markStdlibSpecialCallExpr(call, kind: marker) }
                var instructions: [KIRInstruction] = []
                let before = f.kirArena.expressions.count
                let result = f.driver.callLowerer.lowerEnumValuesCallExpr(call, args: [], sema: f.sema,
                    arena: f.kirArena, interner: f.interner, instructions: &instructions)
                if marker == .enumValues, type == parameterType {
                    let value = try #require(result)
                    let calls = kirCalls(in: instructions)
                    try #require(calls.count == 1)
                    #expect(calls[0].symbol == selected && calls[0].arguments == [token] && calls[0].result == value)
                    #expect(!calls[0].canThrow && f.kirArena.exprType(value) == resultType)
                } else if marker == .enumValues, type == concrete {
                    let value = try #require(result)
                    #expect(f.kirArena.exprType(value) == resultType)
                    #expect(kirCalls(in: instructions).last?.result == value)
                } else {
                    #expect(result == nil && instructions.isEmpty && f.kirArena.expressions.count == before)
                }
            }
        }
    }

    @Test
    func missingInitializersAndEntriesEmitNoGuard() {
        let fixture = makeFixture()

        #expect(emittedInstructions(fixture, includeEntryMarker: false).isEmpty)
    }
}
