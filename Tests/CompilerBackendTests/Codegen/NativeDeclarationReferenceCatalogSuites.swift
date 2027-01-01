@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing

@Suite
struct NativeFunctionDemandDeclarationTests {
    @Test(arguments: [2, 4])
    func sharedCatalogBoundsActualFunctionDeclarationsAcrossMergedWorkerSlices(jobs: Int) throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let count = 64
        let target = SymbolID(rawValue: Int32(count - 1))
        let names = (0 ..< count).map { interner.intern("function\(String(format: "%03d", $0))") }
        // Deliberately register in reverse order, distinct from sorted body slices.
        for index in (0 ..< count).reversed() {
            let symbol = SymbolID(rawValue: Int32(index))
            let body: [KIRInstruction] = symbol == target ? [.returnUnit] : [
                .call(symbol: target, callee: names[count - 1], arguments: [], result: nil, canThrow: false),
                .returnUnit,
            ]
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: names[index], params: [], returnType: types.unitType,
                body: body, isSuspend: false, isInline: false
            )))
        }
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
            module: KIRModule(files: [], arena: arena), interner: interner,
            moduleName: "MergedDemandCounts", typeSystem: types, parallelJobs: jobs
        )
        let rows = emitter.emittableFunctionNames()
        let sorted = rows.sorted { $0.1 < $1.1 }
        let catalog = NativeEmitter.FunctionDeclarationCatalog(rows: rows, interner: interner)
        try #require(catalog.supportsDemandDeclarations)
        #expect(catalog.entriesBySymbol[target]?.ordinal == 0)
        let invalid = NativeEmitter.FunctionDeclarationCatalog(rows: rows + [rows[0]], interner: interner)
        #expect(!invalid.supportsDemandDeclarations)
        var eagerCount = 0
        var demandCount = 0
        let chunkSize = (count + jobs - 1) / jobs
        func emit(_ functions: ArraySlice<(KIRFunction, String)>, catalog: NativeEmitter.FunctionDeclarationCatalog?) throws -> (Int, String) {
            let partition = try emitter.emitFunctionPartitionModule(functions: functions, runtimeCallbackRawABISymbols: [], catalog: catalog)
            defer {
                bindings.disposeModule(partition.module)
                bindings.disposeContext(partition.context)
            }
            // Count actual LLVM function objects, not just references in KIR.
            let materialized = rows.filter { bindings.getNamedFunction(module: partition.module, name: $0.1) != nil }.count
            return (materialized, try #require(bindings.printModule(partition.module)))
        }
        for index in 0 ..< jobs {
            let functions = sorted[(index * chunkSize) ..< min((index + 1) * chunkSize, count)]
            let eager = try emit(functions, catalog: nil)
            let demand = try emit(functions, catalog: catalog)
            eagerCount += eager.0
            demandCount += demand.0
            #expect(eager.0 == count)
            #expect(demand.0 == functions.count + (functions.contains { $0.0.symbol == target } ? 0 : 1))
            if index == 0 {
                let fallback = try emit(functions, catalog: invalid)
                #expect(fallback.0 == eager.0)
                #expect(fallback.1 == eager.1)
            }
        }
        #expect(eagerCount == count * jobs)
        #expect(demandCount == count + jobs - 1)
    }

    enum AddressPlacement: CaseIterable {
        case none, arena, instruction, both
    }

    @Test(arguments: AddressPlacement.allCases, [false, true])
    func externalLinkIndexUsesOnlyFunctionSnapshotsAndKeepsAmbiguity(
        placement: AddressPlacement, unresolved: Bool
    ) throws {
        let arenaAddress = placement == .arena || placement == .both
        let instructionAddress = placement == .instruction || placement == .both
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let symbols = SymbolTable()
        func declare(_ kind: SymbolKind, _ name: String, link: String) -> SymbolID {
            let id = interner.intern(name)
            let symbol = symbols.define(kind: kind, name: id, fqName: [id],
                                        declSite: nil, visibility: .public)
            symbols.setExternalLinkName(link, for: symbol)
            return symbol
        }
        _ = declare(.property, "ignoredProperty", link: "unique")
        let unique = declare(.function, "uniqueFunction", link: "unique")
        for index in 0..<128 {
            _ = declare(.class, "Decoy\(index)", link: "unique")
        }
        _ = declare(.function, "firstAmbiguous", link: "ambiguous")
        _ = declare(.function, "secondAmbiguous", link: "ambiguous")
        _ = declare(.function, "empty", link: "")
        _ = declare(.function, "thirdAmbiguous", link: "ambiguous")
        let expected = symbols.allSymbols().filter { $0.kind == .function }.map(\.id)
        #expect(symbols.symbols(ofKind: .function) == expected)
        #expect(expected.count == 5)
        #expect(symbols.allSymbols().count == 134)
        var lazyLoads: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { lazyLoads.append($0) }
        let arena = KIRArena()
        let name = unresolved ? InternedString.invalid : interner.intern("unique")
        if arenaAddress {
            _ = arena.appendExpr(.externSymbolAddress(name))
        }
        if instructionAddress {
            let types = TypeSystem()
            let result = arena.appendTemporary(type: types.longType)
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 900), name: interner.intern("addressUser"),
                params: [], returnType: types.unitType,
                body: [.constValue(result: result, value: .externSymbolAddress(name)), .returnUnit],
                isSuspend: false, isInline: false
            )))
        }
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
            module: KIRModule(files: [], arena: arena), interner: interner,
            moduleName: "ExternalLinkIndex", symbols: symbols
        )
        #expect(emitter.externalFunctionSymbolsByLinkName == (arenaAddress || instructionAddress ? ["unique": unique] : [:]))
        #expect(lazyLoads.isEmpty)
    }

    @Test
    func partitionDeclaresOwnedFunctionsAndReferencedTargetsOnly() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let overloadName = interner.intern("choose")
        let input = arena.appendTemporary(type: types.intType)
        let result = arena.appendTemporary(type: types.intType)
        let symbolAddress = arena.appendTemporary(type: types.longType)
        let namedAddress = arena.appendTemporary(type: types.longType)
        let selectedParameter = SymbolID(rawValue: 100)
        let selectedReturn = arena.appendExpr(.symbolRef(selectedParameter), type: types.intType)
        let unrelatedReturn = arena.appendExpr(.intLiteral(0), type: types.intType)
        let rawParameter = SymbolID(rawValue: 102)
        let rawReturn = arena.appendExpr(.symbolRef(rawParameter), type: types.stringType)
        let selected = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: overloadName,
            params: [KIRParameter(symbol: selectedParameter, type: types.intType)],
            returnType: types.intType, body: [.returnValue(selectedReturn)], isSuspend: false, isInline: false
        )
        let unrelatedOverload = KIRFunction(
            symbol: SymbolID(rawValue: 2), name: overloadName,
            params: [KIRParameter(symbol: SymbolID(rawValue: 101), type: types.longType)],
            returnType: types.intType, body: [.returnValue(unrelatedReturn)], isSuspend: false, isInline: false
        )
        let addressTarget = KIRFunction(
            symbol: SymbolID(rawValue: 3), name: interner.intern("addressTarget"),
            params: [], returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
        )
        let rawTarget = KIRFunction(
            symbol: SymbolID(rawValue: 4), name: interner.intern("rawCallback"),
            params: [KIRParameter(symbol: rawParameter, type: types.stringType)],
            returnType: types.stringType, body: [.returnValue(rawReturn)], isSuspend: false, isInline: false
        )
        let directTarget = KIRFunction(
            symbol: SymbolID(rawValue: 6), name: interner.intern("directTarget"),
            params: [], returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
        )
        let moduleName = "Demand"
        let rawLinkName = CodegenSymbolSupport.cFunctionSymbol(for: rawTarget, interner: interner, moduleName: moduleName)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 5), name: interner.intern("caller"),
            params: [], returnType: types.intType,
            body: [
                .call(symbol: directTarget.symbol, callee: directTarget.name, arguments: [], result: nil, canThrow: false),
                .constValue(result: input, value: .intLiteral(7)),
                .call(callee: overloadName, arguments: [input], result: result, canThrow: false),
                // A deliberately unresolved external ABI probe exercises the untyped declaration cache.
                .call(callee: interner.intern("fixture_external_probe"), arguments: [input], result: nil, canThrow: false),
                .call(callee: interner.intern("fixture_external_probe"), arguments: [input], result: nil, canThrow: false),
                .constValue(result: symbolAddress, value: .symbolRef(addressTarget.symbol)),
                .constValue(result: namedAddress, value: .externSymbolAddress(interner.intern(rawLinkName))),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        for function in [unrelatedOverload, selected, addressTarget, rawTarget, directTarget, caller] {
            _ = arena.appendDecl(.function(function))
        }
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
            module: KIRModule(files: [], arena: arena), interner: interner, moduleName: moduleName,
            typeSystem: types
        )
        let catalog = NativeEmitter.FunctionDeclarationCatalog(rows: emitter.emittableFunctionNames(), interner: interner)
        #expect(catalog.supportsDemandDeclarations)
        let callerEntry = try #require(catalog.entriesBySymbol[caller.symbol])
        let selectedEntry = try #require(catalog.entriesBySymbol[selected.symbol])
        let unrelatedEntry = try #require(catalog.entriesBySymbol[unrelatedOverload.symbol])
        let addressEntry = try #require(catalog.entriesBySymbol[addressTarget.symbol])
        let directEntry = try #require(catalog.entriesBySymbol[directTarget.symbol])
        let functions = ArraySlice([(caller, callerEntry.linkName)])
        let partition = try emitter.emitFunctionPartitionModule(
            functions: functions, runtimeCallbackRawABISymbols: [rawTarget.symbol], catalog: catalog
        )
        defer {
            bindings.disposeModule(partition.module)
            bindings.disposeContext(partition.context)
        }
        for linkName in [callerEntry.linkName, selectedEntry.linkName, addressEntry.linkName, directEntry.linkName, rawLinkName] {
            #expect(bindings.getNamedFunction(module: partition.module, name: linkName) != nil)
        }
        #expect(bindings.getNamedFunction(module: partition.module, name: unrelatedEntry.linkName) == nil)
        let demandIR = try #require(bindings.printModule(partition.module))
        #expect(demandIR.contains("declare i64 @\(rawLinkName)(i64, ptr)"))
        #expect(demandIR.components(separatedBy: "declare i64 @fixture_external_probe(i64)").count - 1 == 1)
        #expect(demandIR.components(separatedBy: "call i64 @fixture_external_probe(i64 ").count - 1 == 2)
        // Derive the traced frame entry's export from the existing ABI registry.
        let tracedFrameEntries = RuntimeABISpec.gcFunctions.filter {
            $0.parameters.map(\.name) == [
                "rootSlots", "rootCount", "classNameRaw", "methodNameRaw", "fileNameRaw", "line",
            ]
        }
        try #require(tracedFrameEntries.count == 1)
        let tracedFrameEntry = try #require(tracedFrameEntries.first)
        let frameEntry = try #require(demandIR.split(separator: "\n").first {
            $0.hasPrefix("declare i64 @\(tracedFrameEntry.name)(")
        })
        #expect(frameEntry.contains("(ptr, i64, i64, i64, i64, i64)")
            || frameEntry.contains("(i8*, i64, i64, i64, i64, i64)"))
        #expect(demandIR.components(separatedBy: "\n").contains {
            $0.contains("call i64 @\(selectedEntry.linkName)(")
        })

        let eager = try emitter.emitFunctionPartitionModule(
            functions: functions, runtimeCallbackRawABISymbols: [rawTarget.symbol]
        )
        defer {
            bindings.disposeModule(eager.module)
            bindings.disposeContext(eager.context)
        }
        let eagerIR = try #require(bindings.printModule(eager.module))
        #expect(bindings.getNamedFunction(module: eager.module, name: unrelatedEntry.linkName) != nil)
        func definedBody(_ ir: String) -> Substring? {
            guard let start = ir.range(of: "define i64 @\(callerEntry.linkName)("),
                  let end = ir.range(of: "\n}", range: start.lowerBound..<ir.endIndex)
            else { return nil }
            return ir[start.lowerBound..<end.upperBound]
        }
        #expect(definedBody(demandIR) != nil)
        #expect(definedBody(demandIR) == definedBody(eagerIR))
    }

    @Test
    func catalogReservesExactNameWithoutMaterializingAndRejectsConflicts() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let types = TypeSystem()
        func function(_ id: Int32) -> KIRFunction {
            KIRFunction(
                symbol: SymbolID(rawValue: id), name: interner.intern("same"),
                params: [], returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
            )
        }
        let owned = function(1)
        let demanded = function(2)
        let unused = function(3)
        let rows = [(owned, "kk_fn_owned"), (demanded, "kk_fn_demanded"), (unused, "kk_fn_unused")]
        let catalog = NativeEmitter.FunctionDeclarationCatalog(rows: rows, interner: interner)
        let lookup = NativeEmitter.FunctionLookupKey(name: "same", parameterCount: 0)
        #expect(catalog.functionsByLookupKey[lookup]?.map(\.symbol) == [owned.symbol, demanded.symbol, unused.symbol])
        let context = try #require(bindings.createContext())
        defer { bindings.disposeContext(context) }
        let module = try #require(bindings.createModule(name: "Demand", context: context))
        defer { bindings.disposeModule(module) }
        let int64 = try #require(bindings.int64Type(context: context))
        let internalType = try #require(bindings.functionType(returnType: int64, parameters: [], isVarArg: false))
        let externalType = try #require(bindings.functionType(returnType: int64, parameters: [int64], isVarArg: false))
        var materialized: [SymbolID] = []
        let declarations = NativeEmitter.DemandFunctionDeclarations(catalog: catalog, ownedSymbols: [owned.symbol]) { entry, isDefinedHere in
            let value = try #require(bindings.addFunction(module: module, name: entry.linkName, functionType: internalType))
            #expect(isDefinedHere == (entry.function.symbol == owned.symbol))
            materialized.append(entry.function.symbol)
            return NativeEmitter.LLVMFunction(value: value, type: internalType)
        }
        let access = NativeEmitter.InternalFunctionAccess.demand(declarations)
        try declarations.declareOwnedFunctions()
        #expect(declarations.materializedCount == 1)
        #expect(access.contains(demanded.symbol))
        #expect(access.hasNamedFunction("kk_fn_demanded", bindings: bindings, module: module))
        #expect(declarations.materializedCount == 1)
        let reserved = try #require(access.externalFunctionValue(
            named: "kk_fn_demanded", functionType: externalType, bindings: bindings, module: module
        ))
        #expect(access[demanded.symbol]?.value == reserved)
        #expect(access[demanded.symbol]?.type == internalType)
        #expect(declarations.materializedCount == 2)
        #expect(materialized == [owned.symbol, demanded.symbol])
        #expect(bindings.getNamedFunction(module: module, name: "kk_fn_unused") == nil)
        #expect(access.hasNamedFunction("kk_fn_unused", bindings: bindings, module: module))
        #expect(!NativeEmitter.FunctionDeclarationCatalog(rows: [rows[0], rows[0]], interner: interner).supportsDemandDeclarations)
        #expect(!NativeEmitter.FunctionDeclarationCatalog(
            rows: [(owned, "kk_fn_same"), (demanded, "kk_fn_same")], interner: interner
        ).supportsDemandDeclarations)
        #expect(!NativeEmitter.FunctionDeclarationCatalog(
            rows: [(owned, "kk_global_root_slot_collision")], interner: interner
        ).supportsDemandDeclarations)

        let longName = "kk_fn_" + String(repeating: "é", count: 48)
        let utf8Catalog = NativeEmitter.FunctionDeclarationCatalog(
            rows: [(owned, "kk_fn_é"), (demanded, "kk_fn_e\u{301}"), (unused, longName)], interner: interner
        )
        #expect(utf8Catalog.supportsDemandDeclarations)
        #expect(utf8Catalog.symbol(named: "kk_fn_é") == owned.symbol)
        #expect(utf8Catalog.symbol(named: "kk_fn_e\u{301}") == demanded.symbol)
        #expect(utf8Catalog.symbol(named: longName) == unused.symbol)
        #expect(utf8Catalog.symbol(named: longName + "\0ignored") == unused.symbol)
        #expect(utf8Catalog.symbol(named: longName + "missing") == nil)

        let cNameCollision = NativeEmitter.FunctionDeclarationCatalog(
            rows: [(owned, "kk_fn_same\0first"), (demanded, "kk_fn_same\0second")], interner: interner
        )
        #expect(!cNameCollision.supportsDemandDeclarations)
        #expect(cNameCollision.symbol(named: "kk_fn_same") == demanded.symbol)
        #expect(cNameCollision.symbol(named: "kk_fn_same\0other") == demanded.symbol)

        enum DeclarationFailure: Error { case allocation }
        let failing = NativeEmitter.InternalFunctionAccess.demand(
            NativeEmitter.DemandFunctionDeclarations(catalog: catalog, ownedSymbols: []) { _, _ in
                throw DeclarationFailure.allocation
            }
        )
        #expect(failing.contains(unused.symbol))
        #expect(failing.externalFunctionValue(
            named: "kk_fn_unused", functionType: externalType, bindings: bindings, module: module
        ) == nil)
        #expect(bindings.getNamedFunction(module: module, name: "kk_fn_unused") == nil)
        #expect(throws: DeclarationFailure.self) { try failing.rethrowFirstError() }
    }
}

