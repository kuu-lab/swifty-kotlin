#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedCallExpectedTypeLeanMigrationTests {
    @Test
    func overloadRefinesNestedSelectorToTheExpectedElementType() throws {
        let context = try semaContext(from: """
        class KeySelector<T>(val select: (T) -> Int)
        fun <T> selectorBy(key: (T) -> Int): KeySelector<T> = KeySelector(key)
        fun pick(value: Int, key: KeySelector<in Int>): Int = value
        fun pick(value: Int): Int = 0
        fun pick(value: Int, limit: String): Int = 1
        fun main(): Int = pick(3, selectorBy { -it })
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let selector = try #require(nameRefCallExprID(named: "selectorBy", in: ast, interner: context.interner))
        let pick = try #require(nameRefCallExprID(named: "pick", in: ast, interner: context.interner))
        let chosen = try #require(sema.bindings.callBinding(for: pick)?.chosenCallee)
        let parameters = try #require(sema.symbols.functionSignature(for: chosen)?.parameterTypes)
        let result = try #require(sema.bindings.exprType(for: selector))
        #expect(sema.bindings.callBinding(for: selector)?.substitutedTypeArguments == [sema.types.intType])
        #expect(parameters.count == 2)
        let key = try #require(parameters.last)
        #expect(sema.types.isSubtype(result, key))
    }

    @Test
    func refinementStopsAfterFourNominalLevels() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        var inferred = types.nullableAnyType
        var expected = types.stringType
        for depth in 1...5 {
            inferred = types.make(.classType(ClassType(classSymbol: symbol, args: [.invariant(inferred)])))
            expected = types.make(.classType(ClassType(classSymbol: symbol, args: [.out(expected)])))
            #expect(
                LeanParser.nestedCallRefinesAnyArgument(inferred: inferred, expected: expected, types: types)
                    == (depth <= 4),
                "Nominal depth: \(depth)"
            )
        }
    }

    @Test
    func refinementRequiresEqualNominalShapesAndAConcreteProjectedArgument() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        let otherSymbol = SymbolID(rawValue: 2)
        func nominal(_ arguments: [TypeArg], symbol: SymbolID = symbol) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, args: arguments)))
        }
        func refinement(_ inferred: TypeID, _ expected: TypeID) -> Bool? {
            LeanParser.nestedCallRefinesAnyArgument(inferred: inferred, expected: expected, types: types)
        }
        let inferred = nominal([.in(types.anyType), .star])
        #expect(refinement(inferred, nominal([.out(types.intType), .star])) == true)
        #expect(refinement(inferred, nominal([.invariant(types.nullableAnyType), .invariant(types.stringType)])) == false)
        #expect(refinement(inferred, nominal([.star, .star])) == false)
        #expect(refinement(inferred, nominal([.invariant(types.intType), .star], symbol: otherSymbol)) == false)
        #expect(refinement(inferred, nominal([.invariant(types.intType)])) == false)
        #expect(refinement(types.anyType, nominal([.invariant(types.intType)])) == false)
        #expect(refinement(
            nominal([.invariant(inferred)]),
            nominal([.invariant(nominal([.out(types.intType), .star], symbol: otherSymbol))])
        ) == false)
    }

    @Test
    func concretePlanReusesOriginalNominalAndMakesBoundProjectionsInvariant() {
        let types = TypeSystem()
        let original = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 1),
            args: [.star, .star, .star],
            nullability: .nullable
        )))
        let boundSymbol = SymbolID(rawValue: 2)
        let arguments: [TypeArg] = [.out(types.stringType), .in(types.intType), .invariant(types.longType)]
        let bound = types.make(.classType(ClassType(classSymbol: boundSymbol, args: arguments)))
        let starBound = types.make(.classType(ClassType(classSymbol: boundSymbol, args: [.star] + arguments.dropFirst())))
        let shorterBound = types.make(.classType(ClassType(classSymbol: boundSymbol, args: [.in(types.intType)])))
        func plan(_ expected: TypeID) -> LeanParser.ConcreteNestedCallExpectedTypePlan {
            LeanParser.concreteNestedCallExpectedTypePlan(original: original, bound: expected, types: types) {
                Issue.record("Unexpected LinkedHashMap lookup for a nominal original type")
                return false
            }
        }
        #expect(plan(bound) == .original([.invariant(types.stringType), .invariant(types.intType), .invariant(types.longType)]))
        #expect(plan(starBound) == .noCandidate)
        #expect(plan(shorterBound) == .noCandidate)
        #expect(plan(types.anyType) == .noCandidate)
    }

    @Test
    func linkedHashMapRequiresNonNullableAnyAndATwoArgumentBound() {
        let types = TypeSystem()
        let mapSymbol = SymbolID(rawValue: 1)
        func bound(_ arguments: [TypeArg]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: mapSymbol, args: arguments)))
        }
        let map = bound([.in(types.stringType), .out(types.intType)])
        let starMap = bound([.in(types.stringType), .star])
        let collection = bound([.in(types.stringType)])
        var lookups = 0
        func plan(_ original: TypeID, _ expected: TypeID, isLinkedHashMap: Bool) -> LeanParser.ConcreteNestedCallExpectedTypePlan {
            LeanParser.concreteNestedCallExpectedTypePlan(original: original, bound: expected, types: types) {
                lookups += 1
                return isLinkedHashMap
            }
        }
        #expect(plan(types.nullableAnyType, map, isLinkedHashMap: true) == .noCandidate)
        #expect(plan(types.anyType, collection, isLinkedHashMap: true) == .noCandidate)
        #expect(lookups == 0)
        #expect(plan(types.anyType, map, isLinkedHashMap: false) == .noCandidate)
        #expect(plan(types.anyType, starMap, isLinkedHashMap: true) == .noCandidate)
        #expect(plan(types.anyType, map, isLinkedHashMap: true) == .linkedHashMap([
            .invariant(types.stringType), .invariant(types.intType),
        ]))
        #expect(lookups == 3)
    }
}
#endif
