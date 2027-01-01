#if canImport(Testing)
import Testing
@testable import CompilerTestSupport
@testable import CompilerCore
import RuntimeABI

/// Base suite for the `LoweringABIAndPropertyRegressionTests+*` extension
/// files. The shared `runLowering` fixture it used to hold now lives in
/// `TestSupport/Pipeline.swift`, where every lowering suite can reach it.
@Suite
struct LoweringABIAndPropertyRegressionTests {}

extension LoweringABIAndPropertyRegressionTests {
    @Test(arguments: ["unique", "ambiguous", "late"])
    func linkedListBridgeSnapshotIgnoresNonfunctionsAndLateConflicts(mode: String) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        defer { symbols.setLazyImportedMetadataLoader(nil) }
        let link = "__kk_mutable_list_add_at"
        let callee = interner.intern(link)
        let signature = FunctionSignature(
            parameterTypes: [types.anyType, types.intType, types.anyType], returnType: types.unitType
        )
        func declare(_ kind: SymbolKind, _ name: String) -> SymbolID {
            let id = interner.intern(name)
            let symbol = symbols.define(kind: kind, name: id, fqName: [id], declSite: nil,
                                        visibility: .public, flags: [.importedLibrary])
            symbols.setExternalLinkName(link, for: symbol)
            return symbol
        }
        let first = declare(.function, "first")
        let conflicting = FunctionSignature(
            parameterTypes: [types.anyType, types.intType, types.doubleType], returnType: types.unitType
        )
        let decoy = declare(.property, "decoy")
        symbols.setFunctionSignature(conflicting, for: decoy)
        if mode == "ambiguous" {
            let second = declare(.function, "second")
            symbols.setFunctionSignature(conflicting, for: second)
        }
        if mode == "late" {
            symbols.setLazyImportedMetadataLoader { symbol in
                if symbol == first {
                    symbols.setFunctionSignature(signature, for: first)
                    let late = declare(.function, "late")
                    symbols.setFunctionSignature(conflicting, for: late)
                }
            }
        } else {
            symbols.setFunctionSignature(signature, for: first)
        }
        let before = symbols.symbols(ofKind: .function)
        #expect(before == symbols.allSymbols().filter { $0.kind == .function }.map(\.id))
        let arena = KIRArena()
        let receiver = arena.appendTemporary(type: types.anyType)
        let index = arena.appendTemporary(type: types.intType)
        let element = arena.appendTemporary(type: types.doubleType)
        let functionName = interner.intern("caller")
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 100), name: functionName,
            params: [], returnType: types.unitType, body: [
                .call(callee: callee, arguments: [receiver, index, element], result: nil, canThrow: true),
                .returnUnit,
            ], isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let body = try findKIRFunctionBody(named: "caller", in: module, interner: interner)
        let call = try #require(loweringCalls(in: body).first { $0.callee == callee })
        try #require(call.arguments.count == 3)
        #expect(call.arguments[0] == receiver)
        #expect(call.arguments[1] == index)
        if mode == "ambiguous" {
            #expect(call.arguments[2] == element)
        } else {
            #expect(call.arguments[2] != element)
            #expect(arena.exprType(call.arguments[2]) == types.anyType)
        }
        if mode == "late" {
            #expect(symbols.symbols(ofKind: .function).count == before.count + 1)
        }
    }

    @Test
    func testListViewChecksMatchLegacyIndicesForEveryRuntimeABI() {
        let interner = StringInterner()
        let actual = ABILoweringPass().listViewCheckedArguments(interner: interner)
        let parameterNames: Set<String> = ["listRaw", "collRaw", "collectionRaw", "iterableRaw"]
        let selfCheckingBridges: Set<String> = [
            "__kk_list_check_modification", "__kk_list_get", "__kk_list_size_checked", "kk_list_iterator_at", "kk_list_subList",
            "__kk_list_as_reversed", "__kk_mutable_list_as_reversed",
            "__kk_mutable_list_set", "__kk_mutable_list_add", "__kk_mutable_list_add_at",
            "__kk_mutable_list_addAll_at", "__kk_mutable_list_removeAt",
        ]
        var expected: [InternedString: [Int]] = [:]
        for spec in RuntimeABISpec.allFunctions {
            if selfCheckingBridges.contains(spec.name) {
                expected[interner.intern(spec.name)] = []
                continue
            }
            let indices = spec.parameters.indices.filter { parameterNames.contains(spec.parameters[$0].name) }
            if !indices.isEmpty {
                expected[interner.intern(spec.name)] = indices
            }
        }
        expected[interner.intern("__kk_range_iterator")] = [0]
        expected[interner.intern("__kk_range_for_in_iterator")] = [0]

        for name in Set(actual.keys).union(expected.keys) {
            #expect(actual[name] == expected[name], "ListView checks for \(interner.resolve(name))")
        }
    }

    @Test
    func testListViewChecksInsertOnlyTheRequiredChecksForResolvedMembers() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let arena = KIRArena()

        func defineMember(_ name: String, abi: RuntimeABIFunctionSpec? = nil) -> SymbolID {
            let symbol = symbols.define(
                kind: .function, name: interner.intern(name),
                fqName: interner.internQualifiedName("kotlin.collections.MutableList.\(name)"),
                declSite: nil, visibility: .public
            )
            if let abi { symbols.setExternalLinkName(abi.name, for: symbol) }
            return symbol
        }

        let subListABI = try loweringRuntimeABI("list_subList")
        let addAllABI = try loweringRuntimeABI("mutable_list_addAll")
        let subList = defineMember("subList", abi: subListABI)
        let addAll = defineMember("addAll", abi: addAllABI)
        let remove = defineMember("remove")
        let sizeABI = try loweringRuntimeABI("list_size_checked")
        let size = symbols.define(
            kind: .property, name: interner.intern("size"),
            fqName: interner.internQualifiedName("kotlin.collections.List.size"),
            declSite: nil, visibility: .public
        )
        symbols.setExternalLinkName(sizeABI.name, for: size)
        symbols.setPropertyType(types.intType, for: size)
        let sizeName = interner.intern(sizeABI.name)
        let subListName = interner.intern("subList")
        let addAllName = interner.intern("addAll")
        let removeName = interner.intern("remove")
        let checkName = interner.intern(try loweringRuntimeABI("list_check_modification").name)

        let list = arena.appendTemporary(type: types.anyType)
        let view = arena.appendTemporary(type: types.anyType)
        let otherCollection = arena.appendTemporary(type: types.anyType)
        let from = arena.appendExpr(.intLiteral(0), type: types.intType)
        let to = arena.appendExpr(.intLiteral(1), type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7901), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                .call(symbol: subList, callee: subListName, arguments: [list, from, to],
                      result: view, canThrow: true),
                .call(symbol: addAll, callee: addAllName, arguments: [view, otherCollection],
                      result: nil, canThrow: false),
                .call(symbol: remove, callee: removeName, arguments: [view, list],
                      result: nil, canThrow: false),
                .call(symbol: size, callee: sizeName, arguments: [view],
                      result: nil, canThrow: true),
                .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let body = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        let targetCallees: Set = [subListName, addAllName, removeName, checkName, sizeName]
        let calls = loweringCalls(in: body).filter { targetCallees.contains($0.callee) }
        #expect(calls.map(\.callee) == [subListName, checkName, checkName, addAllName, checkName, removeName, sizeName])
        #expect(calls.filter { $0.callee == checkName }.map(\.arguments) == [[view], [otherCollection], [view]])
    }
}
#endif

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListViewCheckIdempotenceTests {
    @Test
    func abiLoweringReusesAnAlreadyExpandedDirectExceptionEdge() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let receiver = arena.appendExpr(.temporary(0), type: types.nullableAnyType)
        let thrown = arena.appendExpr(.temporary(1), type: types.nullableAnyType)
        let iterator = arena.appendExpr(.temporary(2), type: types.nullableAnyType)
        let check = interner.intern(try loweringRuntimeABI("list_check_modification").name)
        let iteratorCallee = interner.intern(try loweringRuntimeABI("iterable_iterator").name)
        let existing = KIRInstruction.call(
            callee: check, arguments: [receiver], result: nil,
            canThrow: true, thrownResult: thrown
        )
        let edge = KIRInstruction.jumpIfNotNull(value: thrown, target: 1)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 7900), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                existing, edge,
                .call(callee: iteratorCallee, arguments: [receiver], result: iterator,
                      canThrow: true, thrownResult: thrown),
                edge, .returnUnit, .label(1), .rethrow(value: thrown),
            ],
            isSuspend: false, isInline: false
        )
        let id = arena.appendDecl(.function(caller))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [id])], arena: arena)
        let context = try runLowering(module: module, interner: interner, moduleName: "ImportedCheckedIterator")
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
        let checks = lowered.body.indices.filter { lowered.body[$0] == existing }
        try #require(checks.count == 1)
        #expect(lowered.body[checks[0] + 1] == edge)
        #expect(lowered.body.contains {
            if case let .call(_, callee, args, _, _, thrownResult, _, _) = $0 {
                return callee == iteratorCallee && args == [receiver] && thrownResult == thrown
            }
            return false
        })
    }

    @Test
    func onlyIdenticalAdjacentChecksWithAnUnmodifiedReceiverAreReused() {
        let interner = StringInterner()
        let callee = interner.intern("__kk_list_check_modification")
        let receiver = KIRExprID(rawValue: 0)
        let otherReceiver = KIRExprID(rawValue: 1)
        let thrown = KIRExprID(rawValue: 2)
        let otherThrown = KIRExprID(rawValue: 3)
        let edge = KIRInstruction.jumpIfNotNull(value: thrown, target: 7)
        let otherEdge = KIRInstruction.jumpIfNotNull(value: thrown, target: 8)
        let otherThrownEdge = KIRInstruction.jumpIfNotNull(value: otherThrown, target: 7)
        let aliasEdge = KIRInstruction.jumpIfNotNull(value: receiver, target: 7)

        func check(_ arg: KIRExprID, _ slot: KIRExprID?) -> KIRInstruction {
            .call(callee: callee, arguments: [arg], result: nil, canThrow: true, thrownResult: slot)
        }
        func append(
            _ body: [KIRInstruction], receiver: KIRExprID = receiver,
            thrownResult: KIRExprID? = thrown, continuation: [KIRInstruction] = [edge]
        ) -> [KIRInstruction] {
            var output = KIRLoweringEmitContext(body)
            ABILoweringPass().appendListViewChecks(
                arguments: [receiver], checkedIndices: [0], thrownResult: thrownResult,
                followingInstructions: continuation[...], checkCallee: callee, newBody: &output
            )
            return output.instructions
        }
        let existing = [check(receiver, thrown), edge]
        #expect(append(existing) == existing)

        let other = [check(otherReceiver, thrown), edge]
        #expect(append(other) == other + existing)
        let differentSlot = [check(receiver, otherThrown), otherThrownEdge]
        #expect(append(differentSlot) == differentSlot + existing)
        let differentTarget = [check(receiver, thrown), otherEdge]
        #expect(append(differentTarget) == differentTarget + existing)

        let intervening: [KIRInstruction] = [
            .label(9),
            .copy(from: otherReceiver, to: receiver),
            .call(callee: interner.intern("__kk_mutable_list_add"), arguments: [receiver, otherReceiver],
                  result: nil, canThrow: true, thrownResult: thrown),
        ]
        for barrier in intervening {
            let prefix = existing + [barrier]
            #expect(append(prefix) == prefix + existing)
        }

        // A check may write the receiver if the exception slot aliases it.
        let aliased = [check(receiver, receiver), aliasEdge]
        #expect(append(aliased, thrownResult: receiver, continuation: [aliasEdge]) == aliased + aliased)
        // A longer selected prefix can mutate the receiver, so even an
        // identical pair cannot be assumed to validate the same value.
        let copyingEdge = [KIRInstruction.copy(from: otherReceiver, to: receiver), edge]
        let copied = [check(receiver, thrown)] + copyingEdge
        #expect(append(copied, continuation: copyingEdge) == copied + copied)
        // No explicit exception edge: keep this existing compatibility path.
        let noEdge = [check(receiver, nil)]
        #expect(append(noEdge, thrownResult: nil, continuation: []) == noEdge + noEdge)
    }
}
