#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ConstraintSolverTests {
    @Test(arguments: [0, 3])
    func orderedPropagationRespectsSweepBudget(variableCount: Int) {
        let types = TypeSystem()
        let first = TypeVarID(rawValue: -1)
        let middle = TypeVarID(rawValue: 42)
        let last = TypeVarID(rawValue: 3)
        let int = types.make(.primitive(.int, .nonNull))
        let uint = types.make(.primitive(.uint, .nonNull))
        let string = types.stringType
        let signed = LowerBoundMark.literal(.signed(.min))
        let unsigned = LowerBoundMark.literal(.unsigned(.max))
        let uppers = [types.anyType, types.nullableAnyType]
        let firstInput = ConstraintBounds(lower: [int], lowerMarks: [int: signed, uint: unsigned])
        var bounds: [TypeVarID: ConstraintBounds] = [
            first: firstInput,
            middle: ConstraintBounds(lower: [string], lowerMarks: [string: .declared]),
            last: ConstraintBounds(upper: uppers),
        ]

        let succeeded = LeanConstraintBoundPropagation.propagate(
            &bounds, along: [(middle, last), (first, middle)], variableCount: variableCount, typeSystem: types
        )

        #expect(succeeded)
        #expect(bounds[first] == ConstraintBounds(lower: [int], upper: uppers, lowerMarks: firstInput.lowerMarks))
        let middleOutput = ConstraintBounds(lower: [string, int], upper: uppers, lowerMarks: [string: .declared, int: signed])
        #expect(bounds[middle] == middleOutput)
        let lastOutput = variableCount == 0
            ? ConstraintBounds(lower: [string], upper: uppers, lowerMarks: [string: .declared])
            : middleOutput
        #expect(bounds[last] == lastOutput)
    }

    @Test func declarationPropagatesWhenLowerTypeIsRedundant() {
        let types = TypeSystem()
        let declared = TypeVarID(rawValue: 0)
        let literal = TypeVarID(rawValue: 1)
        let duplicate = TypeVarID(rawValue: 2)
        let stronger = TypeVarID(rawValue: 3)
        let weaker = TypeVarID(rawValue: 4)
        let int = types.make(.primitive(.int, .nonNull))
        let any = types.anyType
        let nothing = types.nothingType
        let inputLiteral = ConstraintBounds(lower: [int], lowerMarks: [int: .literal(.signed(1))])
        let inputDeclared = ConstraintBounds(lower: [int], lowerMarks: [int: .declared])
        var bounds: [TypeVarID: ConstraintBounds] = [
            declared: inputDeclared,
            literal: inputLiteral,
            duplicate: inputLiteral,
            stronger: ConstraintBounds(lower: [any], lowerMarks: [any: .declared]),
            weaker: ConstraintBounds(lower: [nothing], lowerMarks: [nothing: .declared]),
        ]

        let succeeded = LeanConstraintBoundPropagation.propagate(
            &bounds,
            along: [(declared, duplicate), (declared, stronger), (declared, weaker), (literal, duplicate)],
            variableCount: bounds.count,
            typeSystem: types
        )

        #expect(succeeded)
        #expect(bounds[declared] == inputDeclared)
        #expect(bounds[literal] == inputLiteral)
        #expect(bounds[duplicate] == inputDeclared)
        #expect(bounds[stronger] == ConstraintBounds(lower: [any], lowerMarks: [any: .declared, int: .declared]))
        #expect(bounds[weaker] == ConstraintBounds(lower: [int], lowerMarks: [nothing: .declared, int: .declared]))
    }

    @Test func dependentBoundsPreserveCalleeAndInferredTypes() throws {
        let ctx = try semaContext(
            from: """
            fun <R, T : R, V : T> relay(value: V): R = value
            fun accepted(value: Int): Number = relay(value)
            """,
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let relay = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("relay")]))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            return sema.bindings.callBinding(for: id)?.chosenCallee == relay ? id : nil
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let int = sema.types.make(.primitive(.int, .nonNull))
        #expect(sema.bindings.exprType(for: call) == int)
        #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [int, int, int])
    }

    @Test func dependentBoundsPreserveUpperBoundDiagnostic() throws {
        _ = try semaContext(
            from: """
            interface Marker
            fun <R : Marker, T : R, V : T> relay(value: V): R = value
            fun rejected(value: Int) = relay(value)
            """,
            expecting: [.error("KSWIFTK-SEMA-BOUND", containing: "Type argument does not satisfy upper bound constraint.")],
            includeStdlib: false
        )
    }
}
#endif