@Suite
struct NativeIteratorResultDiscardTests {
    @Test
    func unusedAndNilIteratorResultsDiscardButLiveAndDeadTailReadsRetainValue() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let next = try runtimeABICallee("iterator_next")
        let discard = try runtimeABICallee("iterator_next_discard")
        let callee = interner.intern(next)
        let iterator = arena.appendTemporary(type: types.intType)
        let unused = arena.appendTemporary(type: types.intType)
        let live = arena.appendTemporary(type: types.intType)
        let tailRead = arena.appendTemporary(type: types.intType)
        let tailCopy = arena.appendTemporary(type: types.intType)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("consume"),
            params: [], returnType: types.intType,
            body: [
                .constValue(result: iterator, value: .intLiteral(0)),
                .call(callee: callee, arguments: [iterator], result: unused, canThrow: true),
                .call(callee: callee, arguments: [iterator], result: live, canThrow: true),
                .call(callee: callee, arguments: [iterator], result: nil, canThrow: true),
                .call(callee: callee, arguments: [iterator], result: tailRead, canThrow: true),
                .returnValue(live),
                .copy(from: tailRead, to: tailCopy),
            ], isSuspend: false, isInline: false
        )
        _ = arena.appendDecl(.function(caller))
        let routes = try callRoutes(in: arena, interner: interner, types: types, names: [next, discard])
        #expect(routes == [discard, next, discard, next])
    }

    enum IntRoundTrip: CaseIterable {
        case unused, boxRead, valueRead, deadTail, selectedBox, selectedUnbox, separated
    }

    @Test(arguments: IntRoundTrip.allCases)
    func onlyUnusedIntRoundTripsAreDiscarded(scenario: IntRoundTrip) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let box = try runtimeABICallee("box_int")
        let unbox = try runtimeABICallee("unbox_int")
        let index = arena.appendTemporary(type: types.intType)
        let boxed = arena.appendTemporary(type: types.anyType)
        let value = arena.appendTemporary(type: types.intType)
        let selected = SymbolID(rawValue: 2)
        var body: [KIRInstruction] = [
            .constValue(result: index, value: .intLiteral(128)),
            .call(
                symbol: scenario == .selectedBox ? selected : nil, callee: interner.intern(box),
                arguments: [index], result: boxed, canThrow: false
            ),
            .call(
                symbol: scenario == .selectedUnbox ? selected : nil, callee: interner.intern(unbox),
                arguments: [boxed], result: value, canThrow: false
            ),
        ]
        if scenario == .separated { body.insert(.nop, at: 2) }
        if scenario == .boxRead { body.append(.copy(from: boxed, to: arena.appendTemporary(type: types.anyType))) }
        body.append(.returnValue(scenario == .valueRead ? value : index))
        if scenario == .deadTail { body.append(.copy(from: value, to: arena.appendTemporary(type: types.intType))) }
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("consume"),
            params: [], returnType: types.intType, body: body, isSuspend: false, isInline: false
        )))
        let routes = try callRoutes(in: arena, interner: interner, types: types, names: [box, unbox])
        #expect(routes == (scenario == .unused ? [] : [box, unbox]))
    }

    private func callRoutes(
        in arena: KIRArena, interner: StringInterner, types: TypeSystem, names: [String]
    ) throws -> [String] {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
            module: KIRModule(files: [], arena: arena), interner: interner,
            moduleName: "UnusedCallResults", typeSystem: types
        )
        let partition = try emitter.emitFunctionPartitionModule(
            functions: ArraySlice(emitter.emittableFunctionNames()), runtimeCallbackRawABISymbols: []
        )
        defer {
            bindings.disposeModule(partition.module)
            bindings.disposeContext(partition.context)
        }
        let ir = try #require(bindings.printModule(partition.module))
        let callLines = ir.components(separatedBy: "\n").filter { $0.contains("call ") }
        return callLines.compactMap { line in names.first { line.contains("@\($0)(") } }
    }
}

