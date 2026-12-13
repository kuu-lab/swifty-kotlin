#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionLiteralLoweringTests {
    @Test(arguments: ["empty", "capacity", "copy"])
    func sourceArrayListConstructorsExcludeAllocatedReceiver(kind: String) throws {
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
        let (module, declID) = makeModule(body: [
            .call(symbol: constructor, callee: interner.intern("<init>"),
                  arguments: kind == "empty" ? [receiver] : [receiver, argument],
                  result: result, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let expected = kind == "copy" ? "__kk_collection_toArrayList"
            : kind == "capacity" ? "__kk_array_list_new_checked" : "__kk_array_list_of"
        let args = try #require(bodyInDecl(declID, module: module).compactMap { instruction -> [KIRExprID]? in
            if case let .call(_, callee, args, _, _, _, _, _) = instruction,
               interner.resolve(callee) == expected { return args }
            return nil
        }.first)
        if kind != "empty" { #expect(args == [argument]) }
        #expect(!args.contains(receiver))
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

    /// KUU-4500: `LinkedHashMap(capacity, loadFactor, accessOrder)` must keep
    /// its runtime tag and additionally emit `__kk_map_set_access_order` so the
    /// box turns LRU-order, while the two-argument form stays untouched.
    @Test(arguments: [true, false])
    func linkedHashMapAccessOrderConstructorEmitsFlagSetter(supplyAccessOrder: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let ownerName = ["kotlin", "collections", "LinkedHashMap"].map(interner.intern)
        let owner = symbols.define(kind: .class, name: ownerName[2], fqName: ownerName,
                                   declSite: nil, visibility: .public, flags: [])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let receiver = arena.appendTemporary(type: ownerType)
        let result = arena.appendTemporary(type: ownerType)
        let constructor = symbols.define(kind: .constructor, name: interner.intern("<init>"),
                                         fqName: ownerName + [interner.intern("<init>")],
                                         declSite: nil, visibility: .public, flags: [])
        symbols.setParentSymbol(owner, for: constructor)
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let capacity = arena.appendTemporary(type: types.intType)
        let loadFactor = arena.appendTemporary(type: types.floatType)
        // `LinkedHashMap(16, 0.75f, true)` supplies the Boolean flag;
        // `LinkedHashMap(16, 0.75f)` ends with the Float loadFactor instead,
        // which must not be mistaken for the flag when `this` is prepended.
        var arguments = [receiver, capacity, loadFactor]
        if supplyAccessOrder {
            arguments.append(arena.appendTemporary(type: boolType))
        }
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [types.intType, types.floatType, boolType], returnType: ownerType
        ), for: constructor)
        let (module, declID) = makeModule(body: [
            .call(symbol: constructor, callee: interner.intern("<init>"),
                  arguments: arguments,
                  result: result, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let body = bodyInDecl(declID, module: module)
        _ = try requireLoweringRuntimeCall(
            try loweringRuntimeABI("linked_hash_map_of"), in: body, interner: interner
        )
        let setterCalls = loweringCalls(in: body).filter {
            $0.callee == interner.intern("__kk_map_set_access_order")
        }
        if supplyAccessOrder {
            let setterCall = try #require(setterCalls.first)
            #expect(setterCall.arguments == [result, arguments.last!])
        } else {
            #expect(setterCalls.isEmpty, "loadFactor must not be treated as the accessOrder flag")
        }
    }

    /// KUU-4500: HashMap has no access-order constructor — the Boolean
    /// trailing argument must not produce a setter call for it.
    @Test
    func hashMapConstructorIgnoresBooleanTrailer() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let ownerName = ["kotlin", "collections", "HashMap"].map(interner.intern)
        let owner = symbols.define(kind: .class, name: ownerName[2], fqName: ownerName,
                                   declSite: nil, visibility: .public, flags: [])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let receiver = arena.appendTemporary(type: ownerType)
        let result = arena.appendTemporary(type: ownerType)
        let constructor = symbols.define(kind: .constructor, name: interner.intern("<init>"),
                                         fqName: ownerName + [interner.intern("<init>")],
                                         declSite: nil, visibility: .public, flags: [])
        symbols.setParentSymbol(owner, for: constructor)
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let flag = arena.appendTemporary(type: boolType)
        let capacity = arena.appendTemporary(type: types.intType)
        let loadFactor = arena.appendTemporary(type: types.floatType)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [types.intType, types.floatType, boolType], returnType: ownerType
        ), for: constructor)
        let (module, declID) = makeModule(body: [
            .call(symbol: constructor, callee: interner.intern("<init>"),
                  arguments: [receiver, capacity, loadFactor, flag],
                  result: result, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let body = bodyInDecl(declID, module: module)
        _ = try requireLoweringRuntimeCall(
            try loweringRuntimeABI("hash_map_of"), in: body, interner: interner
        )
        #expect(!loweringCalls(in: body).contains {
            $0.callee == interner.intern("__kk_map_set_access_order")
        })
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
        let factoryCallees = try ["array_new", "array_set", "pair_first", "pair_second", "map_of"].map {
            interner.intern(try loweringRuntimeABI($0).name)
        }
        let calls = body.filter { if case .call = $0 { return true }; return false }
        #expect(calls.filter { $0 == original }.count == 1)
        #expect(calls.allSatisfy {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return $0 == original || factoryCallees.contains(callee)
        })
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
        #expect(callees.contains(try loweringRuntimeABI("list_of").name), "listOf should become __kk_list_of")
    }

    /// KSP-697: after List became source-backed, ControlFlowLowerer can emit
    /// generic Iterator operations for the source declaration. Once the
    /// iterator itself is proven to be the concrete list bridge, this pass
    /// must restore the specialized hasNext/next calls.
    @Test
    func testConcreteListIteratorOperationsRewriteToSpecializedBridges() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let listSymbol = defineNominalSymbol(name: "List", interner: interner, symbols: symbols)
        let listType = types.make(.classType(ClassType(classSymbol: listSymbol)))

        let list = arena.appendExpr(.temporary(0), type: listType)
        let iterator = arena.appendExpr(.temporary(1), type: types.anyType)
        let hasNext = arena.appendExpr(.temporary(2), type: types.booleanType)
        let next = arena.appendExpr(.temporary(3), type: types.anyType)
        let (module, declID) = makeModule(
            body: [
                .call(
                    callee: interner.intern(try loweringRuntimeABI("list_iterator").name),
                    arguments: [list],
                    result: iterator,
                    canThrow: false
                ),
                .call(
                    callee: interner.intern(try loweringRuntimeABI("iterator_hasNext").name),
                    arguments: [iterator],
                    result: hasNext,
                    canThrow: true,
                    thrownResult: arena.appendTemporary(type: types.anyType)
                ),
                .call(
                    callee: interner.intern(try loweringRuntimeABI("iterator_next").name),
                    arguments: [iterator],
                    result: next,
                    canThrow: true,
                    thrownResult: arena.appendTemporary(type: types.anyType)
                ),
            ],
            interner: interner,
            arena: arena
        )

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains(try loweringRuntimeABI("list_iterator").name), "List iterator acquisition must remain specialized, got: \(callees)")
        #expect(callees.contains(try loweringRuntimeABI("list_iterator_hasNext").name), "List hasNext must use the specialized bridge, got: \(callees)")
        #expect(callees.contains(try loweringRuntimeABI("list_iterator_next").name), "List next must use the specialized bridge, got: \(callees)")
        #expect(!callees.contains(try loweringRuntimeABI("iterator_hasNext").name), "Proven list iterator must not keep generic hasNext, got: \(callees)")
        #expect(!callees.contains(try loweringRuntimeABI("iterator_next").name), "Proven list iterator must not keep generic next, got: \(callees)")
    }

    /// KSP-699: `mutableListOf` declares a `MutableList` result, so it takes the
    /// ArrayList-tagged bridge like `arrayListOf`. `__kk_list_of` tags its box as
    /// the read-only `List`, which made `is MutableList` answer false.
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
        #expect(
            callees.contains(try loweringRuntimeABI("array_list_of").name),
            "mutableListOf should become __kk_array_list_of; got: \(callees)"
        )
        #expect(!callees.contains(try loweringRuntimeABI("list_of").name), "mutableListOf must not keep the read-only List tag")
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
        #expect(callees.contains(try loweringRuntimeABI("array_list_of").name), "arrayListOf should become __kk_array_list_of")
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
        #expect(callees.contains(try loweringRuntimeABI("emptyList").name), "emptyList should become __kk_emptyList")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("map_of").name), "mapOf should become __kk_map_of")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("linkedMapOf"), "linkedMapOf should be rewritten")
        // KUU-646: linkedMapOf / mutableMapOf share the LinkedHashMap tag;
        // hashMapOf uses HashMap. `__kk_map_of` is the read-only Map factory.
        #expect(callees.contains(try loweringRuntimeABI("linked_hash_map_of").name), "linkedMapOf should become __kk_linked_hash_map_of")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("hashMapOf"), "hashMapOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("hash_map_of").name), "hashMapOf should become __kk_hash_map_of")
        #expect(!callees.contains(try loweringRuntimeABI("map_of").name), "hashMapOf must not keep the read-only Map tag")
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
        #expect(callees.contains(try loweringRuntimeABI("hash_map_of").name), "HashMap should become __kk_hash_map_of")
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
        #expect(callees.contains(try loweringRuntimeABI("emptyMap").name), "emptyMap should become __kk_emptyMap")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("map_of").name), "mapOf should become __kk_map_of")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        // RF-LOWER-CALL-012: the Map `any` rewrite this test used to pin was
        // unreachable in production (see MapHOFLoweringRoutingTests) and has
        // been deleted. With no symbol attached, `any` now simply survives as
        // a plain call — the same outcome a resolved, source-backed `any`
        // gets from the source-backed preservation gate.
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("map_of").name), "mapOf should become __kk_map_of")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        // RF-LOWER-CALL-012: see testMapAnySurvivesWithoutRewrite above.
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("map_of").name), "mapOf should become __kk_map_of")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        // RF-LOWER-CALL-012: see testMapAnySurvivesWithoutRewrite above.
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("mapOf"), "mapOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("map_of").name), "mapOf should become __kk_map_of")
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
        #expect(callees.contains(try loweringRuntimeABI("emptySet").name), "emptySet should become __kk_emptySet")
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
        #expect(callees.contains(try loweringRuntimeABI("emptyList").name), "listOf() should become __kk_emptyList")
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
        #expect(callees.contains(try loweringRuntimeABI("emptySet").name), "setOf() should become __kk_emptySet")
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
        #expect(callees.contains(try loweringRuntimeABI("emptyMap").name), "mapOf() should become __kk_emptyMap")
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
        #expect(
            callees.contains(try loweringRuntimeABI("array_list_of").name),
            "mutableListOf() should become __kk_array_list_of (fresh mutable); got: \(callees)"
        )
        #expect(!callees.contains(try loweringRuntimeABI("list_of").name), "mutableListOf() must not keep the read-only List tag")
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
        #expect(callees.contains(try loweringRuntimeABI("array_list_of").name), "arrayListOf() should become __kk_array_list_of (fresh mutable)")
    }

    /// BUG-254: `mutableSetOf` declares a `MutableSet` result backed by
    /// LinkedHashSet, so it takes the LinkedHashSet-tagged bridge. `__kk_set_of`
    /// is shared with the read-only `setOf` and tags its box as `Set`, which made
    /// `is MutableSet` / `is LinkedHashSet` answer false.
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
        #expect(
            callees.contains(try loweringRuntimeABI("linked_hash_set_of").name),
            "mutableSetOf() should become __kk_linked_hash_set_of (fresh mutable); got: \(callees)"
        )
        #expect(!callees.contains(try loweringRuntimeABI("set_of").name), "mutableSetOf() must not keep the read-only Set tag")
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
        #expect(
            callees.contains(try loweringRuntimeABI("linked_hash_set_of").name),
            "linkedSetOf() should become __kk_linked_hash_set_of (fresh mutable); got: \(callees)"
        )
        #expect(!callees.contains(try loweringRuntimeABI("set_of").name), "linkedSetOf() must not keep the read-only Set tag")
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
        #expect(callees.contains(try loweringRuntimeABI("hash_set_of").name), "hashSetOf() should become __kk_hash_set_of (fresh mutable)")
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
        #expect(
            callees.contains(try loweringRuntimeABI("linked_hash_map_of").name),
            "mutableMapOf() should become __kk_linked_hash_map_of (fresh mutable); got: \(callees)"
        )
        #expect(!callees.contains(try loweringRuntimeABI("map_of").name), "mutableMapOf() must not keep the read-only Map tag")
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
        #expect(callees.contains(try loweringRuntimeABI("linked_hash_map_of").name), "linkedMapOf() should become __kk_linked_hash_map_of (fresh, own runtime tag)")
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
        #expect(callees.contains(try loweringRuntimeABI("hash_map_of").name), "hashMapOf() should become __kk_hash_map_of (fresh mutable)")
        #expect(!callees.contains(try loweringRuntimeABI("map_of").name), "hashMapOf() must not keep the read-only Map tag")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains("setOf"), "setOf should be rewritten")
        #expect(callees.contains(try loweringRuntimeABI("set_of").name),
                      "setOf should be rewritten to __kk_set_of, got: \(callees)")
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
        // KUU-4144: a single-argument call resolves to the single-element
        // overload — `Collections.singleton`/`EmptySet` on the JVM — lowered
        // to the dedicated singleton callee rather than the vararg one.
        #expect(
            callees.contains(try loweringRuntimeABI("set_of_not_null_single").name),
            "setOfNotNull(e) should be rewritten to __kk_set_of_not_null_single, got: \(callees)"
        )
    }

    @Test
    func testSetOfNotNullVarargRewrittenToKkSetOfNotNull() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callee = interner.intern("setOfNotNull")
        // A multi-argument call can only resolve to the vararg overload —
        // a mutable LinkedHashSet on the JVM even when filtering leaves
        // one element — so it keeps __kk_set_of_not_null (KUU-4144).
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
        #expect(
            callees.contains(try loweringRuntimeABI("set_of_not_null").name),
            "setOfNotNull(e1, e2) should be rewritten to __kk_set_of_not_null, got: \(callees)"
        )
        #expect(
            !callees.contains(try loweringRuntimeABI("set_of_not_null_single").name),
            "vararg setOfNotNull must not use the singleton callee, got: \(callees)"
        )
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
        #expect(
            callees.contains(try loweringRuntimeABI("linked_hash_set_of").name),
            "linkedSetOf should become __kk_linked_hash_set_of; got: \(callees)"
        )
        #expect(!callees.contains(try loweringRuntimeABI("set_of").name), "linkedSetOf must not keep the read-only Set tag")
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
        #expect(callees.contains(try loweringRuntimeABI("hash_set_of").name), "hashSetOf should become __kk_hash_set_of")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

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
        #expect(callees.contains(try loweringRuntimeABI("range_reversed").name), "range.reversed should become __kk_range_reversed")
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
        #expect(callees.contains(try loweringRuntimeABI("range_endExclusive").name), "range.endExclusive should become __kk_range_endExclusive")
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
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        let originalBody = bodyInDecl(declID, module: module)
        try runPass(module: module, kirCtx: ctx)

        #expect(bodyInDecl(declID, module: module) == originalBody, "Source call, operands, result and throwing contract must survive unchanged")
    }

    @Test
    func testCharRangeReversedPreservesCharRangeToListRewrite() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, _, _) = makeKIRContextWithSema(interner: interner)
        let start = arena.appendExpr(.temporary(0))
        let end = arena.appendExpr(.temporary(1))
        let range = arena.appendExpr(.temporary(2))
        let reversed = arena.appendExpr(.temporary(3))
        let list = arena.appendExpr(.temporary(4))
        let (module, declID) = makeModule(body: [
            .constValue(result: start, value: .charLiteral(97)),
            .constValue(result: end, value: .charLiteral(99)),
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

        try runPass(module: module, kirCtx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains(try loweringRuntimeABI("range_reversed").name))
        #expect(callees.contains(try loweringRuntimeABI("char_range_toList").name))
        #expect(!callees.contains(try loweringRuntimeABI("range_toList").name))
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
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("list_size").name),
            "virtualCall(size) on List-typed parameter should be rewritten to __kk_list_size, got: \(callees)"
        )
    }

    @Test
    func testVirtualCallOnListTypedParameterRewritesToKkListIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "List", callee: "isEmpty")
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("list_is_empty").name),
            "virtualCall(isEmpty) on List-typed parameter should be rewritten to kk_list_is_empty, got: \(callees)"
        )
    }

    @Test
    func testVirtualCallOnSetTypedParameterRewritesToKkSetSize() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Set", callee: "size")
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("set_size").name),
            "virtualCall(size) on Set-typed parameter should be rewritten to __kk_set_size, got: \(callees)"
        )
    }

    @Test
    func testVirtualCallOnMapTypedParameterRewritesToKkMapSize() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Map", callee: "size")
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("map_size").name),
            "virtualCall(size) on Map-typed parameter should be rewritten to __kk_map_size, got: \(callees)"
        )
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
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("list_is_empty").name),
            "virtualCall(isEmpty) on MutableList-typed parameter should be rewritten to kk_list_is_empty, got: \(callees)"
        )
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
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("array_size").name),
            "virtualCall(size) on Array-typed parameter should be rewritten to __kk_array_size, got: \(callees)"
        )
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
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("list_asSequence").name),
            "virtualCall(asSequence) on List-typed parameter should be rewritten to kk_list_asSequence, got: \(callees)"
        )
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
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("set_contains").name),
            "virtualCall(contains) on Set-typed parameter should be rewritten to __kk_set_contains, got: \(callees)"
        )
    }

    @Test
    func testVirtualCallOnSetTypedParameterRewritesToKkSetIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Set", callee: "isEmpty")
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("set_is_empty").name),
            "virtualCall(isEmpty) on Set-typed parameter should be rewritten to __kk_set_is_empty, got: \(callees)"
        )
    }

    @Test
    func testVirtualCallOnMapTypedParameterRewritesToKkMapIsEmpty() throws {
        let lowered = try buildAndLowerVirtualCall(receiverTypeName: "Map", callee: "isEmpty")
        let callees = extractCallees(from: lowered.body, interner: lowered.interner)
        #expect(
            callees.contains(try loweringRuntimeABI("map_is_empty").name),
            "virtualCall(isEmpty) on Map-typed parameter should be rewritten to __kk_map_is_empty, got: \(callees)"
        )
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

    @Test(arguments: [
        ("take", "kk_sequence_take"),
        ("drop", "kk_sequence_drop"),
        ("takeWhile", "kk_sequence_takeWhile"),
        ("dropWhile", "kk_sequence_dropWhile"),
        ("first", "kk_sequence_first"),
        ("firstOrNull", "kk_sequence_firstOrNull"),
        ("last", "kk_sequence_last"),
        ("lastOrNull", "kk_sequence_lastOrNull"),
        ("single", "kk_sequence_single"),
        ("singleOrNull", "kk_sequence_singleOrNull"),
        ("count", "kk_sequence_count"),
    ])
    func testSequenceBoxCallRewritesToRuntimeBridge(
        sourceCallee: String,
        expectedBridge: String
    ) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let argCount = sourceCallee == "takeWhile" || sourceCallee == "dropWhile"
            || sourceCallee == "take" || sourceCallee == "drop" ? 1 : 0
        let (module, declID) = buildSequenceCall(
            callee: sourceCallee,
            argCount: argCount,
            interner: interner,
            arena: arena
        )
        try runPass(module: module, kirCtx: makeKIRContext(interner: interner))
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            callees.contains(expectedBridge),
            "\(sourceCallee) on a RuntimeSequenceBox should rewrite to \(expectedBridge), got: \(callees)"
        )
    }

    /// The kklib stdlib emits `kk_fn_*` link names: the rewrite must key off
    /// the resolved `kotlin.sequences`/`kotlin.collections` declaration, not
    /// the callee text (KUU-3850).
    @Test
    func testLinkedStubTakeOnSequenceBoxRewritesViaSymbolFqName() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, _, symbols) = makeKIRContextWithSema(interner: interner)
        let takeSymbol = symbols.define(
            kind: .function,
            name: interner.intern("take"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("take")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let seq = arena.appendExpr(.temporary(0))
        let n = arena.appendExpr(.temporary(1))
        let seed = arena.appendExpr(.temporary(2))
        let fn = arena.appendExpr(.temporary(3))
        let taken = arena.appendExpr(.temporary(4))
        let (module, declID) = makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, fn],
                result: seq,
                canThrow: false
            ),
            .call(
                symbol: takeSymbol,
                callee: interner.intern("kk_fn_take_25356__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_4x74616b65"),
                arguments: [seq, n],
                result: taken,
                canThrow: true
            ),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            callees.contains("kk_sequence_take"),
            "kk_fn_take_* on a RuntimeSequenceBox should rewrite via the resolved symbol, got: \(callees)"
        )
    }

    @Test
    func testLinkedStubSingleOnSequenceBoxRewritesViaSymbolFQName() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, _, symbols) = makeKIRContextWithSema(interner: interner)
        let singleSymbol = symbols.define(
            kind: .function,
            name: interner.intern("single"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("single")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let seq = arena.appendExpr(.temporary(0))
        let seed = arena.appendExpr(.temporary(1))
        let next = arena.appendExpr(.temporary(2))
        let result = arena.appendExpr(.temporary(3))
        let (module, declID) = makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, next],
                result: seq,
                canThrow: false
            ),
            .call(
                symbol: singleSymbol,
                callee: interner.intern("kk_fn_single_25356__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_6x73696e676c65"),
                arguments: [seq],
                result: result,
                canThrow: true
            ),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains("kk_sequence_single"), "linked single should use its runtime bridge, got: \(callees)")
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
        #expect(!callees.contains("kk_sequence_\(name)"), "predicate overload has no unary runtime bridge, got: \(callees)")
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
        #expect(!callees.contains("kk_sequence_take"), "unknown provenance must keep bundled take, got: \(callees)")
        #expect(!callees.contains("kk_sequence_last"), "unknown provenance must keep bundled last, got: \(callees)")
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
        #expect(
            !callees.contains("kk_sequence_take"),
            "source-object generateSequence result must not rewrite take, got: \(callees)"
        )
        #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
        #expect(!callees.contains("kk_sequence_first"), "source-object terminal must keep its source implementation, got: \(callees)")
        #expect(callees.contains("kk_fn_first_25356__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_5x6669727374"))
    }

    /// The seeded `generateSequence(seed, nextFunction)` overload returns a
    /// `RuntimeSequenceBox`: its result must seed `.sequence` provenance so a
    /// downstream `take` rewrites even under a `kk_fn_*` link name (KUU-3850).
    @Test
    func testGenerateSequenceSeedOverloadSeedsRuntimeBox() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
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
            parameterTypes: [types.anyType, types.anyType],
            returnType: types.anyType
        ), for: genSymbol)
        let seed = arena.appendExpr(.temporary(0))
        let nextFn = arena.appendExpr(.temporary(1))
        let seq = arena.appendExpr(.temporary(2))
        let n = arena.appendExpr(.temporary(3))
        let taken = arena.appendExpr(.temporary(4))
        let (module, declID) = makeModule(body: [
            .call(
                symbol: genSymbol,
                callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                arguments: [seed, nextFn],
                result: seq,
                canThrow: true
            ),
            .call(callee: interner.intern("take"), arguments: [seq, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try runPass(module: module, kirCtx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            callees.contains("kk_sequence_take"),
            "seeded generateSequence result should tag the box so take rewrites, got: \(callees)"
        )
    }
}
#endif
