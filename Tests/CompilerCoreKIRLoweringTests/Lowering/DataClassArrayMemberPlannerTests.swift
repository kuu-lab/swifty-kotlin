#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SyntheticDataMemberSelectionTests {
    @Test(arguments: [false, true])
    func syntheticDataMemberLookupKeepsFirstFlaggedDeclaration(existingToString: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let marker = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["pkg", "Marker"])
        var expected: [SymbolID] = []
        var preservedBody: [KIRInstruction] = []
        var preserved: SymbolID?
        for (name, flags, members) in [
            ("Data", SymbolFlags.dataType, ["copy", "hashCode", "toString", "equals"]),
            ("Value", SymbolFlags.valueType, ["toString", "equals", "hashCode"]),
        ] {
            let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", name], flags: flags)
            if flags.contains(.valueType) {
                fixture.symbols.setValueClassUnderlyingType(fixture.types.intType, for: owner)
                fixture.symbols.setDirectSupertypes([marker], for: owner)
            }
            _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
            for member in members {
                let path = ["pkg", name, member]
                let ordinary = defineSemanticSymbol(in: fixture, kind: .function, fqName: path)
                let selected = defineSemanticSymbol(in: fixture, kind: .function, fqName: path, flags: [.synthetic])
                let later = defineSemanticSymbol(in: fixture, kind: .function, fqName: path, flags: [.synthetic])
                try #require(Set([ordinary, selected, later]).count == 3)
                if existingToString && name == "Data" && member == "toString" {
                    preserved = selected
                    let text = fixture.interner.intern("existing")
                    let result = arena.appendExpr(.stringLiteral(text), type: fixture.types.stringType)
                    preservedBody = [.constValue(result: result, value: .stringLiteral(text)), .returnValue(result)]
                    let receiverType = fixture.types.make(.classType(ClassType(classSymbol: owner)))
                    let receiver = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: path + ["self"])
                    fixture.symbols.setFunctionSignature(FunctionSignature(
                        receiverType: receiverType, parameterTypes: [], returnType: fixture.types.stringType
                    ), for: selected)
                    _ = arena.appendDecl(.function(KIRFunction(
                        symbol: selected, name: fixture.interner.intern(member),
                        params: [KIRParameter(symbol: receiver, type: receiverType)],
                        returnType: fixture.types.stringType, body: preservedBody, isSuspend: false, isInline: false
                    )))
                } else {
                    expected.append(selected)
                }
            }
        }
        let ordinaryOnly = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "OrdinaryOnly"], flags: [.dataType])
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: ordinaryOnly)))
        for member in ["copy", "hashCode", "toString", "equals"] {
            _ = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "OrdinaryOnly", member])
        }

        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(
            moduleName: "SyntheticMemberSelection", interner: fixture.interner, sema: fixture.sema
        ))
        let functions = arena.declarations.compactMap(\.function)
        if let preserved {
            #expect(functions.first?.symbol == preserved)
            #expect(functions.first?.body == preservedBody)
        }
        #expect(functions.map(\.symbol) == (preserved.map { [$0] } ?? []) + expected)
    }
}