@Suite
struct ImportedGlobalReferenceCatalogTests {
    private func makeModule(
        base: Int32, interner: StringInterner, types: TypeSystem
    ) -> (KIRModule, Set<SymbolID>) {
        let arena = KIRArena()
        let load = SymbolID(rawValue: base)
        let store = SymbolID(rawValue: base + 1)
        let constant = SymbolID(rawValue: base + 2)
        let expression = SymbolID(rawValue: base + 3)
        let unreferenced = SymbolID(rawValue: base + 4)
        let callTarget = SymbolID(rawValue: base + 5)
        let result = arena.appendTemporary(type: types.intType)
        _ = arena.appendExpr(.symbolRef(expression))
        _ = arena.appendExpr(.symbolRef(load))
        _ = arena.appendExpr(.externSymbolAddress(interner.intern("unrelatedExternalAddress")))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: unreferenced, type: types.intType)))
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: base + 6), name: interner.intern("caller"),
            params: [], returnType: types.unitType,
            body: [
                .loadGlobal(result: result, symbol: load),
                .storeGlobal(value: result, symbol: store),
                .constValue(result: result, value: .symbolRef(constant)),
                .loadGlobal(result: result, symbol: load),
                .call(symbol: callTarget, callee: interner.intern("unrelated"), arguments: [],
                      result: nil, canThrow: false),
                .returnUnit,
            ], isSuspend: false, isInline: false
        )))
        return (KIRModule(files: [], arena: arena), [load, store, constant, expression])
    }

    @Test
    func discoveryIncludesEachOriginalReferenceFormAndDeduplicatesIDs() {
        let (module, expected) = makeModule(base: 100, interner: StringInterner(), types: TypeSystem())
        let references = NativeEmitter.collectReferenceInventory(module: module)
        #expect(references.importedGlobals == expected)
        #expect(references.hasExternalAddress)
    }

    @Test
    func eachEmitterUsesItsOwnModuleSnapshot() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let types = TypeSystem()
        let (first, firstExpected) = makeModule(base: 100, interner: interner, types: types)
        let (second, secondExpected) = makeModule(base: 200, interner: interner, types: types)
        func emitter(for module: KIRModule) -> NativeEmitter {
            NativeEmitter(
                target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
                module: module, interner: interner, typeSystem: types
            )
        }
        let firstEmitter = emitter(for: first)
        let secondEmitter = emitter(for: second)
        #expect(firstEmitter.importedGlobalReferenceCandidates == firstExpected)
        #expect(secondEmitter.importedGlobalReferenceCandidates == secondExpected)
        #expect(firstEmitter.importedGlobalReferenceCandidates.isDisjoint(with: secondEmitter.importedGlobalReferenceCandidates))
    }
}
