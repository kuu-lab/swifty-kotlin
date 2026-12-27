@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SortedSetFactoryProvenanceIdentityTests {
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
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userSorted", "sortedSetOf"), ("userTree", "TreeSet"),
            ("control", "renamed"),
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
