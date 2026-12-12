@testable import CompilerCore
import Testing

@Suite
struct PrimitiveUpperBoundTests {
    @Test
    func declaredBoundsFollowCyclesAndDeduplicatePrimitiveResults() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let first = SymbolID(rawValue: 100)
        let second = SymbolID(rawValue: 101)
        let a = types.make(.typeParam(TypeParamType(symbol: first)))
        let b = types.make(.typeParam(TypeParamType(symbol: second)))
        symbols.setTypeParameterUpperBounds([b, types.doubleType], for: first)
        symbols.setTypeParameterUpperBounds([a, types.doubleType], for: second)

        #expect(resolvePrimitiveArithmeticUpperBound(of: a, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: a, types: types, symbols: symbols) == types.doubleType)

        symbols.setTypeParameterUpperBounds([a, types.floatType], for: second)
        #expect(resolvePrimitiveArithmeticUpperBound(of: a, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: a, types: types, symbols: symbols) == nil)
    }

    @Test
    func ambiguousIntersectionStillVisitsRemainingParametersBeforeItsSibling() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let symbol = SymbolID(rawValue: 100)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        symbols.setTypeParameterUpperBounds([types.floatType], for: symbol)

        let ambiguous = types.make(.intersection([types.longType, types.intType, parameter]))
        let parent = types.make(.intersection([ambiguous, parameter, types.doubleType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: parent, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: parent, types: types, symbols: symbols) == types.doubleType)
    }

    @Test
    func captureUsesItsOwnUpperBoundAndPropagatesNullabilityByMode() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let symbol = SymbolID(rawValue: 100)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        symbols.setTypeParameterUpperBounds([types.intType], for: symbol)
        let capture = types.makeCapturedType(parameter: symbol, lower: types.nothingType, upper: types.doubleType)
        let root = types.make(.intersection([parameter, capture]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: root, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: root, types: types, symbols: symbols) == nil)

        let nullableCapture = types.makeNullable(capture)
        #expect(resolvePrimitiveArithmeticUpperBound(of: nullableCapture, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: nullableCapture, types: types, symbols: symbols) == types.makeNullable(types.doubleType))

        let definite = types.make(.intersection([nullableCapture, types.anyType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
    }

    @Test
    func platformBoundsAndDefinitelyNonNullNormalizeAtTheCorrectLevel() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let symbol = SymbolID(rawValue: 100)
        let platformDouble = types.make(.primitive(.double, .platformType))
        let platformParameter = types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .platformType)))
        symbols.setTypeParameterUpperBounds([platformDouble], for: symbol)
        #expect(resolvePrimitiveArithmeticUpperBound(of: platformParameter, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: platformParameter, types: types, symbols: symbols) == platformDouble)

        let noMarker = types.make(.intersection([platformParameter, types.nullableAnyType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: noMarker, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: noMarker, types: types, symbols: symbols) == platformDouble)

        let conflicting = types.make(.intersection([platformParameter, types.doubleType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: conflicting, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: conflicting, types: types, symbols: symbols) == nil)

        let definite = types.make(.intersection([conflicting, types.anyType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
    }
}