extension LoweringPassRegressionTests {
    @Test(arguments: [true, false])
    func componentSynthesisRetainsBackingFieldPriorityAndMissingFieldAbort(hasLayout: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ownerName = interner.intern("Record")
        let owner = symbols.define(kind: .class, name: ownerName, fqName: [ownerName], declSite: nil, visibility: .public, flags: [.dataType])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner)))
        func child(_ name: String, kind: SymbolKind, parent: SymbolID, flags: SymbolFlags = []) -> SymbolID {
            let id = interner.intern(name)
            let base = symbols.symbol(parent)?.fqName ?? [ownerName]
            let symbol = symbols.define(kind: kind, name: id, fqName: base + [id], declSite: nil, visibility: .public, flags: flags)
            symbols.setParentSymbol(parent, for: symbol)
            return symbol
        }
        let constructor = child("<init>", kind: .constructor, parent: owner)
        let params = (1...4).map { child("p\($0)", kind: .valueParameter, parent: constructor) }
        symbols.setFunctionSignature(FunctionSignature(receiverType: ownerType,
            parameterTypes: Array(repeating: types.intType, count: params.count), returnType: ownerType,
            valueParameterSymbols: params), for: constructor)
        let properties = (1...3).map { child("p\($0)", kind: .property, parent: owner) }
        for property in properties { symbols.setPropertyType(types.intType, for: property) }
        let backing1 = child("backing1", kind: .backingField, parent: owner)
        let backing2 = child("backing2", kind: .backingField, parent: owner)
        symbols.setBackingFieldSymbol(backing1, for: properties[0])
        symbols.setBackingFieldSymbol(backing2, for: properties[1])
        if hasLayout {
            symbols.setNominalLayout(NominalLayout(objectHeaderWords: 2, instanceFieldCount: 3, instanceSizeWords: 8,
                fieldOffsets: [backing1: 3, properties[0]: 4, properties[1]: 7],
                vtableSlots: [:], itableSlots: [:], superClass: nil), for: owner)
        }
        let components = (1...6).map { child("component\($0)", kind: .function, parent: owner, flags: [.synthetic]) }
        for component in components {
            symbols.setFunctionSignature(FunctionSignature(receiverType: ownerType, parameterTypes: [], returnType: types.intType), for: component)
        }
        let arena = KIRArena()
        let nominal = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
        let retainedValue = arena.appendExpr(.intLiteral(42), type: types.intType)
        let retainedBody: [KIRInstruction] = [.constValue(result: retainedValue, value: .intLiteral(42)), .returnValue(retainedValue)]
        let retained = arena.appendDecl(.function(KIRFunction(symbol: components[5], name: interner.intern("component6"),
            params: [], returnType: types.intType, body: retainedBody, isSuspend: false, isInline: false)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [nominal, retained])], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let functions = findAllKIRFunctions(in: module)
        #expect(functions.filter { $0.symbol == components[5] }.map(\.body) == [retainedBody])
        for (index, component) in components.prefix(5).enumerated() {
            let fn = try #require(functions.first { $0.symbol == component })
            #expect(fn.params.count == 1 && fn.params.first?.type == ownerType)
            #expect(fn.returnType == types.intType)
            let calls = loweringCalls(in: fn.body)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let result = try #require(call.result)
            #expect(fn.body.last == .returnValue(result))
            #expect(arena.exprType(result) == types.intType && !call.canThrow)
            if hasLayout && index < 2 {
                #expect(call.callee == LoweringTestRuntime.callee("array_get_inbounds", interner: interner))
                #expect(call.arguments.count == 2)
                if call.arguments.count == 2 {
                    #expect(arena.expr(call.arguments[0]) == fn.params.first.map { KIRExprKind.symbolRef($0.symbol) })
                    #expect(arena.expr(call.arguments[1]) == .intLiteral(index == 0 ? 3 : 7))
                }
            } else {
                #expect(call.callee == LoweringTestRuntime.callee("abort_unreachable", interner: interner))
                #expect(call.arguments.isEmpty)
            }
        }
    }
}

extension LoweringPassRegressionTests {

    @Test(arguments: ["object", "class", "annotation"])
    func syntheticEqualsKeepsIdentityAndAnnotationRoutes(ownerKind: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let kind: SymbolKind = ownerKind == "object" ? .object : ownerKind == "class" ? .class : .annotationClass
        let ownerID = defineSemanticSymbol(in: fixture, kind: kind, fqName: ["Owner"])
        let owner = try #require(fixture.symbols.symbol(ownerID))
        let equals = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Owner", "equals"], flags: [.synthetic])
        let module = KIRModule(files: [], arena: fixture.kirArena)
        let pass = DataEnumSealedSynthesisPass()
        func synthesize(objectRoute: Bool, existing: Set<SymbolID>) {
            if objectRoute {
                pass.appendSyntheticDataObjectEqualsIfNeeded(
                    owner: owner, existingSymbol: equals, module: module, sema: fixture.sema,
                    existingFunctionSymbols: existing, interner: fixture.interner
                )
            } else {
                pass.appendSyntheticDataClassEqualsIfNeeded(
                    owner: owner, properties: [], existingSymbol: equals, module: module,
                    sema: fixture.sema, existingFunctionSymbols: existing, interner: fixture.interner
                )
            }
        }
        synthesize(objectRoute: ownerKind != "object", existing: [])
        synthesize(objectRoute: ownerKind == "object", existing: [equals])
        #expect(module.arena.function(for: equals) == nil)
        synthesize(objectRoute: ownerKind == "object", existing: [])
        let function = try #require(module.arena.function(for: equals))
        let signature = try #require(fixture.symbols.functionSignature(for: equals))
        try #require(function.params.count == 2)
        #expect(signature.receiverType == function.params[0].type)
        #expect(signature.valueParameterSymbols == [function.params[1].symbol])
        #expect(signature.parameterTypes == [fixture.types.nullableAnyType])
        #expect(signature.returnType == fixture.types.booleanType && function.returnType == signature.returnType)
        let calls = kirCalls(in: function.body)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        if ownerKind == "annotation" {
            #expect(calls.contains { $0.callee == runtime("op_is") })
            #expect(!calls.contains { $0.callee == runtime("op_eq") })
        } else {
            let equal = try #require(calls.first { $0.callee == runtime("op_eq") })
            try #require(equal.arguments.count == 2)
            #expect(module.arena.expr(equal.arguments[0]) == .symbolRef(function.params[0].symbol))
            #expect(module.arena.expr(equal.arguments[1]) == .symbolRef(function.params[1].symbol))
            #expect(!equal.canThrow && equal.thrownResult == nil)
            let result = try #require(equal.result)
            #expect(module.arena.exprType(result) == fixture.types.booleanType)
            #expect(function.body.last == .returnValue(result))
        }
    }

