@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionConstructorRecognitionTests {
    @Test
    func constructorRecognitionRetainsOwnerFallbackAndDelegatedExclusion() {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let options = makeCompilationContext(inputs: [], includeStdlib: false).options
        let context = KIRContext(diagnostics: DiagnosticEngine(), options: options, interner: fixture.interner, sema: fixture.sema)
        let untypedContext = KIRContext(diagnostics: DiagnosticEngine(), options: options, interner: fixture.interner)
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        let alias = fixture.interner.intern("renamedConstructor")
        let initName = fixture.interner.intern("<init>")
        let value = arena.appendTemporary(type: fixture.types.intType)
        for name in ["HashSet", "TreeSet", "TreeMap"] {
            let fqName = (name == "HashSet" ? ["kotlin", "collections"] : ["java", "util"]) + [name]
            let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: fqName)
            let user = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["user", name])
            let ownerType = fixture.types.make(.classType(ClassType(classSymbol: owner)))
            let userType = fixture.types.make(.classType(ClassType(classSymbol: user)))
            let result = arena.appendTemporary(type: ownerType)
            let userResult = arena.appendTemporary(type: userType)
            func ctor(_ parent: SymbolID, _ components: [String]) -> SymbolID {
                let symbol = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: components + ["<init>"])
                fixture.symbols.setParentSymbol(parent, for: symbol)
                fixture.symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: [fixture.types.intType], returnType: fixture.types.unitType), for: symbol
                )
                return symbol
            }
            let actual = ctor(owner, fqName)
            let wrong = ctor(user, ["user", name])
            let bare = fixture.interner.intern(name)
            func recognizes(
                _ callee: InternedString, _ symbol: SymbolID?, _ arguments: [KIRExprID],
                _ result: KIRExprID?, _ ctx: KIRContext
            ) -> Bool {
                switch name {
                case "HashSet":
                    return pass.isHashSetConstructor(
                        callee: callee, symbol: symbol, arguments: arguments, result: result, module: module, lookup: lookup, ctx: ctx
                    )
                case "TreeSet":
                    return pass.isTreeSetConstructor(
                        callee: callee, symbol: symbol, arguments: arguments, result: result, module: module, lookup: lookup, ctx: ctx
                    )
                default:
                    return pass.isTreeMapConstructor(
                        callee: callee, symbol: symbol, arguments: arguments, result: result, module: module, lookup: lookup, ctx: ctx
                    )
                }
            }
            #expect(recognizes(bare, actual, [value], nil, context))
            #expect(recognizes(alias, actual, [value], nil, context))
            #expect(!recognizes(bare, wrong, [value], result, context))
            #expect(!recognizes(alias, wrong, [value], result, context))
            #expect(!recognizes(initName, actual, [result, value], result, context))
            #expect(recognizes(initName, nil, [], result, context))
            #expect(!recognizes(initName, nil, [], userResult, context))
            #expect(!recognizes(alias, nil, [], result, context))
            #expect(recognizes(bare, nil, [], nil, context) == (name == "HashSet"))
            #expect(recognizes(bare, nil, [], nil, untypedContext) == (name == "HashSet"))
            #expect(!recognizes(initName, nil, [], result, untypedContext))
        }
    }
}

