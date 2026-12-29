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