    @Test
    func dataClassArrayMemberPlanSelectsExactOverloadAndAnnotationRoute() throws {
        let array = SymbolID(rawValue: 10)
        let other = SymbolID(rawValue: 20)
        let cases: [(Bool, Bool, [SymbolID], LeanDataClassArrayMemberPlanner.Route, UInt64)] = [
            (false, true, [other, array, array], .contentExtension, 1),
            (false, true, [array, other], .contentExtension, 0),
            (true, true, [array], .annotationArray, .max),
            (false, true, [other], .fallback, .max),
            (false, false, [array], .fallback, .max),
        ]
        for (annotation, arrayLike, candidates, route, index) in cases {
            let result = try #require(LeanDataClassArrayMemberPlanner.decision(
                isAnnotationClass: annotation, isArrayLike: arrayLike,
                arrayClassSymbol: array, candidateReceiverClassSymbols: candidates
            ))
            #expect(result.route == route)
            #expect(result.candidateIndex == index)
        }
    }

    @Test(arguments: [false, true])
    func syntheticStringRenderingPreservesBuilderAndAnnotationQuoteOrder(annotation: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let ownerID = defineSemanticSymbol(in: fixture, kind: annotation ? .annotationClass : .class, fqName: ["Owner"])
        let owner = try #require(fixture.symbols.symbol(ownerID))
        let nameID = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["Owner", "name"])
        let letterID = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["Owner", "letter"])
        let properties = [try #require(fixture.symbols.symbol(nameID)), try #require(fixture.symbols.symbol(letterID))]
        fixture.symbols.setParentSymbol(ownerID, for: nameID)
        fixture.symbols.setParentSymbol(ownerID, for: letterID)
        fixture.symbols.setPropertyType(fixture.types.stringType, for: nameID)
        fixture.symbols.setPropertyType(fixture.types.charType, for: letterID)
        fixture.symbols.setNominalLayout(
            NominalLayout(objectHeaderWords: 2, instanceFieldCount: 2, instanceSizeWords: 4,
                          fieldOffsets: [nameID: 2, letterID: 3], vtableSlots: [:], itableSlots: [:],
                          vtableSize: 0, itableSize: 0, superClass: nil),
            for: ownerID
        )
        let symbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Owner", "toString"], flags: [.synthetic])
        let module = KIRModule(files: [], arena: fixture.kirArena)
        let interner = fixture.interner
        DataEnumSealedSynthesisPass().appendSyntheticDataClassToStringIfNeeded(
            name: interner.intern("toString"), owner: owner, properties: properties, existingSymbol: symbol,
            module: module, sema: fixture.sema, existingFunctionSymbols: [], interner: interner
        )
        let function = try #require(module.arena.function(for: symbol))
        let calls = kirCalls(in: function.body)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: interner)
        }
        let creation = try #require(calls.first { $0.callee == runtime("string_builder_new_from_string_flat") })
        let builder = try #require(creation.result)
        let appendCalls = calls.filter { $0.callee == runtime("string_builder_append_obj") }
        try #require(appendCalls.allSatisfy { $0.arguments.count == 2 })
        #expect(appendCalls.allSatisfy { $0.arguments[0] == builder && $0.result == builder && !$0.canThrow })
        var literals: [KIRExprID: String] = [:]
        for case let .constValue(result, .stringLiteral(value)) in function.body {
            literals[result] = interner.resolve(value)
        }
        let appendedLiterals = appendCalls.compactMap { literals[$0.arguments[1]] }
        let expected = annotation
            ? ["name=", "\"", "\"", ", letter=", "'", "'", "name=", ", letter=", ")"]
            : ["name=", ", letter=", ")"]
        #expect(appendedLiterals == expected)
        let flagCalls = calls.filter { $0.callee == runtime("annotation_reflection_materialized") }
        #expect(flagCalls.count == (annotation ? 1 : 0))
        if annotation {
            let flag = try #require(flagCalls.first?.result)
            #expect(function.body.contains { instruction in
                guard case let .jumpIfEqual(lhs, rhs, _) = instruction, lhs == flag else { return false }
                return module.arena.expr(rhs) == .intLiteral(0)
            })
        }
        let finish = try #require(calls.first { $0.callee == runtime("string_builder_toString") })
        #expect(finish.arguments == [builder] && appendCalls.allSatisfy { creation.index < $0.index && $0.index < finish.index })
        let result = try #require(finish.result)
        #expect(function.body.last == .returnValue(result))
    }

    @Test
    func synthesizedArrayMembersUsePlannedKIRRoutes() throws {
        let source = """
        data class PrimitiveArrays(val values: IntArray, val nullable: IntArray?)
        data class GenericArrays<T>(val values: Array<T>, val nullable: Array<T>?)
        annotation class AnnotationArrays(val values: IntArray, val names: Array<String>)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], moduleName: "DataClassArrayMemberPlan", emit: .kirDump, includeStdlib: true
            )
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError)

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let kotlin = ctx.interner.intern("kotlin")
            let collections = ctx.interner.intern("collections")

            func syntheticMethod(owner: String, method: String) throws -> KIRFunction {
                let ownerName = ctx.interner.intern(owner)
                let methodName = ctx.interner.intern(method)
                let symbol = try #require(
                    sema.symbols.lookupAll(fqName: [ownerName, methodName]).first {
                        sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
                    },
                    "Expected synthesized \(owner).\(method)"
                )
                return try #require(findAllKIRFunctions(in: module).first { $0.symbol == symbol })
            }

            func calls(in function: KIRFunction) -> [(symbol: SymbolID?, callee: String)] {
                function.body.compactMap { instruction in
                    guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return nil }
                    return (symbol, ctx.interner.resolve(callee))
                }
            }

            func arrayExtensionCalls(in function: KIRFunction, member: String) -> [SymbolID] {
                let fqName = [kotlin, collections, ctx.interner.intern(member)]
                return calls(in: function).compactMap { call in
                    guard let symbol = call.symbol, sema.symbols.symbol(symbol)?.fqName == fqName else { return nil }
                    return symbol
                }
            }

            func receiverClassSymbols(of symbols: [SymbolID]) throws -> Set<SymbolID> {
                var result: Set<SymbolID> = []
                for symbol in symbols {
                    let signature = try #require(sema.symbols.functionSignature(for: symbol))
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(receiver) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)) else {
                        Issue.record("Expected an array class receiver for \(symbol)")
                        continue
                    }
                    result.insert(receiver.classSymbol)
                }
                return result
            }

            let intArraySymbol = try #require(
                sema.symbols.lookupAll(fqName: [kotlin, ctx.interner.intern("IntArray")]).first
            )
            let genericArraySymbol = try #require(
                sema.symbols.lookupAll(fqName: [kotlin, ctx.interner.intern("Array")]).first
            )

            for (owner, expectedReceiver) in [
                ("PrimitiveArrays", intArraySymbol),
                ("GenericArrays", genericArraySymbol),
            ] {
                for (method, extensionName) in [("hashCode", "contentHashCode"), ("toString", "contentToString")] {
                    let function = try syntheticMethod(owner: owner, method: method)
                    let extensionSymbols = arrayExtensionCalls(in: function, member: extensionName)
                    #expect(extensionSymbols.count == 2, "\(owner).\(method) must route both nullable and non-null arrays")
                    #expect(try receiverClassSymbols(of: extensionSymbols) == [expectedReceiver])
                }
            }

            let annotationHashCalls = calls(in: try syntheticMethod(owner: "AnnotationArrays", method: "hashCode"))
            #expect(annotationHashCalls.filter { $0.callee == "__kk_array_contentDeepHashCode" }.count == 2)
            #expect(arrayExtensionCalls(
                in: try syntheticMethod(owner: "AnnotationArrays", method: "hashCode"),
                member: "contentHashCode"
            ).isEmpty)

            let annotationToStringCalls = calls(in: try syntheticMethod(owner: "AnnotationArrays", method: "toString"))
            #expect(annotationToStringCalls.filter { $0.callee == "__kk_array_contentDeepToString" }.count == 2)
            #expect(annotationToStringCalls.filter { $0.callee == "__kk_annotation_proxy_array_to_string" }.count == 2)
            #expect(arrayExtensionCalls(
                in: try syntheticMethod(owner: "AnnotationArrays", method: "toString"),
                member: "contentToString"
            ).isEmpty)
        }
    }

    @Test
    func constructorPropertyInventoriesPreserveTiesAndFirstStoredMembers() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let symbols = fixture.symbols
        let interner = fixture.interner
        let ownerName = interner.intern("Inventory")
        let ownerSite = makeRange(start: 20, end: 21)
        let owner = symbols.define(
            kind: .class, name: ownerName, fqName: [ownerName],
            declSite: ownerSite, visibility: .public
        )
        let constructorName = interner.intern("<init>")
        func constructor(site: SourceRange?, tag: String, params: [String]) -> SymbolID {
            let id = symbols.define(
                kind: .constructor, name: constructorName, fqName: [ownerName, constructorName],
                declSite: site, visibility: .public
            )
            symbols.setParentSymbol(owner, for: id)
            let valueParams = params.map { name -> SymbolID in
                if name == "missingSymbol" { return .invalid }
                return defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["Inventory", tag, name])
            }
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: Array(repeating: fixture.types.intType, count: params.count),
                returnType: fixture.types.unitType, valueParameterSymbols: valueParams
            ), for: id)
            return id
        }
        let parameterNames = ["same", "extensionFirst", "missingProperty", "missingSymbol"]
        _ = constructor(site: nil, tag: "nil", params: [])
        _ = constructor(site: makeRange(start: 30, end: 31), tag: "late", params: [])
        let earliest = constructor(site: makeRange(start: 10, end: 11), tag: "firstTie", params: parameterNames)
        let laterTie = constructor(site: makeRange(start: 10, end: 11), tag: "secondTie", params: [])
        let exact = constructor(site: ownerSite, tag: "exact", params: parameterNames)
        let exactLater = constructor(site: ownerSite, tag: "exactLater", params: [])
        try #require(earliest != laterTie && exact != exactLater)

        func property(_ name: String, flags: SymbolFlags = [], isExtension: Bool = false) -> SymbolID {
            let nameID = interner.intern(name)
            let id = symbols.define(
                kind: .property, name: nameID, fqName: [ownerName, nameID],
                declSite: nil, visibility: .public, flags: flags, isExtensionProperty: isExtension
            )
            symbols.setParentSymbol(owner, for: id)
            if isExtension {
                symbols.setExtensionPropertyReceiverType(fixture.types.intType, for: id)
            }
            return id
        }
        let synthetic = property("same", flags: [.synthetic, .static])
        let ordinary = property("same")
        let syntheticLater = property("same", flags: [.synthetic, .static])
        let extensionMember = property("extensionFirst", isExtension: true)
        let stored = property("extensionFirst")
        try #require(Set([synthetic, ordinary, syntheticLater, extensionMember, stored]).count == 5)
        let ownerInfo = try #require(symbols.symbol(owner))
        let pass = DataEnumSealedSynthesisPass()
        #expect(pass.primaryConstructorSymbol(owner: ownerInfo, symbols: symbols)?.id == earliest)
        #expect(pass.dataClassPropertySymbols(owner: ownerInfo, symbols: symbols).map(\.id) == [ordinary, stored])
        #expect(pass.primaryConstructorPropertySymbols(owner: ownerInfo, sema: fixture.sema).map { $0?.id }
            == [synthetic, stored, nil, nil])
    }
}
#endif