@Suite
struct SortedSetFactoryProvenanceIdentityTests {
    @Test
    func sortedConstructorEmissionPreservesDefaultComparatorCopyAndThrowChannel() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let context = KIRContext(
            diagnostics: DiagnosticEngine(), options: makeCompilationContext(inputs: [], includeStdlib: false).options,
            interner: fixture.interner, sema: fixture.sema
        )
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let thrown = arena.appendTemporary(type: fixture.types.anyType)
        for isSet in [true, false] {
            let ownerName = isSet ? "TreeSet" : "TreeMap"
            let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["java", "util", ownerName])
            let ownerType = fixture.types.make(.classType(ClassType(classSymbol: owner)))
            let receiver = arena.appendTemporary(type: ownerType)
            let cases: [(String?, InternedString, Bool)] = [
                (nil, isSet ? lookup.kkTreeSetNewName : lookup.kkTreeMapNewName, false),
                ("Comparator", isSet ? lookup.kkTreeSetNewName : lookup.kkTreeMapNewName, false),
                (isSet ? "Set" : "Map", isSet ? lookup.kkTreeSetNewCollectionName : lookup.kkTreeMapNewMapName, true),
                (isSet ? "SortedSet" : "SortedMap", isSet ? lookup.kkTreeSetNewSortedSetName : lookup.kkTreeMapNewSortedMapName, true),
            ]
            for (parameterName, expectedCallee, copying) in cases {
                let constructor = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["java", "util", ownerName, "<init>"])
                fixture.symbols.setParentSymbol(owner, for: constructor)
                let parameterType = parameterName.map { name in
                    let parameter = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["java", "util", name])
                    return fixture.types.make(.classType(ClassType(classSymbol: parameter)))
                }
                fixture.symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: parameterType.map { [$0] } ?? [], returnType: ownerType), for: constructor
                )
                let argument = parameterType.map { arena.appendTemporary(type: $0) }
                for hasResult in [false, true] {
                    let result = hasResult ? arena.appendTemporary(type: ownerType) : nil
                    var body = KIRLoweringEmitContext()
                    var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                    #expect(pass.rewriteFactoryAndBuilderCall(
                        symbol: constructor, callee: fixture.interner.intern(ownerName),
                        arguments: [receiver] + (argument.map { [$0] } ?? []), result: result, thrownResult: thrown,
                        module: module, ctx: context, lookup: lookup, state: &state, loweredBody: &body
                    ))
                    let calls = kirCalls(in: body.instructions)
                    try #require(calls.count == 1)
                    let call = calls[0]
                    #expect(call.callee == expectedCallee && call.result == result && call.canThrow == copying)
                    #expect(call.thrownResult == (copying ? thrown : nil))
                    if let argument {
                        #expect(call.arguments == [argument] && body.instructions.count == 1)
                    } else {
                        let zero = try #require(call.arguments.first)
                        #expect(body.instructions.first == .constValue(result: zero, value: .intLiteral(0)))
                        #expect(arena.exprType(zero) == nil && body.instructions.count == 2)
                    }
                    if let result {
                        #expect(state.contains(isSet ? .set : .map, result))
                    }
                }
            }
        }
    }

    @Test
    func hashMapCopyAndLinkedAccessOrderKeepInitialConstructorBeforeMutation() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let context = KIRContext(
            diagnostics: DiagnosticEngine(), options: makeCompilationContext(inputs: [], includeStdlib: false).options,
            interner: fixture.interner, sema: fixture.sema
        )
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        for isCopy in [true, false] {
            let name = isCopy ? "HashMap" : "LinkedHashMap"
            let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "collections", name])
            let type = fixture.types.make(.classType(ClassType(classSymbol: owner)))
            let ctor = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["kotlin", "collections", name, "<init>"])
            fixture.symbols.setParentSymbol(owner, for: ctor)
            let parameterTypes = isCopy ? [type] : [fixture.types.intType, fixture.types.floatType, fixture.types.booleanType]
            fixture.symbols.setFunctionSignature(FunctionSignature(parameterTypes: parameterTypes, returnType: type), for: ctor)
            let arguments = parameterTypes.map { arena.appendTemporary(type: $0) }
            let result = arena.appendTemporary(type: type)
            var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
            if isCopy { state.insert(.map, arguments[0]) }
            var body = KIRLoweringEmitContext()
            #expect(pass.rewriteFactoryAndBuilderCall(
                symbol: ctor, callee: fixture.interner.intern(name), arguments: arguments, result: result, thrownResult: nil,
                module: module, ctx: context, lookup: lookup, state: &state, loweredBody: &body
            ))
            let calls = kirCalls(in: body.instructions)
            try #require(calls.count == 2)
            #expect(calls[0].callee == (isCopy ? lookup.kkHashMapOfName : lookup.kkLinkedHashMapOfName))
            #expect(calls[0].result == result && calls[0].index == 3 && !calls[0].canThrow)
            #expect(calls[0].arguments.compactMap(arena.expr) == [.intLiteral(0), .intLiteral(0), .intLiteral(0)])
            #expect(calls[1].arguments == [result, arguments.last!] && calls[1].canThrow == isCopy)
            if isCopy { #expect(calls[1].callee == lookup.kkMutableMapPutAllName) }
        }
    }

    @Test
    func ordinarySortedSetFactoryNamesDoNotTagUserObjectsAsRuntimeCollections() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Fake {
            open fun iterator(): String = "ordinary-fake"
        }
        fun sortedSetOf(marker: Int): Fake = Fake()
        fun TreeSet(marker: Int): Fake = Fake()
        fun renamed(marker: Int): Fake = Fake()
        fun userSorted(): String = sortedSetOf(1).iterator()
        fun userTree(): String = TreeSet(2).iterator()
        fun control(): String = renamed(3).iterator()
        fun sortedMapOf(marker: Int): Fake = Fake()
        fun TreeMap(marker: Int): Fake = Fake()
        fun userSortedMap(): String = sortedMapOf(4).iterator()
        fun userTreeMap(): String = TreeMap(5).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userSorted", "sortedSetOf"), ("userTree", "TreeSet"),
            ("control", "renamed"),
            ("userSortedMap", "sortedMapOf"), ("userTreeMap", "TreeMap"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }

    @Test
    func prescanKeepsExplicitResolverReadObservationsWithoutChangingOrdinaryProvenance() {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let ordinary = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["sample", "ordinary"])
        let ordinaryResult = arena.appendTemporary(type: nil)
        let mapResult = arena.appendTemporary(type: nil)
        let ordinaryName = fixture.interner.intern("ordinary")
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 8_000), name: fixture.interner.intern("caller"), params: [],
            returnType: fixture.types.unitType, body: [
                .call(symbol: ordinary, callee: ordinaryName, arguments: [], result: ordinaryResult, canThrow: false),
                .call(symbol: ordinary, callee: lookup.kkMapOfName, arguments: [], result: mapResult, canThrow: false),
                .returnUnit,
            ], isSuspend: false, isInline: false
        )
        func scan() -> CollectionLiteralLoweringSupport.CollectionRewriteState {
            var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
            CollectionLiteralLoweringSupport().collectInitialCollectionExprIDs(
                function: function, lookup: lookup, arena: arena, sema: fixture.sema,
                interner: fixture.interner, state: &state
            )
            return state
        }
        let regular = scan()
        let (observed, reads) = fixture.symbols.collectOverloadReads { scan() }
        #expect(regular.mapExprIDs == [mapResult.rawValue])
        #expect(observed.mapExprIDs == regular.mapExprIDs)
        #expect(observed.listExprIDs.isEmpty && observed.setExprIDs.isEmpty)
        #expect(reads.symbolVersions[ordinary] != nil)
    }

    @Test
    func constructorArgumentClassificationHandlesMissingDeclaredCandidateAndPreservesPrecedence() {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let context = KIRContext(
            diagnostics: DiagnosticEngine(), options: makeCompilationContext(inputs: [], includeStdlib: false).options,
            interner: fixture.interner, sema: fixture.sema
        )
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        func classType(_ name: String) -> TypeID {
            let symbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["java", "util", name])
            return fixture.types.make(.classType(ClassType(classSymbol: symbol)))
        }
        let sortedSetType = classType("SortedSet")
        let sortedMapType = classType("SortedMap")
        let setType = classType("Set")
        let mapType = classType("Map")
        let comparatorType = classType("Comparator")
        let receiver = arena.appendTemporary(type: nil)
        let sortedSet = arena.appendTemporary(type: sortedSetType)
        let sortedMap = arena.appendTemporary(type: sortedMapType)
        let set = arena.appendTemporary(type: setType)
        let map = arena.appendTemporary(type: mapType)
        let comparator = arena.appendTemporary(type: comparatorType)
        let unknown = arena.appendTemporary(type: nil)
        let noSignature = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["NoSignature", "<init>"])
        let noParameter = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["NoParameter", "<init>"])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: fixture.types.unitType), for: noParameter
        )
        let declaredComparator = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["DeclaredComparator", "<init>"])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [comparatorType], returnType: fixture.types.unitType), for: declaredComparator
        )
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.insert(.set, unknown)
        state.insert(.map, unknown)
        func setKind(_ symbol: SymbolID?, _ arg: KIRExprID) -> CollectionLiteralConstructionLoweringPass.TreeSetConstructorKind {
            pass.treeSetConstructorKind(symbol: symbol, arguments: [receiver, arg], module: module, state: state, ctx: context)
        }
        func mapKind(_ symbol: SymbolID?, _ arg: KIRExprID) -> CollectionLiteralConstructionLoweringPass.TreeMapConstructorKind {
            pass.treeMapConstructorKind(symbol: symbol, arguments: [receiver, arg], module: module, state: state, ctx: context)
        }
        // Each typed actual argument used to index candidates[1] when only candidates[0] existed.
        let unresolvedSymbols: [SymbolID?] = [nil, noSignature, noParameter]
        for unresolved in unresolvedSymbols {
            #expect(setKind(unresolved, sortedSet) == .sortedSet)
            #expect(setKind(unresolved, set) == .collection)
            #expect(setKind(unresolved, comparator) == .emptyOrComparator)
            #expect(mapKind(unresolved, sortedMap) == .sortedMap)
            #expect(mapKind(unresolved, map) == .map)
            #expect(mapKind(unresolved, comparator) == .emptyOrComparator)
            #expect(setKind(unresolved, unknown) == .collection)
            #expect(mapKind(unresolved, unknown) == .map)
        }
        #expect(setKind(declaredComparator, sortedSet) == .emptyOrComparator)
        #expect(mapKind(declaredComparator, sortedMap) == .emptyOrComparator)
    }
}
