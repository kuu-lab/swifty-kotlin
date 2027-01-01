@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension EnumSelectedFunctionIdentityTests {

    @Test
    func enumNameHelperDemandUsesUndefinedDirectCalleeIdentityOnly() throws {
        let context = try kirContext(from: """
        enum class Requested { A }
        enum class Defined { A }
        enum class VirtualOnly { A }
        enum class Ordinary { A }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let types = sema.types
        let symbols = sema.symbols
        func owner(_ name: String) throws -> SemanticSymbol {
            let id = try #require(symbols.lookup(fqName: [interner.intern(name)]))
            #expect(symbols.isSourceBackedSymbol(id))
            return try #require(symbols.symbol(id))
        }
        let requested = try owner("Requested"), defined = try owner("Defined")
        let virtualOnly = try owner("VirtualOnly"), ordinary = try owner("Ordinary")
        func helper(_ owner: SemanticSymbol) -> InternedString {
            NameMangler.enumOrdinalToNameHelperName(for: owner, interner: interner)
        }
        let arena = KIRArena()
        let receiver = arena.appendExpr(.intLiteral(0), type: types.intType)
        let requestedName = helper(requested), definedName = helper(defined)
        let virtualName = helper(virtualOnly)
        let calls: [KIRInstruction] = [
            .call(callee: requestedName, arguments: [receiver], result: nil, canThrow: false),
            .call(callee: definedName, arguments: [receiver], result: nil, canThrow: false),
            .call(callee: requestedName, arguments: [receiver], result: nil, canThrow: false),
            .virtualCall(callee: virtualName, receiver: receiver, arguments: [], result: nil,
                         canThrow: false, dispatch: .vtable(slot: 0)),
            .call(callee: ordinary.name, arguments: [receiver], result: nil, canThrow: false),
            .call(callee: InternedString(rawValue: Int32.max), arguments: [], result: nil, canThrow: false),
            .returnUnit,
        ]
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"), params: [],
            returnType: types.unitType, body: calls, isSuspend: false, isInline: false
        )))
        // A definition later in declaration order must cancel its earlier demand.
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 9001), name: definedName, params: [],
            returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let owners = Set([requested.id, defined.id, virtualOnly.id, ordinary.id])
        let appended = arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .nominalType(nominal) = declaration, owners.contains(nominal.symbol) else {
                return nil
            }
            return nominal.symbol
        }
        #expect(appended == [requested.id])
    }


    @Test
    func selectedEnumPropertyOwnerFallbackPreservesDirectAndVirtualAccessContracts() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumName = interner.intern("E")
        let owner = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName], declSite: nil, visibility: .public)
        let decoyName = interner.intern("Other")
        let decoy = symbols.define(kind: .class, name: decoyName, fqName: [decoyName], declSite: nil, visibility: .public)
        let helperName = NameMangler.enumOrdinalToNameHelperName(for: try #require(symbols.symbol(owner)), interner: interner)
        let helper = symbols.define(kind: .function, name: helperName, fqName: [enumName, helperName], declSite: nil, visibility: .public)
        func member(_ name: String, kind: SymbolKind, parent: SymbolID) -> SymbolID {
            let id = interner.intern(name)
            let symbol = symbols.define(kind: kind, name: id, fqName: [parent == owner ? enumName : decoyName, id], declSite: nil, visibility: .public)
            symbols.setParentSymbol(parent, for: symbol)
            return symbol
        }
        let name = interner.intern("name")
        let ordinal = interner.intern("ordinal")
        let nameProperty = member("name", kind: .property, parent: owner)
        let ordinalField = member("ordinal", kind: .field, parent: owner)
        let foreign = member("name", kind: .property, parent: decoy)
        let wrongName = member("other", kind: .property, parent: owner)
        let arena = KIRArena()
        let receiver = arena.appendExpr(.intLiteral(1), type: types.intType)
        let existing = arena.appendTemporary(type: types.stringType)
        let preserved: [(SymbolID?, InternedString)] = [(nil, name), (foreign, name), (wrongName, name)]
        var input: [KIRInstruction] = []
        for (symbol, callee) in preserved {
            input.append(.call(symbol: symbol, callee: callee, arguments: [receiver], result: existing, canThrow: false))
            input.append(.virtualCall(symbol: symbol, callee: callee, receiver: receiver, arguments: [], result: existing, canThrow: false, dispatch: .vtable(slot: 0)))
        }
        input.append(.call(symbol: nameProperty, callee: name, arguments: [receiver, receiver], result: existing, canThrow: false))
        let prefixCount = input.count
        input += [
            .call(symbol: nameProperty, callee: name, arguments: [receiver], result: existing, canThrow: false),
            .virtualCall(symbol: nameProperty, callee: name, receiver: receiver, arguments: [receiver], result: nil, canThrow: true, dispatch: .vtable(slot: 0)),
            .call(symbol: ordinalField, callee: ordinal, arguments: [receiver], result: nil, canThrow: false),
            .virtualCall(symbol: ordinalField, callee: ordinal, receiver: receiver, arguments: [], result: nil, canThrow: false, dispatch: .vtable(slot: 0)),
        ]
        let caller = KIRFunction(symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"),
                                 params: [], returnType: types.unitType, body: input + [.returnUnit], isSuspend: false, isInline: false)
        let decl = arena.appendDecl(.function(caller))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        try EnumNameAccessLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        guard case let .function(lowered)? = arena.decl(decl) else { Issue.record("missing lowered caller"); return }
        #expect(Array(lowered.body.prefix(prefixCount)) == Array(input.prefix(prefixCount)))
        #expect(lowered.body.count == input.count + 1)
        let rewritten = Array(lowered.body.dropFirst(prefixCount).dropLast())
        #expect(rewritten.count == 4)
        for (index, instruction) in rewritten.enumerated() {
            guard case let .call(symbol, callee, arguments, result, canThrow, _, _, _) = instruction else {
                Issue.record("expected rewritten call"); continue
            }
            #expect(arguments == [receiver] && !canThrow)
            let output = try #require(result)
            #expect(arena.exprType(output) == (index < 2 ? types.stringType : types.intType))
            if index < 2 {
                #expect(symbol == helper && callee == helperName)
                if index == 0 { #expect(output == existing) }
            } else {
                #expect(symbol == nil && callee != ordinal)
            }
        }
    }
}

@Suite
struct BundledEnumProbePolicyTests {
    @Test
    func sourceBackedKVarianceRetainsExactlyOneNominalAfterLowering() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KVariance
        fun passthrough(value: KVariance): KVariance = value
        fun probe(): KVariance = passthrough(KVariance.OUT)
        """, bundledStdlibFiles: ["kotlin/reflect/KVariance.kt"])
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let owner = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "reflect", "KVariance"].map(context.interner.intern)
        ))
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        try LoweringPhase().run(context)
        let nominals = module.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .nominalType(nominal) = declaration else { return nil }
            return nominal.symbol
        }
        #expect(nominals.filter { $0 == owner }.count == 1)
        #expect(KIRVerifier.verify(module: module, symbols: sema.symbols, interner: context.interner).isEmpty)
    }

    @Test(arguments: [false, true], [0, 1, 2, 3])
    func bundledEnumProbesPreserveSourceAndMemberPolicy(sourceBacked: Bool, existingCoverage: Int) throws {
        let paths = [
            ["kotlinx", "serialization", "EncodeDefault", "Mode"],
            ["kotlin", "coroutines", "intrinsics", "CoroutineSingletons"],
            ["kotlin", "native", "MemoryModel"],
            ["kotlin", "native", "OsFamily"],
            ["kotlin", "reflect", "KVariance"],
            ["kotlin", "reflect", "KParameter", "Kind"],
            ["kotlin", "text", "CharCategory"],
            ["kotlin", "text", "CharDirectionality"],
            ["kotlin", "native", "CpuArchitecture"],
        ]
        for route in ["values", "entries", "valueOf", "companionEntries", "companionValueOf", "type", "unreferenced"] {
            let fixture = makeKIRDirectLoweringFixture()
            let arena = fixture.kirArena
            var expected: [SymbolID] = []
            var existing: [SymbolID] = []
            // Define in reverse order to ensure probe ordering follows declaration policy, not symbol IDs.
            for (index, path) in paths.enumerated().reversed() {
                let fqName = path.map(fixture.interner.intern)
                let owner = fixture.symbols.define(
                    kind: .enumClass, name: fqName.last!, fqName: fqName,
                    declSite: sourceBacked ? makeRange() : nil, visibility: .public,
                    flags: [.expectDeclaration]
                )
                if existingCoverage >= 2 || (existingCoverage == 1 && index.isMultiple(of: 2)) {
                    _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
                    existing.append(owner)
                    if existingCoverage == 3 && index == 2 {
                        // Existing duplicate declarations are not repaired by this demand policy.
                        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
                        existing.append(owner)
                    }
                }
                let companionPath = path + ["Companion"]
                let companion = defineSemanticSymbol(in: fixture, kind: .object, fqName: companionPath)
                fixture.symbols.setCompanionObjectSymbol(companion, for: owner)
                let ownValues = defineSemanticSymbol(in: fixture, kind: .function, fqName: path + ["values"])
                let ownEntries = defineSemanticSymbol(in: fixture, kind: .property, fqName: path + ["entries"])
                let ownValueOf = defineSemanticSymbol(in: fixture, kind: .function, fqName: path + ["valueOf"])
                let companionEntries = defineSemanticSymbol(in: fixture, kind: .property, fqName: companionPath + ["entries"])
                let companionValueOf = defineSemanticSymbol(in: fixture, kind: .function, fqName: companionPath + ["valueOf"])
                let expr = ExprID(rawValue: Int32(index))
                switch route {
                case "values":
                    fixture.bindings.bindIdentifier(expr, symbol: ownValues)
                case "entries":
                    fixture.bindings.bindIdentifier(expr, symbol: ownEntries)
                case "valueOf":
                    fixture.bindings.bindCall(expr, binding: .init(
                        chosenCallee: ownValueOf, substitutedTypeArguments: [], parameterMapping: [:]
                    ))
                case "companionEntries":
                    fixture.bindings.bindIdentifier(expr, symbol: companionEntries)
                case "companionValueOf":
                    fixture.bindings.bindCall(expr, binding: .init(
                        chosenCallee: companionValueOf, substitutedTypeArguments: [], parameterMapping: [:]
                    ))
                case "type":
                    fixture.bindings.bindExprType(expr, type: fixture.types.make(.classType(ClassType(classSymbol: owner))))
                default:
                    break
                }
                let memoryModel = path == ["kotlin", "native", "MemoryModel"]
                if memoryModel ? ["values", "entries", "valueOf"].contains(route)
                    : sourceBacked && ["values", "companionEntries", "companionValueOf", "type"].contains(route)
                {
                    expected.append(owner)
                }
            }
            let module = KIRModule(files: [], arena: arena)
            try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(
                moduleName: "BundledEnumProbe", interner: fixture.interner, sema: fixture.sema
            ))
            let actual = arena.declarations.compactMap { declaration -> SymbolID? in
                guard case let .nominalType(nominal) = declaration else { return nil }
                return nominal.symbol
            }
            #expect(actual == existing + expected.reversed().filter { !existing.contains($0) },
                    "Unexpected probe policy for \(route)")
        }
    }
}

