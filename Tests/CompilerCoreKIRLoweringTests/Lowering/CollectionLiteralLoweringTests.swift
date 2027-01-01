#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionLiteralLoweringTests {
    @Test(arguments: ["empty", "capacity", "copy"], [false, true])
    func sourceArrayListConstructorsExcludeAllocatedReceiver(kind: String, capturesThrown: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let ownerName = ["kotlin", "collections", "ArrayList"].map(interner.intern)
        let owner = symbols.define(kind: .class, name: ownerName[2], fqName: ownerName,
                                   declSite: nil, visibility: .public, flags: [])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let receiver = arena.appendTemporary(type: ownerType)
        let result = arena.appendTemporary(type: ownerType)
        let constructor = symbols.define(kind: .constructor, name: interner.intern("<init>"),
                                         fqName: ownerName + [interner.intern("<init>")],
                                         declSite: nil, visibility: .public, flags: [])
        symbols.setParentSymbol(owner, for: constructor)
        let argumentType: TypeID
        if kind == "copy" {
            let name = ["kotlin", "collections", "Collection"].map(interner.intern)
            let collection = symbols.define(kind: .interface, name: name[2], fqName: name,
                                            declSite: nil, visibility: .public, flags: [])
            argumentType = types.make(.classType(ClassType(classSymbol: collection, args: [], nullability: .nonNull)))
        } else { argumentType = types.intType }
        let argument = arena.appendTemporary(type: argumentType)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: kind == "empty" ? [] : [argumentType], returnType: ownerType
        ), for: constructor)
        let thrown = capturesThrown ? arena.appendTemporary(type: types.nullableAnyType) : nil
        let (module, declID) = makeModule(body: [
            .call(symbol: constructor, callee: interner.intern("<init>"),
                  arguments: kind == "empty" ? [receiver] : [receiver, argument],
                  result: result, canThrow: true, thrownResult: thrown),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let call = try #require(loweringCalls(in: bodyInDecl(declID, module: module)).first {
            $0.result == result
        })
        if kind != "empty" { #expect(call.arguments == [argument]) }
        #expect(!call.arguments.contains(receiver))
        if kind == "copy" {
            #expect(interner.resolve(call.callee) == "__kk_collection_toArrayList")
            #expect(call.canThrow)
            #expect(call.thrownResult == thrown)
        }
    }

    @Test(arguments: ["HashMap", "LinkedHashMap"], ["subtype", "map", "bounded", "unbounded", "capacity", "unrelated"])
    func mapConstructorsCopyOnlyMapArguments(name: String, source: String) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        func nominal(_ symbol: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let map = defineNominalSymbol(name: "Map", interner: interner, symbols: symbols)
        let owner = defineNominalSymbol(name: name, interner: interner, symbols: symbols)
        let argumentType: TypeID
        switch source {
        case "subtype":
            let base = defineNominalSymbol(name: "AbstractMap", interner: interner, symbols: symbols)
            let user = defineNominalSymbol(
                name: "Fixed", interner: interner, symbols: symbols, fqNameComponents: ["user", "Fixed"]
            )
            types.setNominalDirectSupertypes([map], for: base)
            types.setNominalDirectSupertypes([base], for: user)
            argumentType = nominal(user)
        case "map":
            argumentType = nominal(map)
        case "bounded", "unbounded":
            types.symbolTable = symbols
            let parameter = symbols.define(
                kind: .typeParameter, name: interner.intern("M"), fqName: ["user", "M"].map(interner.intern),
                declSite: nil, visibility: .public, flags: []
            )
            if source == "bounded" {
                let bound = types.make(.classType(ClassType(
                    classSymbol: map, args: [.invariant(types.stringType), .invariant(types.intType)], nullability: .nonNull
                )))
                symbols.setTypeParameterUpperBounds([bound], for: parameter)
            }
            argumentType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        case "capacity":
            argumentType = types.intType
        default:
            argumentType = nominal(defineNominalSymbol(
                name: "Map", interner: interner, symbols: symbols, fqNameComponents: ["user", "Map"]
            ))
        }
        let argument = arena.appendTemporary(type: argumentType)
        let result = arena.appendTemporary(type: nominal(owner))
        let thrown = arena.appendTemporary(type: types.nullableAnyType)
        let (module, declID) = makeModule(body: [
            .call(callee: interner.intern(name), arguments: [argument], result: result, canThrow: true, thrownResult: thrown),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let body = bodyInDecl(declID, module: module)
        let factory = try loweringRuntimeABI(name == "HashMap" ? "hash_map_of" : "linked_hash_map_of")
        let allocation = try requireLoweringRuntimeCall(factory, in: body, interner: interner)
        #expect(allocation.result == result)
        let putAll = try loweringRuntimeABI("mutable_map_putAll")
        if source == "subtype" || source == "map" || source == "bounded" {
            let copy = try requireLoweringRuntimeCall(putAll, in: body, interner: interner)
            #expect(copy.arguments == [result, argument])
            #expect(copy.thrownResult == thrown)
        } else {
            #expect(!loweringCalls(in: body).contains { $0.callee == interner.intern(putAll.name) })
        }
    }

    @Test(arguments: [false, true])
    func treeSetCollectionFactoryPreservesThrownResult(sorted: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let ownerName = ["java", "util", "TreeSet"].map(interner.intern)
        let owner = symbols.define(kind: .class, name: ownerName[2], fqName: ownerName,
                                   declSite: nil, visibility: .public, flags: [])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let collectionName = (sorted ? ["java", "util", "SortedSet"] : ["kotlin", "collections", "Collection"]).map(interner.intern)
        let collection = symbols.define(kind: .interface, name: collectionName[2], fqName: collectionName,
                                        declSite: nil, visibility: .public, flags: [])
        let collectionType = types.make(.classType(ClassType(classSymbol: collection, args: [], nullability: .nonNull)))
        let constructor = symbols.define(kind: .constructor, name: interner.intern("<init>"),
                                         fqName: ownerName + [interner.intern("<init>")],
                                         declSite: nil, visibility: .public, flags: [])
        symbols.setParentSymbol(owner, for: constructor)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [collectionType], returnType: ownerType), for: constructor)
        let receiver = arena.appendTemporary(type: ownerType)
        let argument = arena.appendTemporary(type: collectionType)
        let result = arena.appendTemporary(type: ownerType)
        let thrown = arena.appendTemporary(type: nil)
        let (module, declID) = makeModule(body: [
            .call(symbol: constructor, callee: interner.intern("TreeSet"), arguments: [receiver, argument],
                  result: result, canThrow: true, thrownResult: thrown),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        var found = false
        for instruction in bodyInDecl(declID, module: module) {
            guard case let .call(_, callee, arguments, callResult, canThrow, thrownResult, _, _) = instruction,
                  interner.resolve(callee) == (sorted ? "__kk_tree_set_new_sorted_set" : "__kk_tree_set_new_collection") else { continue }
            found = true
            #expect(arguments == [argument])
            #expect(callResult == result)
            #expect(canThrow)
            #expect(thrownResult == thrown)
        }
        #expect(found)
    }

    @Test(arguments: [false, true])
    func treeMapFactoryPreservesThrownResult(sorted: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let ownerName = ["java", "util", "TreeMap"].map(interner.intern)
        let owner = symbols.define(kind: .class, name: ownerName[2], fqName: ownerName,
                                   declSite: nil, visibility: .public, flags: [])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let collectionName = (sorted ? ["java", "util", "SortedMap"] : ["kotlin", "collections", "Map"]).map(interner.intern)
        let collection = symbols.define(kind: .interface, name: collectionName[2], fqName: collectionName,
                                        declSite: nil, visibility: .public, flags: [])
        let collectionType = types.make(.classType(ClassType(classSymbol: collection, args: [], nullability: .nonNull)))
        let constructor = symbols.define(kind: .constructor, name: interner.intern("<init>"),
                                         fqName: ownerName + [interner.intern("<init>")],
                                         declSite: nil, visibility: .public, flags: [])
        symbols.setParentSymbol(owner, for: constructor)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [collectionType], returnType: ownerType), for: constructor)
        let receiver = arena.appendTemporary(type: ownerType)
        let argument = arena.appendTemporary(type: collectionType)
        let result = arena.appendTemporary(type: ownerType)
        let thrown = arena.appendTemporary(type: nil)
        let (module, declID) = makeModule(body: [
            .call(symbol: constructor, callee: interner.intern("TreeMap"), arguments: [receiver, argument],
                  result: result, canThrow: true, thrownResult: thrown),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        var found = false
        for instruction in bodyInDecl(declID, module: module) {
            guard case let .call(_, callee, arguments, callResult, canThrow, thrownResult, _, _) = instruction,
                  interner.resolve(callee) == (sorted ? "__kk_tree_map_new_sorted_map" : "__kk_tree_map_new_map") else { continue }
            found = true
            #expect(arguments == [argument])
            #expect(callResult == result)
            #expect(canThrow)
            #expect(thrownResult == thrown)
        }
        #expect(found)
    }

    /// KUU-1939: known bare names must not replace a resolved user constructor.
    @Test(arguments: ["HashSet", "LinkedHashSet", "HashMap", "LinkedHashMap"], [false, true])
    func userCollectionConstructorsKeepTheirCalls(name: String, includeSymbol: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let ownerFQName = ["mypkg", name].map(interner.intern)
        let owner = symbols.define(
            kind: .class, name: interner.intern(name), fqName: ownerFQName,
            declSite: nil, visibility: .public, flags: []
        )
        let constructor = symbols.define(
            kind: .constructor, name: interner.intern(name),
            fqName: ownerFQName + [interner.intern("<init>")],
            declSite: nil, visibility: .public, flags: []
        )
        symbols.setParentSymbol(owner, for: constructor)
        let type = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let receiver = arena.appendExpr(.temporary(0), type: type)
        let result = arena.appendExpr(.temporary(1), type: type)
        let iterator = arena.appendExpr(.temporary(2))
        let (module, declID) = makeModule(body: [
            .call(symbol: includeSymbol ? constructor : nil, callee: interner.intern(name),
                  arguments: [receiver], result: result, canThrow: true),
            .virtualCall(callee: interner.intern("iterator"), receiver: result,
                         arguments: [], result: iterator, canThrow: true, dispatch: .vtable(slot: 0)),
            .returnUnit,
        ], interner: interner, arena: arena)
        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)
        #expect(bodyInDecl(declID, module: module) == originalBody)
    }

    // MARK: - Helper

    private func makeModuleWithCall(callee: InternedString, interner: StringInterner, arena: KIRArena) -> (KIRModule, KIRDeclID) {
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        return makeModule(body: [
            .call(callee: callee, arguments: [v0], result: v1, canThrow: false),
            .returnUnit,
        ], interner: interner, arena: arena)
    }

    private func makeModuleWithZeroArgCall(callee: InternedString, interner: StringInterner, arena: KIRArena) -> (KIRModule, KIRDeclID) {
        let result = arena.appendExpr(.temporary(0))
        return makeModule(body: [
            .call(callee: callee, arguments: [], result: result, canThrow: false),
            .returnUnit,
        ], interner: interner, arena: arena)
    }

    private func makeModuleWithRangeReceiverCall(
        callee: InternedString,
        interner: StringInterner,
        arena: KIRArena
    ) throws -> (KIRModule, KIRDeclID) {
        let start = arena.appendExpr(.temporary(0))
        let end = arena.appendExpr(.temporary(1))
        let range = arena.appendExpr(.temporary(2))
        let result = arena.appendExpr(.temporary(3))
        return makeModule(body: [
            .call(
                callee: interner.intern(try loweringRuntimeABI("op_rangeTo").name),
                arguments: [start, end],
                result: range,
                canThrow: false
            ),
            .call(
                callee: callee,
                arguments: [range],
                result: result,
                canThrow: false
            ),
            .returnUnit,
        ], interner: interner, arena: arena)
    }

    private func makeModuleWithFunction(
        _ function: KIRFunction, arena: KIRArena, interner: StringInterner
    ) -> (KIRDeclID, KIRModule, KIRContext) {
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        return (declID, module, ctx)
    }

    private func runPass(module: KIRModule, kirCtx: KIRContext) throws {
        try CollectionLiteralLoweringPass().run(module: module, ctx: kirCtx)
    }

    @Test
    func testRangeIteratorOnStringStructParameterRewritesToFlatStringIterator() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, _) = makeKIRContextWithSema(interner: interner)

        let parameterSymbol = SymbolID(rawValue: 100)
        let parameterExpr = arena.appendExpr(.symbolRef(parameterSymbol), type: types.stringType)
        let iteratorExpr = arena.appendExpr(.temporary(1))

        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [KIRParameter(symbol: parameterSymbol, type: types.stringType)],
            returnType: types.unitType,
            body: [
                .constValue(result: parameterExpr, value: .symbolRef(parameterSymbol)),
                .call(
                    callee: interner.intern(try loweringRuntimeABI("range_iterator").name),
                    arguments: [parameterExpr],
                    result: iteratorExpr,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        let originalBody = bodyInDecl(declID, module: module)
        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    /// Map factory construction may insert only these ABI operations alongside
    /// the untouched source call. Reject additional legacy HOF calls even when
    /// the original call is also present.
    private func expectMapSourceCallPreserved(
        _ original: KIRInstruction,
        in body: [KIRInstruction],
        interner: StringInterner
    ) throws {
        let calls = body.filter { if case .call = $0 { return true }; return false }
        #expect(calls.filter { $0 == original }.count == 1)
    }

    // MARK: - listOf rewriting

    @Test
    func testListOfRewrittenToKkListOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("listOf")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("listOf"), "listOf should be rewritten")
    }

    @Test
    func testMutableListOfRewrittenToKkArrayListOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("mutableListOf")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mutableListOf"), "mutableListOf should be rewritten")
    }

    @Test
    func testArrayListOfRewrittenToKkArrayListOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("arrayListOf")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("arrayListOf"), "arrayListOf should be rewritten")
    }

    @Test
    func testEmptyListRewrittenToKkListOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("emptyList")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("emptyList"), "emptyList should be rewritten")
    }

    @Test
    func testListOfNotNullIsNotRewrittenToACollectionRuntimeBridge() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("listOfNotNull")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    // MARK: - mapOf rewriting

    @Test
    func testMapOfRewrittenToKkMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        // mapOf rewrites each argument as a Pair; argument count becomes the entry count
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let v3 = arena.appendExpr(.temporary(3))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(callee: interner.intern("mapOf"), arguments: [v0, v1, v2, v3], result: v3, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
    }

    @Test
    func testLinkedMapOfRewrittenToKkLinkedHashMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let pair = arena.appendExpr(.temporary(0))
        let result = arena.appendExpr(.temporary(1))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(callee: interner.intern("linkedMapOf"), arguments: [pair], result: result, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("linkedMapOf"), "linkedMapOf should be rewritten")
    }

    @Test
    func testHashMapOfRewrittenToKkHashMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let pair = arena.appendExpr(.temporary(0))
        let result = arena.appendExpr(.temporary(1))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(callee: interner.intern("hashMapOf"), arguments: [pair], result: result, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("hashMapOf"), "hashMapOf should be rewritten")
    }

    @Test
    func testHashMapConstructorRewrittenToKkHashMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = makeModuleWithZeroArgCall(
            callee: interner.intern("HashMap"),
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("HashMap"), "HashMap should be rewritten")
    }

    @Test
    func testEmptyMapRewrittenToKkMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("emptyMap")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("emptyMap"), "emptyMap should be rewritten")
    }

    /// A `count(predicate)` call on a Map receiver with `symbol: nil` — the
    /// only shape that ever reached the deleted `+CallRewriteFactories.swift`
    /// branch, since a real compiled `map.count { ... }` always carries a
    /// resolved `MapHOF.kt` symbol and `isSourceBackedBundledFunction` was
    /// therefore always true (see `MapCountLoweringRoutingTests`). With the
    /// branch gone, this synthetic shape now falls through untouched, the
    /// same outcome the branch produced for every symbol-carrying call it
    /// could ever have actually seen.
    @Test
    func testMapCountSurvivesWithoutRewrite() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry0 = arena.appendExpr(.temporary(0))
        let entry1 = arena.appendExpr(.temporary(1))
        let entry2 = arena.appendExpr(.temporary(2))
        let entry3 = arena.appendExpr(.temporary(3))
        let lambda = arena.appendExpr(.temporary(4))
        let mapExpr = arena.appendExpr(.temporary(5))
        let countResult = arena.appendExpr(.temporary(6))
        let closureRaw = arena.appendExpr(.intLiteral(0), type: nil)
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("mapOf"),
                    arguments: [entry0, entry1, entry2, entry3],
                    result: mapExpr,
                    canThrow: false
                ),
                .call(
                    callee: interner.intern("count"),
                    arguments: [mapExpr, lambda, closureRaw],
                    result: countResult,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        try expectMapSourceCallPreserved(fn.body[1], in: bodyInDecl(declID, module: module), interner: interner)
    }

    @Test
    func testMapAnySurvivesWithoutRewrite() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry0 = arena.appendExpr(.temporary(0))
        let entry1 = arena.appendExpr(.temporary(1))
        let entry2 = arena.appendExpr(.temporary(2))
        let entry3 = arena.appendExpr(.temporary(3))
        let lambda = arena.appendExpr(.temporary(4))
        let mapExpr = arena.appendExpr(.temporary(5))
        let anyResult = arena.appendExpr(.temporary(6))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("mapOf"),
                    arguments: [entry0, entry1, entry2, entry3],
                    result: mapExpr,
                    canThrow: false
                ),
                .call(
                    callee: interner.intern("any"),
                    arguments: [mapExpr, lambda],
                    result: anyResult,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        // RF-LOWER-CALL-012: the Map `any` rewrite this test used to pin was
        // unreachable in production (see MapHOFLoweringRoutingTests) and has
        // been deleted. With no symbol attached, `any` now simply survives as
        // a plain call — the same outcome a resolved, source-backed `any`
        // gets from the source-backed preservation gate.
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        try expectMapSourceCallPreserved(fn.body[1], in: bodyInDecl(declID, module: module), interner: interner)
    }

    @Test
    func testMapAllSurvivesWithoutRewrite() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry0 = arena.appendExpr(.temporary(0))
        let entry1 = arena.appendExpr(.temporary(1))
        let entry2 = arena.appendExpr(.temporary(2))
        let entry3 = arena.appendExpr(.temporary(3))
        let lambda = arena.appendExpr(.temporary(4))
        let mapExpr = arena.appendExpr(.temporary(5))
        let allResult = arena.appendExpr(.temporary(6))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("mapOf"),
                    arguments: [entry0, entry1, entry2, entry3],
                    result: mapExpr,
                    canThrow: false
                ),
                .call(
                    callee: interner.intern("all"),
                    arguments: [mapExpr, lambda],
                    result: allResult,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        // RF-LOWER-CALL-012: see testMapAnySurvivesWithoutRewrite above.
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        try expectMapSourceCallPreserved(fn.body[1], in: bodyInDecl(declID, module: module), interner: interner)
    }

    @Test
    func testMapNoneSurvivesWithoutRewrite() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry0 = arena.appendExpr(.temporary(0))
        let entry1 = arena.appendExpr(.temporary(1))
        let entry2 = arena.appendExpr(.temporary(2))
        let entry3 = arena.appendExpr(.temporary(3))
        let lambda = arena.appendExpr(.temporary(4))
        let mapExpr = arena.appendExpr(.temporary(5))
        let noneResult = arena.appendExpr(.temporary(6))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("mapOf"),
                    arguments: [entry0, entry1, entry2, entry3],
                    result: mapExpr,
                    canThrow: false
                ),
                .call(
                    callee: interner.intern("none"),
                    arguments: [mapExpr, lambda],
                    result: noneResult,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        // RF-LOWER-CALL-012: see testMapAnySurvivesWithoutRewrite above.
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        try expectMapSourceCallPreserved(fn.body[1], in: bodyInDecl(declID, module: module), interner: interner)
    }

    // MARK: - emptySet rewriting

    @Test
    func testEmptySetRewrittenToKkSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("emptySet")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("emptySet"), "emptySet should be rewritten")
    }

    // MARK: - Zero-arg factory rewriting

    @Test
    func testZeroArgListOfRewrittenToKkEmptyList() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("listOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("listOf"), "listOf() with zero args should be rewritten")
    }

    @Test
    func testZeroArgSetOfRewrittenToKkEmptySet() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("setOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("setOf"), "setOf() with zero args should be rewritten")
    }

    @Test
    func testZeroArgMapOfRewrittenToKkEmptyMap() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("mapOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf() with zero args should be rewritten")
    }

    // MARK: - Zero-arg mutable factory rewriting

    @Test
    func testZeroArgMutableListOfRewrittenToKkArrayListOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("mutableListOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mutableListOf"), "mutableListOf() should be rewritten")
    }

    @Test
    func testZeroArgArrayListOfRewrittenToKkArrayListOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("arrayListOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("arrayListOf"), "arrayListOf() should be rewritten")
    }

    @Test
    func testZeroArgMutableSetOfRewrittenToKkLinkedHashSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("mutableSetOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mutableSetOf"), "mutableSetOf() should be rewritten")
    }

    @Test
    func testZeroArgLinkedSetOfRewrittenToKkLinkedHashSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("linkedSetOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("linkedSetOf"), "linkedSetOf() should be rewritten")
    }

    @Test
    func testZeroArgHashSetOfRewrittenToKkHashSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("hashSetOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("hashSetOf"), "hashSetOf() should be rewritten")
    }

    @Test
    func testZeroArgMutableMapOfRewrittenToKkLinkedHashMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("mutableMapOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mutableMapOf"), "mutableMapOf() should be rewritten")
    }

    @Test
    func testZeroArgLinkedMapOfRewrittenToKkLinkedHashMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("linkedMapOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("linkedMapOf"), "linkedMapOf() should be rewritten")
    }

    @Test
    func testZeroArgHashMapOfRewrittenToKkHashMapOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("hashMapOf")
        let (module, declID) = makeModuleWithZeroArgCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("hashMapOf"), "hashMapOf() should be rewritten")
    }

    // MARK: - setOf rewriting

    @Test
    func testSetOfRewrittenToKkSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(callee: interner.intern("setOf"), arguments: [v0, v1], result: v2, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("setOf"), "setOf should be rewritten")
    }

    @Test
    func testSetOfNotNullRewrittenToKkSetOfNotNull() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("setOfNotNull")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("setOfNotNull"), "setOfNotNull should be rewritten")
    }

    @Test
    func testSetOfNotNullVarargRewrittenToKkSetOfNotNull() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("setOfNotNull")
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let (module, declID) = makeModule(body: [
            .call(callee: callee, arguments: [v0, v1], result: v2, canThrow: false),
            .returnUnit,
        ], interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("setOfNotNull"), "setOfNotNull should be rewritten")
    }

    @Test
    func testLinkedSetOfRewrittenToKkLinkedHashSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("linkedSetOf")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("linkedSetOf"), "linkedSetOf should be rewritten")
    }

    @Test
    func testHashSetOfRewrittenToKkHashSetOf() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("hashSetOf")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("hashSetOf"), "hashSetOf should be rewritten")
    }

    // MARK: - buildList is served by CollectionBuilders.kt (RF-LOWER-CALL-004)

    /// `symbol: nil` used to take the unconditional legacy-builder branch and
    /// rewrite to `__kk_build_list`. Both
    /// overloads now come from `CollectionBuilders.kt`, so the legacy runtime
    /// entry point is gone and even a nil-symbol call must be left alone.
    @Test
    func testBuildListIsNotRewrittenToLegacyRuntime() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("buildList")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    /// Capacity counterpart of the above: the two-argument shape used to map to
    /// `__kk_build_list_with_capacity`.
    @Test
    func testBuildListCapacityIsNotRewrittenToLegacyRuntime() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let arg0 = arena.appendExpr(.temporary(0))
        let arg1 = arena.appendExpr(.temporary(1))
        let result = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("buildList"),
                    arguments: [arg0, arg1],
                    result: result,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    @Test
    func testBuildStringBuilderIsNotRewritten() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("buildStringBuilder")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    @Test
    func testBuildStringBuilderCapacityIsNotRewritten() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let arg0 = arena.appendExpr(.temporary(0))
        let arg1 = arena.appendExpr(.temporary(1))
        let result = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("buildStringBuilder"),
                    arguments: [arg0, arg1],
                    result: result,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    // MARK: - buildSet is no longer rewritten (RF-LOWER-CALL-005)

    /// In production `buildSet` resolves to the bundled `CollectionBuilders.kt`
    /// declaration and is left alone — `BuilderDSLLoweringRoutingTests` pins
    /// that from source.  RF-LOWER-CALL-005 removed the legacy
    /// `__kk_build_set` rewrite, so even this hand-built `symbol: nil` shape —
    /// the branch that used to short-circuit the legacy builder predicate to
    /// `true` — must now pass through untouched.
    @Test
    func testBuildSetIsNotRewritten() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("buildSet")
        let (module, declID) = makeModuleWithCall(callee: callee, interner: interner, arena: arena)
        let ctx = makeKIRContext(interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    @Test
    func testBuildSetCapacityIsNotRewritten() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let arg0 = arena.appendExpr(.temporary(0))
        let arg1 = arena.appendExpr(.temporary(1))
        let result = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("buildSet"),
                    arguments: [arg0, arg1],
                    result: result,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    // MARK: - buildMap is no longer rewritten (RF-LOWER-CALL-006)

    /// `buildMap` is supplied entirely by `CollectionBuilders.kt`, so the
    /// legacy `__kk_build_map*` rewrite was removed. These cases use the
    /// `symbol: nil` hand-built shape that used to bypass every legacy-builder
    /// guard via `guard let symbol else { return true }` —
    /// the strongest input the rewrite ever accepted.  It must now fall
    /// through untouched, which only holds while `buildMap` stays out of
    /// the retired Builder DSL lookup.
    @Test(arguments: [1, 2])
    func testBuildMapIsNotRewrittenToRuntimeBuilder(argumentCount: Int) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let arguments = (0 ..< argumentCount).map { arena.appendExpr(.temporary(Int32($0))) }
        let result = arena.appendExpr(.temporary(Int32(argumentCount)))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern("buildMap"),
                    arguments: arguments,
                    result: result,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    @Test
    func testRangeReversedRewrittenToKkRangeReversed() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = try makeModuleWithRangeReceiverCall(
            callee: interner.intern("reversed"),
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("reversed"), "range.reversed should be rewritten")
    }

    @Test
    func testRangeEndExclusiveRewrittenToKkRangeEndExclusive() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = try makeModuleWithRangeReceiverCall(
            callee: interner.intern("endExclusive"),
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("endExclusive"), "range.endExclusive should be rewritten")
    }

    @Test
    func testRangeAsReversedIsNotRewrittenToKkRangeReversed() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let start = arena.appendExpr(.temporary(0))
        let end = arena.appendExpr(.temporary(1))
        let range = arena.appendExpr(.temporary(2))
        let result = arena.appendExpr(.temporary(3))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern(try loweringRuntimeABI("op_rangeTo").name),
                    arguments: [start, end],
                    result: range,
                    canThrow: false
                ),
                .call(
                    callee: interner.intern("asReversed"),
                    arguments: [range],
                    result: result,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let (declID, module, ctx) = makeModuleWithFunction(fn, arena: arena, interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    @Test
    func testUnsignedRangeTerminalCallsKeepSourceBackedOperations() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, _, _) = makeKIRContextWithSema(interner: interner)
        let start = arena.appendExpr(.temporary(0))
        let end = arena.appendExpr(.temporary(1))
        let range = arena.appendExpr(.temporary(2))
        let reversed = arena.appendExpr(.temporary(3))
        let list = arena.appendExpr(.temporary(4))
        let (module, declID) = makeModule(body: [
            .constValue(result: start, value: .ulongLiteral(1)),
            .constValue(result: end, value: .ulongLiteral(3)),
            .call(
                callee: interner.intern(try loweringRuntimeABI("op_rangeTo").name),
                arguments: [start, end],
                result: range,
                canThrow: false
            ),
            .call(callee: interner.intern("reversed"), arguments: [range], result: reversed, canThrow: false),
            .call(callee: interner.intern("toList"), arguments: [reversed], result: list, canThrow: false),
            .returnUnit,
        ], interner: interner, arena: arena)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        let loweredBody = bodyInDecl(declID, module: module)
        #expect(loweredBody == originalBody)
    }

    @Test
    func testSourceBackedSequenceToListKeepsSourceImplementationPriority() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let sequenceSymbol = defineNominalSymbol(
            name: "Sequence",
            interner: interner,
            symbols: symbols,
            fqNameComponents: ["kotlin", "sequences", "Sequence"]
        )
        let sequenceType = types.make(.classType(ClassType(
            classSymbol: sequenceSymbol,
            args: [],
            nullability: .nonNull
        )))
        let sourceSymbol = symbols.define(
            kind: .function,
            name: interner.intern("toList"),
            fqName: ["kotlin", "sequences", "toList"].map(interner.intern),
            declSite: SourceRange(
                start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
                end: SourceLocation(file: FileID(rawValue: 0), offset: 6)
            ),
            visibility: .public,
            flags: []
        )
        let receiver = arena.appendExpr(.temporary(0), type: sequenceType)
        let result = arena.appendExpr(.temporary(1))
        let (module, declID) = makeModule(body: [
            .call(symbol: sourceSymbol, callee: interner.intern("toList"), arguments: [receiver], result: result, canThrow: false),
            .returnUnit,
        ], interner: interner, arena: arena)
        let originalBody = bodyInDecl(declID, module: module)

        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody)
    }

    @Test
    func testShouldRunAlwaysReturnsTrue() {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        let shouldRun = CollectionLiteralLoweringPass().shouldRun(module: module, ctx: ctx)
        #expect(shouldRun)
    }

    @Test
    func directListAndMapFactoriesKeepNominalRouteAndArity() throws {
        let interner = StringInterner()
        let registry = CollectionLiteralLoweringRegistry(interner: interner)
        let lookup = registry.lookupRegistry.tables
        let ctx = makeKIRContext(interner: interner)
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let element = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)

        // The List table intentionally excludes the array factory. Its typed
        // allocation and component tagging live in CallLowerer.
        #expect(!lookup.listFactoryNames.contains(lookup.emptyArrayName))
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        var body: KIRLoweringEmitContext = []
        #expect(!registry.constructionPass.rewriteFactoryAndBuilderCall(
            symbol: nil, callee: lookup.emptyArrayName, arguments: [], result: result,
            thrownResult: nil, module: module, ctx: ctx, lookup: lookup,
            state: &state, loweredBody: &body
        ))
        #expect(body.isEmpty)

        let routes: [(InternedString, InternedString, Int, InternedString, Int)] = [
            (lookup.listLookup.listOfName, lookup.kkEmptyListName, 0, lookup.kkListOfName, 2),
            (lookup.listLookup.emptyListName, lookup.kkEmptyListName, 0, lookup.kkListOfName, 2),
            (lookup.mutableListOfName, lookup.kkArrayListOfName, 2, lookup.kkArrayListOfName, 2),
            (lookup.arrayListOfName, lookup.kkArrayListOfName, 2, lookup.kkArrayListOfName, 2),
            (lookup.mapLookup.mapOfName, lookup.kkEmptyMapName, 0, lookup.kkMapOfName, 3),
            (lookup.mapLookup.emptyMapName, lookup.kkEmptyMapName, 0, lookup.kkMapOfName, 3),
            (lookup.hashMapOfName, lookup.kkHashMapOfName, 3, lookup.kkHashMapOfName, 3),
            (lookup.mutableMapOfName, lookup.kkLinkedHashMapOfName, 3, lookup.kkLinkedHashMapOfName, 3),
            (lookup.linkedMapOfName, lookup.kkLinkedHashMapOfName, 3, lookup.kkLinkedHashMapOfName, 3),
        ]
        for (callee, empty, emptyArity, filled, filledArity) in routes {
            for count in 0...2 {
                var routeState = CollectionLiteralLoweringSupport.CollectionRewriteState()
                var routeBody: KIRLoweringEmitContext = []
                try #require(registry.constructionPass.rewriteFactoryAndBuilderCall(
                    symbol: nil, callee: callee,
                    arguments: Array(repeating: element, count: count), result: result,
                    thrownResult: nil, module: module, ctx: ctx, lookup: lookup,
                    state: &routeState, loweredBody: &routeBody
                ))
                if case let .call(_, actual, args, target, canThrow, thrown, _, _) = try #require(routeBody.last) {
                    #expect(actual == (count == 0 ? empty : filled))
                    #expect(args.count == (count == 0 ? emptyArity : filledArity))
                    #expect(target == result)
                    #expect(!canThrow)
                    #expect(thrown == nil)
                } else {
                    Issue.record("Expected final collection factory call")
                }
            }
        }
    }

    @Test
    func testRegistryExposesSplitCollectionLoweringComponents() {
        let registry = CollectionLiteralLoweringRegistry(interner: StringInterner())

        #expect(registry.componentNames == [
            "CollectionLiteralLookupTables",
            "CollectionLiteralConstructionLowering",
            "CollectionVirtualCallRewrite",
        ])
    }

    // MARK: - LOWERING-001: Static type based collection classification

    /// Helper to create a KIRContext with SemaModule that has collection type symbols.
    private func makeKIRContextWithSema(
        interner: StringInterner
    ) -> (KIRContext, TypeSystem, SymbolTable) {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diag = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diag).ctx
        let ctx = makeKIRContext(
            moduleName: "CollLiteralTest",
            interner: interner,
            sema: sema,
            diagnostics: diag
        )
        return (ctx, types, symbols)
    }

    /// Define a nominal type symbol with the given simple name and return its SymbolID.
    private func defineNominalSymbol(
        name: String,
        interner: StringInterner,
        symbols: SymbolTable,
        fqNameComponents: [String]? = nil
    ) -> SymbolID {
        let internedName = interner.intern(name)
        let fqName = (fqNameComponents ?? canonicalStdlibFQNameComponents(for: name))
            .map { interner.intern($0) }
        return symbols.define(
            kind: .interface,
            name: internedName,
            fqName: fqName,
            declSite: nil,
            visibility: .public,
            flags: []
        )
    }

    private func canonicalStdlibFQNameComponents(for name: String) -> [String] {
        switch name {
        case "Array", "IntArray", "LongArray", "DoubleArray",
             "FloatArray", "BooleanArray", "CharArray",
             "ByteArray", "ShortArray", "UByteArray",
             "UShortArray", "UIntArray", "ULongArray",
             "String":
            ["kotlin", name]
        case "Sequence":
            ["kotlin", "sequences", name]
        default:
            ["kotlin", "collections", name]
        }
    }

    /// Build a one-function module with a single virtualCall on a receiver
    /// whose static type is `receiverTypeName` (e.g. "List", "Set", "Map"),
    /// run the lowering pass, and return the resulting callees.
    @Test
    func testVirtualCallOnListTypedParameterRewritesToKkListSize() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "List", callee: "size")
    }

    @Test
    func testVirtualCallOnListTypedParameterRewritesToKkListIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "List", callee: "isEmpty")
    }

    @Test
    func testVirtualCallOnSetTypedParameterRewritesToKkSetSize() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Set", callee: "size")
    }

    @Test
    func testVirtualCallOnMapTypedParameterRewritesToKkMapSize() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Map", callee: "size")
    }

    @Test
    func testVirtualCallOnUserDefinedListTypedParameterDoesNotRewriteToKkListSize() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "List",
            callee: "size",
            fqNameComponents: ["com", "example", "List"]
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnMutableListTypedParameterRewritesToKkListIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "MutableList", callee: "isEmpty")
    }

    // MARK: - LOWERING-001: Extended non-tracked receiver tests

    /// Build a one-function module with a virtualCall that has arguments,
    /// on a receiver whose static type is `receiverTypeName`.
    private func buildAndLowerVirtualCall(
        receiverTypeName: String,
        callee: String,
        argCount: Int = 0,
        fqNameComponents: [String]? = nil
    ) throws -> (body: [KIRInstruction], originalBody: [KIRInstruction], interner: StringInterner) {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)

        let symbolID = defineNominalSymbol(
            name: receiverTypeName,
            interner: interner,
            symbols: symbols,
            fqNameComponents: fqNameComponents
        )
        let receiverType = types.make(.classType(ClassType(classSymbol: symbolID)))

        let paramExpr = arena.appendExpr(.symbolRef(SymbolID(rawValue: 100)), type: receiverType)
        let resultExpr = arena.appendExpr(.temporary(1))

        var argExprs: [KIRExprID] = []
        var bodyInstructions: [KIRInstruction] = [
            .constValue(result: paramExpr, value: .symbolRef(SymbolID(rawValue: 100)))
        ]
        for i in 0..<argCount {
            let argExpr = arena.appendExpr(.temporary(Int32(10 + i)))
            argExprs.append(argExpr)
            bodyInstructions.append(.constValue(result: argExpr, value: .intLiteral(Int64(i))))
        }
        bodyInstructions.append(.virtualCall(
            callee: interner.intern(callee),
            receiver: paramExpr,
            arguments: argExprs,
            result: resultExpr,
            canThrow: false,
            dispatch: .vtable(slot: 0)
        ))
        bodyInstructions.append(.returnUnit)

        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("foo"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 100), type: receiverType)],
            returnType: types.unitType,
            body: bodyInstructions,
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        let loweredBody = bodyInDecl(declID, module: module)
        for call in loweringCalls(in: loweredBody) {
            #expect(call.arguments == [paramExpr] + argExprs)
            #expect(call.result == resultExpr)
        }
        return (loweredBody, bodyInstructions, interner)
    }

    /// RF-LOWER-CALL-013: `toList` on every array receiver class (generic,
    /// primitive, unsigned) is a bundled Kotlin declaration (ArrayConversions.kt
    /// / UArrays.kt), and real calls to it never reach lowering as
    /// `.virtualCall` in the first place — Array member/extension calls are
    /// always statically resolved to `.call` (CallLowerer never emits
    /// `.virtualCall` for them), so the array-specific virtual-dispatch
    /// rewrite this test used to pin (`+VirtualCallRewrite+Array.swift`,
    /// deleted with this task) could only ever fire on a hand-built KIR
    /// fixture like this one, never on compiler output. What survives now is
    /// that an unresolved `toList` `virtualCall` on an Array-typed receiver
    /// is left untouched rather than redirected to the removed
    /// `__kk_array_toList` runtime shortcut — it falls through as a
    /// `virtualCall`, not a `.call`, so `calleesInDecl` (which only extracts
    /// `.call` callees) reports none at all.
    @Test
    func testVirtualCallOnArrayTypedParameterLeavesToListUnrewritten() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Array", callee: "toList")
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnArrayTypedParameterRewritesToKkArraySize() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Array", callee: "size")
    }

    @Test
    func testVirtualCallOnArrayTypedParameterDoesNotRewriteArrayHOFToRuntime() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Array", callee: "all", argCount: 1
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnListTypedParameterRewritesToKkListAsSequence() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "List", callee: "asSequence")
    }

    @Test
    func testVirtualCallOnListTypedParameterDoesNotRewriteToKkListContains() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "List", callee: "contains", argCount: 1
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSetTypedParameterRewritesToKkSetContains() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Set", callee: "contains", argCount: 1
        )
    }

    @Test
    func testVirtualCallOnSetTypedParameterRewritesToKkSetIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Set", callee: "isEmpty")
    }

    @Test
    func testVirtualCallOnMapTypedParameterRewritesToKkMapIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Map", callee: "isEmpty")
    }

    @Test
    func testVirtualCallOnListTypedParameterKeepsSourceBackedSortedCall() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "List", callee: "sorted")
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnListTypedParameterDoesNotRewriteToKkListIndexOf() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "List", callee: "indexOf", argCount: 1
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceToList() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Sequence", callee: "toList")
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceToCollection() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Sequence", callee: "toCollection", argCount: 1
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceMapTo() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Sequence", callee: "mapTo", argCount: 2
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceMapNotNullTo() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Sequence", callee: "mapNotNullTo", argCount: 2
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceMapIndexedTo() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Sequence", callee: "mapIndexedTo", argCount: 2
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceMapIndexedNotNullTo() throws {
        let lowered = try buildAndLowerVirtualCall(
            receiverTypeName: "Sequence", callee: "mapIndexedNotNullTo", argCount: 2
        )
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testVirtualCallOnSequenceTypedParameterDoesNotRewriteToKkSequenceMax() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Sequence", callee: "max")
        #expect(lowered.body == lowered.originalBody, "Unresolved virtual call must retain receiver, arguments, result and dispatch")
    }

    @Test
    func testWithoutSemaContextVirtualCallIsNotRewritten() throws {
        let interner = StringInterner()
        let arena = KIRArena()

        // Create a parameter expression with a type but NO sema context.
        let types = TypeSystem()
        let dummySymbol = SymbolID(rawValue: 999)
        let listType = types.make(.classType(ClassType(classSymbol: dummySymbol)))

        let paramExpr = arena.appendExpr(.symbolRef(SymbolID(rawValue: 100)), type: listType)
        let resultExpr = arena.appendExpr(.temporary(1))

        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("foo"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 100), type: listType)],
            returnType: types.unitType,
            body: [
                .constValue(result: paramExpr, value: .symbolRef(SymbolID(rawValue: 100))),
                .virtualCall(
                    callee: interner.intern("size"),
                    receiver: paramExpr,
                    arguments: [],
                    result: resultExpr,
                    canThrow: false,
                    dispatch: .vtable(slot: 0)
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        // Context without sema — should NOT rewrite.
        let ctx = makeKIRContext(interner: interner)

        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        // Virtual call should remain as-is (no kk_list_size call generated).
        guard case let .function(resultFn) = module.arena.decl(declID) else {
            Issue.record("Expected function"); return
        }
        let hasVirtualCall = resultFn.body.contains { instr in
            if case .virtualCall = instr { return true }
            return false
        }
        #expect(
            hasVirtualCall,
            "Without sema context, virtual call should remain unrewritten"
        )
    }

    // MARK: - KUU-3850: runtime-box Sequence pipeline intrinsics

    /// A `generateSequence`-style bridge call followed by one callee: the
    /// bridge name seeds `.sequence` provenance during the pre-scan, and the
    /// second call site exercises the KUU-3850 rewrites.
    private func buildSequenceCall(
        callee: String,
        argCount: Int,
        interner: StringInterner,
        arena: KIRArena
    ) -> (KIRModule, KIRDeclID) {
        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let seq = arena.appendExpr(.temporary(2))
        let extra = arena.appendExpr(.temporary(3))
        let result = arena.appendExpr(.temporary(4))
        var callArgs: [KIRExprID] = [seq]
        for _ in 0 ..< argCount { callArgs.append(extra) }
        return makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, fn],
                result: seq,
                canThrow: false
            ),
            .call(
                callee: interner.intern(callee),
                arguments: callArgs,
                result: result,
                canThrow: true
            ),
            .returnUnit,
        ], interner: interner, arena: arena)
    }

    @Test(arguments: ["first", "firstOrNull", "last", "lastOrNull", "single", "singleOrNull", "count"])
    func testPredicateSequenceTerminalsKeepBundledCall(name: String) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = buildSequenceCall(
            callee: name,
            argCount: 1,
            interner: interner,
            arena: arena
        )
        try runPass(module: module, kirCtx: makeKIRContext(interner: interner))
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains(name), "predicate overload should retain the bundled \(name) call, got: \(callees)")
    }

    /// A `Sequence`-typed value with no confirmed runtime-box provenance must
    /// keep the bundled `take`/`last` implementations (source-backed or
    /// unknown receivers are never rewritten).
    @Test
    func testTakeOnUnknownSequenceDoesNotRewrite() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let seq = arena.appendExpr(.temporary(0))
        let n = arena.appendExpr(.temporary(1))
        let taken = arena.appendExpr(.temporary(2))
        let last = arena.appendExpr(.temporary(3))
        let (module, declID) = makeModule(body: [
            .call(callee: interner.intern("take"), arguments: [seq, n], result: taken, canThrow: true),
            .call(callee: interner.intern("last"), arguments: [taken], result: last, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: makeKIRContext(interner: interner))
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
    }

    /// The `generateSequence(seedFunction, nextFunction)` overload builds a
    /// source `object : Sequence`, so its result must keep source-backed
    /// pipeline calls even though the callee name matches (KUU-3850).
    @Test
    func testGenerateSequenceSeedFunctionOverloadSeedsSourceObject() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)
        let seedFn = arena.appendExpr(.temporary(0))
        let nextFn = arena.appendExpr(.temporary(1))
        let seq = arena.appendExpr(.temporary(2))
        let n = arena.appendExpr(.temporary(3))
        let taken = arena.appendExpr(.temporary(4))
        let firstSymbol = symbols.define(
            kind: .function,
            name: interner.intern("first"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("first")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let first = arena.appendExpr(.temporary(5))
        let (module, declID) = makeModule(body: [
            .call(
                symbol: genSymbol,
                callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                arguments: [seedFn, nextFn],
                result: seq,
                canThrow: true
            ),
            .call(callee: interner.intern("take"), arguments: [seq, n], result: taken, canThrow: true),
            .call(
                symbol: firstSymbol,
                callee: interner.intern("kk_fn_first_25356__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_5x6669727374"),
                arguments: [seq],
                result: first,
                canThrow: true
            ),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
        guard case let .function(function) = module.arena.decl(declID) else {
            Issue.record("Expected a function after collection lowering")
            return
        }
        #expect(function.body.contains { instruction in
            guard case let .call(symbol, _, arguments, result, _, _, _, _) = instruction else {
                return false
            }
            return symbol == firstSymbol && arguments == [seq] && result == first
        }, "source-backed first call must keep its declaration, receiver, and result")
    }
}
#endif