@Suite
struct EnumSelectedFunctionIdentityTests {
    @Test
    func synthesisPreservesExistingHelperAndNominalDeclarationOrder() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        func nominal(_ name: String, flags: SymbolFlags) -> SymbolID {
            let id = interner.intern(name)
            return symbols.define(kind: .class, name: id, fqName: [id], declSite: nil,
                                  visibility: .public, flags: flags)
        }
        let zulu = nominal("Zulu", flags: [.sealedType])
        let alpha = nominal("Alpha", flags: [.sealedType])
        let meter = nominal("Meter", flags: [.valueType])
        symbols.setValueClassUnderlyingType(types.intType, for: meter)
        let name = interner.intern("toString")
        let meterName = interner.intern("Meter")
        let helper = symbols.define(kind: .function, name: name, fqName: [meterName, name],
                                    declSite: nil, visibility: .public, flags: [.synthetic])
        symbols.setParentSymbol(meter, for: helper)
        let valueType = types.make(.classType(ClassType(classSymbol: meter)))
        let value = arena.appendExpr(.stringLiteral(interner.intern("existing")), type: types.stringType)
        let existingBody: [KIRInstruction] = [
            .constValue(result: value, value: .stringLiteral(interner.intern("existing"))),
            .returnValue(value),
        ]
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: zulu)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: meter)))
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: helper, name: name, params: [KIRParameter(symbol: SymbolID(rawValue: 700), type: valueType)],
            returnType: types.stringType, body: existingBody, isSuspend: false, isInline: false
        )))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: meter)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: alpha)))
        let module = KIRModule(files: [], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let functions = arena.declarations.compactMap(\.function)
        #expect(functions.filter { $0.symbol == helper }.count == 1)
        #expect(functions.first?.body == existingBody)
        #expect(functions.map { interner.resolve($0.name) } == [
            "toString", "Zulu$sealedSubtypeCount", "Alpha$sealedSubtypeCount",
        ])
    }

    @Test
    func selectedFunctionsNamedLikeEnumPropertiesSurviveBothLowerings() throws {
        let ctx = try kirContext(from: """
        package sample
        enum class E { A, B }
        class Holder {
            enum class Nested { A, B }
        }
        fun nestedEntry(): Holder.Nested = Holder.Nested.B
        fun E.name(): String = "user-name"
        fun E.ordinal(): Int = 123
        fun directName(): String = E.A.name()
        fun directOrdinal(): Int = E.B.ordinal()
        fun dynamicName(e: E): String = e.name()
        fun dynamicOrdinal(e: E): Int = e.ordinal()
        fun controlName(): String = E.B.name
        fun controlOrdinal(): Int = E.B.ordinal
        fun dynamicPropertyName(e: E): String = e.name
        fun dynamicPropertyOrdinal(e: E): Int = e.ordinal
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let name = try #require(sema.symbols.lookup(fqName: ["sample", "name"].map(ctx.interner.intern)))
        let ordinal = try #require(sema.symbols.lookup(fqName: ["sample", "ordinal"].map(ctx.interner.intern)))

        func checkSelectedCalls() throws {
            for (functionName, selected) in [
                ("directName", name), ("dynamicName", name),
                ("directOrdinal", ordinal), ("dynamicOrdinal", ordinal),
            ] {
                let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 1
                })
            }
            for functionName in ["controlName", "controlOrdinal", "dynamicPropertyName", "dynamicPropertyOrdinal"] {
                let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
                #expect(!function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == name || symbol == ordinal
                })
            }
        }

        try checkSelectedCalls()
        let nestedEntry = try #require(sema.symbols.lookup(fqName: ["sample", "Holder", "Nested", "B"].map(ctx.interner.intern)))
        let nestedFunction = try findKIRFunction(named: "nestedEntry", in: module, interner: ctx.interner)
        let reference = try #require(nestedFunction.body.compactMap { instruction -> KIRExprID? in
            guard case let .constValue(result, .symbolRef(symbol)) = instruction,
                  symbol == nestedEntry else { return nil }
            return result
        }.first)
        #expect(module.arena.expr(reference) == .symbolRef(nestedEntry))
        #expect(nestedFunction.body.contains {
            if case let .returnValue(value) = $0 { return value == reference }
            return false
        })
        let passContext = KIRContext(
            diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema
        )
        try DataEnumSealedSynthesisPass().run(module: module, ctx: passContext)
        try EnumNameAccessLoweringPass().run(module: module, ctx: passContext)
        try checkSelectedCalls()
    }

    @Test
    func enumGlobalsKeepExistingSlotsAndAppendInNominalEntryOrder() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        func enumWithEntries(_ name: String, names: [String]) -> (SymbolID, [SymbolID]) {
            let enumName = interner.intern(name)
            let owner = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName],
                                       declSite: nil, visibility: .public, flags: [])
            let enumType = types.make(.classType(ClassType(classSymbol: owner)))
            let entries = names.map { name in
                let nameID = interner.intern(name)
                let field = symbols.define(kind: .field, name: nameID, fqName: [enumName, nameID],
                                           declSite: nil, visibility: .public, flags: [.static])
                symbols.setParentSymbol(owner, for: field)
                symbols.setPropertyType(enumType, for: field)
                return field
            }
            return (owner, entries)
        }
        let (zulu, zuluEntries) = enumWithEntries("Zulu", names: ["One", "Two"])
        let (alpha, alphaEntries) = enumWithEntries("Alpha", names: ["One", "Two"])
        let otherName = interner.intern("SealedBetween")
        let other = symbols.define(kind: .class, name: otherName, fqName: [otherName],
                                   declSite: nil, visibility: .public, flags: [.sealedType])
        let globalName = interner.intern("unrelatedGlobal")
        let unrelated = symbols.define(kind: .field, name: globalName, fqName: [globalName],
                                       declSite: nil, visibility: .private, flags: [.static])
        let existingEntry = zuluEntries[0]
        _ = arena.appendDecl(.global(KIRGlobal(symbol: unrelated, type: types.stringType, isThreadLocal: true)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: zulu)))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: existingEntry, type: types.intType)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: other)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: alpha)))
        let module = KIRModule(files: [], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let globals = arena.declarations.compactMap { declaration -> KIRGlobal? in
            guard case let .global(global) = declaration else { return nil }
            return global
        }
        #expect(globals.map(\.symbol) == [unrelated] + zuluEntries + alphaEntries)
        #expect(globals.first?.type == types.stringType)
        #expect(globals.first?.isThreadLocal == true)
        #expect(globals.dropFirst().allSatisfy { $0.type == types.intType && !$0.isThreadLocal })
    }

}

extension EnumSelectedFunctionIdentityTests {
    @Test
    func nearestEnumAncestorWorksForEntriesAndProducerWithoutOverridingDeclaredReturnType() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        func define(_ name: String, kind: SymbolKind, parent: SymbolID? = nil, flags: SymbolFlags = []) -> SymbolID {
            let id = interner.intern(name)
            let path = parent.flatMap { symbols.symbol($0)?.fqName } ?? []
            let symbol = symbols.define(kind: kind, name: id, fqName: path + [id], declSite: nil, visibility: .public, flags: flags)
            if let parent { symbols.setParentSymbol(parent, for: symbol) }
            return symbol
        }
        let outer = define("Outer", kind: .enumClass)
        let inner = define("Inner", kind: .enumClass, parent: outer)
        let companion = define("Companion", kind: .object, parent: inner)
        let other = define("Other", kind: .class)
        let outerGetter = define("entries$get", kind: .function, parent: outer)
        let innerGetter = define("entries$get", kind: .function, parent: inner)
        let toString = define("toString", kind: .function, parent: inner)
        let outerString = define("toString", kind: .function, parent: outer)
        let direct = define("entries", kind: .property, parent: outer, flags: [.synthetic])
        let nested = define("entries", kind: .property, parent: companion, flags: [.synthetic])
        let foreign = define("entries", kind: .property, parent: other, flags: [.synthetic])
        for (property, getter) in [(direct, outerGetter), (nested, innerGetter)] {
            symbols.setPropertyType(types.anyType, for: property)
            symbols.insertFlags([.synthetic, .static], for: getter)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.anyType), for: getter)
        }
        let producer = define("produce", kind: .function, parent: companion)
        let nonenumReturn = define("number", kind: .function, parent: companion)
        let enumReturn = define("otherEnum", kind: .function, parent: other)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: nonenumReturn)
        let outerType = types.make(.classType(ClassType(classSymbol: outer)))
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: outerType), for: enumReturn)
        let missing = SymbolID(rawValue: Int32.max)
        let arena = KIRArena()
        let entriesName = interner.intern("entries")
        let conversion = LoweringTestRuntime.callee("any_member_to_string", interner: interner)
        var body: [KIRInstruction] = []
        var expected: [(KIRExprID, SymbolID?)] = []
        for (property, getter) in [(direct, outerGetter), (nested, innerGetter), (foreign, foreign)] {
            let result = arena.appendTemporary(type: types.anyType)
            body.append(.call(symbol: property, callee: entriesName, arguments: [], result: result, canThrow: false))
            expected.append((result, getter))
        }
        let producers: [(SymbolID, SymbolID?)] = [(producer, toString), (inner, toString), (other, nil),
                                                   (missing, nil), (nonenumReturn, nil), (enumReturn, outerString)]
        for (selected, target) in producers {
            let value = arena.appendTemporary()
            let result = arena.appendTemporary(type: types.stringType)
            body.append(.call(symbol: selected, callee: interner.intern("produce"), arguments: [], result: value, canThrow: false))
            body.append(.call(callee: conversion, arguments: [value], result: result, canThrow: false))
            expected.append((result, target))
        }
        let decl = arena.appendDecl(.function(KIRFunction(symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"),
            params: [], returnType: types.unitType, body: body + [.returnUnit], isSuspend: false, isInline: false)))
        let module = KIRModule(files: [], arena: arena)
        let context = makeKIRContext(interner: interner, sema: sema)
        try EnumEntriesLoweringPass().run(module: module, ctx: context)
        try EnumNameAccessLoweringPass().run(module: module, ctx: context)
        let lowered = try #require(arena.decl(decl)?.function)
        let calls = loweringCalls(in: lowered.body)
        for (result, target) in expected {
            let call = try #require(calls.first { $0.result == result })
            #expect(call.symbol == target)
        }
    }
}

extension EnumSelectedFunctionIdentityTests {
    @Test(arguments: ["ordinary", "paired", "imported", "unlinked"], [false, true])
    func expectEnumEntryRewritePreservesRegisteredOwnerAndReadRecording(
        mode: String, recording: Bool
    ) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let name = interner.intern("E")
        let entryName = interner.intern("A")
        let ownerFlags: SymbolFlags = mode == "ordinary" ? [] :
            (mode == "imported" ? [.expectDeclaration, .importedLibrary] : [.expectDeclaration])
        let owner = symbols.define(kind: .enumClass, name: name, fqName: [name],
                                   declSite: nil, visibility: .public, flags: ownerFlags)
        let entry = symbols.define(kind: .field, name: entryName, fqName: [name, entryName],
                                   declSite: nil, visibility: .public, flags: ownerFlags)
        symbols.setParentSymbol(owner, for: entry)
        let oldType = types.make(.classType(ClassType(classSymbol: owner)))
        symbols.setPropertyType(oldType, for: entry)
        var selected = entry
        var selectedType = oldType
        if mode == "paired" || mode == "imported" {
            let actualOwner = symbols.define(kind: .enumClass, name: name, fqName: [name],
                                             declSite: nil, visibility: .public, flags: [.actualDeclaration])
            selected = symbols.define(kind: .field, name: entryName, fqName: [name, entryName],
                                      declSite: nil, visibility: .public, flags: [.actualDeclaration])
            try #require(actualOwner != owner && selected != entry)
            symbols.setParentSymbol(actualOwner, for: selected)
            selectedType = types.make(.classType(ClassType(classSymbol: actualOwner)))
            symbols.setPropertyType(selectedType, for: selected)
            symbols.setExpectActualLink(expect: owner, actual: actualOwner)
        }
        var materializations: [SymbolID] = []
        if mode == "imported" || mode == "ordinary" {
            symbols.setLazyImportedMetadataLoader(lazyShells: [owner, entry]) {
                materializations.append($0)
            }
        }
        let arena = KIRArena()
        let ref = arena.appendExpr(.symbolRef(entry), type: oldType)
        let loaded = arena.appendTemporary(type: oldType)
        let unknown = SymbolID(rawValue: 99999)
        let unrelated = arena.appendExpr(.symbolRef(unknown), type: types.intType)
        let body: [KIRInstruction] = [
            .constValue(result: ref, value: .symbolRef(entry)),
            .loadGlobal(result: loaded, symbol: entry),
            .storeGlobal(value: loaded, symbol: entry),
            .constValue(result: unrelated, value: .symbolRef(unknown)),
            .returnUnit,
        ]
        let locations = body.map { _ in Optional(makeRange()) }
        let decl = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"),
            params: [], returnType: types.unitType, body: body, isSuspend: false, isInline: false,
            instructionLocations: locations
        )))
        let module = KIRModule(files: [], arena: arena)
        let pass = DataEnumSealedSynthesisPass()
        if recording {
            let (_, reads) = symbols.collectOverloadReads {
                pass.rewriteExpectEnumEntryReferences(module: module, sema: sema)
            }
            #expect(reads.symbolVersions[entry] != nil)
            #expect(reads.symbolVersions[owner] != nil)
            #expect(reads.symbolVersions[unknown] != nil)
        } else {
            pass.rewriteExpectEnumEntryReferences(module: module, sema: sema)
        }
        #expect(arena.expr(ref) == .symbolRef(selected))
        #expect(arena.exprType(ref) == selectedType)
        #expect(arena.exprType(loaded) == selectedType)
        #expect(arena.expr(unrelated) == .symbolRef(unknown))
        let function = try #require(arena.decl(decl)?.function)
        #expect(function.body == [
            .constValue(result: ref, value: .symbolRef(selected)),
            .loadGlobal(result: loaded, symbol: selected),
            .storeGlobal(value: loaded, symbol: selected),
            .constValue(result: unrelated, value: .symbolRef(unknown)),
            .returnUnit,
        ])
        #expect(function.instructionLocations == locations)
        // The actual field type query still follows the existing lazy loader.
        #expect(materializations == (mode == "imported" ? [selected] : []))
    }
}
