@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstraintSolverTests {
    func makeDeps() -> (solver: ConstraintSolver, types: TypeSystem) {
        (ConstraintSolver(), TypeSystem())
    }

    @Test func testSolveInitializesSubstitutionForAllVariables() {
        let (solver, types) = makeDeps()
        let vars = [TypeVarID(rawValue: 1), TypeVarID(rawValue: 2)]
        let constraints: [Constraint] = []

        let solution = solver.solve(vars: vars, constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.failure == nil)
        #expect(solution.substitution[vars[0]] == types.errorType)
        #expect(solution.substitution[vars[1]] == types.errorType)
    }

    @Test func testSolveSupportsSubtypeEqualAndSupertypeConstraints() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let nullableAny = types.nullableAnyType

        let constraints = [
            Constraint(kind: .subtype, left: intType, right: nullableAny),
            Constraint(kind: .equal, left: boolType, right: boolType),
            Constraint(kind: .supertype, left: nullableAny, right: intType),
        ]

        let solution = solver.solve(
            vars: [TypeVarID(rawValue: 3)],
            constraints: constraints,
            typeSystem: types
        )

        #expect(solution.isSuccess)
        #expect(solution.failure == nil)
    }

    @Test func testSolveReturnsFailureDiagnosticForUnsatisfiedConstraint() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let variable = TypeVarID(rawValue: 4)
        let blameRange = makeRange(start: 2, end: 5)

        let solution = solver.solve(
            vars: [variable],
            constraints: [Constraint(kind: .subtype, left: boolType, right: intType, blameRange: blameRange)],
            typeSystem: types
        )

        #expect(!(solution.isSuccess))
        #expect(solution.substitution[variable] == types.errorType)
        #expect(solution.failure?.severity == .error)
        #expect(solution.failure?.code == "KSWIFTK-TYPE-0001")
        #expect(solution.failure?.primaryRange == blameRange)
    }

    @Test func testSolveVariableConstraintsBindsTypeVariablesFromEqualityAndBounds() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 10)
        let t1 = TypeVarID(rawValue: 11)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .supertype, left: .variable(t1), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0, t1], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.failure == nil)
        #expect(solution.substitution[t0] == intType)
        #expect(solution.substitution[t1] == intType)
    }

    @Test func testSolveVariableToVariableRelationPropagatesBounds() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 20)
        let t1 = TypeVarID(rawValue: 21)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0, t1], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolvePostSubstitutionConstraintVerificationFailure() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 30)
        let blame = makeRange(start: 0, end: 3)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(boolType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.code == "KSWIFTK-TYPE-0001")
        // With corrected intersection subtype rules (P5-97), the solver now detects
        // the conflict at the bound-checking phase rather than post-substitution.
        #expect(failure.message.contains("not satisfied") || failure.message.contains("not a subtype"))
    }

    @Test func testSolveSupertypeConstraintKindSatisfaction() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 40)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .supertype, left: .type(anyType), right: .variable(t0)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveOnlyUpperBoundsUsesGLB() {
        let (solver, types) = makeDeps()
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 50)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] != nil)
    }

    @Test func testSolveVariableConstraintsFailsOnConflictingBounds() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 12)
        let blame = makeRange(start: 9, end: 12)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(boolType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.code == "KSWIFTK-TYPE-0001")
        #expect(failure.primaryRange == blame)
        #expect(failure.message.contains("Conflicting bounds for type variable #12"))
        #expect(solution.substitution[t0] == types.errorType)
    }

    @Test func testSolveSupertypeConstraintAddsLowerBound() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 31)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveFailsWhenCandidateIsErrorType() throws {
        let (solver, types) = makeDeps()
        let t0 = TypeVarID(rawValue: 41)
        let blame = makeRange(start: 40, end: 45)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(types.errorType), right: .variable(t0), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("Failed to infer"))
    }

    @Test func testSolveResolvesVariableWithOnlyUpperBound() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 51)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(intType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveResolvesVariableWithCompatibleLowerAndUpperBounds() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 61)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testConstraintOperandEquatable() {
        let a: ConstraintOperand = .type(TypeID(rawValue: 1))
        let b: ConstraintOperand = .type(TypeID(rawValue: 1))
        let c: ConstraintOperand = .variable(TypeVarID(rawValue: 2))
        #expect(a == b)
        #expect(a != c)
    }

    @Test func testSolveDuplicateBoundsAreDeduped() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 70)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveBlameRangeFromRightSideVariable() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 80)
        let blame = makeRange(start: 50, end: 55)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .type(boolType), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        #expect(solution.failure?.primaryRange == blame)
    }
}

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
        let relay = try #require(ctx.symbol("relay"))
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

@Suite("Constraint bound insertion planner")
struct ConstraintBoundInsertPlannerTests {
    private func fallback(
        bounds: [UInt64],
        value: UInt64,
        valueIsSubtypeOf: [Bool],
        isSubtypeOfValue: [Bool]
    ) -> [UInt64] {
        guard !valueIsSubtypeOf.contains(true) else { return bounds }
        var result = bounds
        for (index, bound) in result.enumerated().reversed() where isSubtypeOfValue[index] {
            _ = bound
            result.remove(at: index)
        }
        if !result.contains(value) {
            result.append(value)
        }
        return result
    }

    @Test("Authoritative insertion matches fallback on deterministic random inputs")
    func parityWithFallback() {
        var state: UInt64 = 0xB0B5
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<200 {
            let count = Int(next() % 6)
            let bounds = (0..<count).map { _ in next() % 5 }
            let value = next() % 5
            var relation: [UInt64: [UInt64: Bool]] = [:]
            for a in (0..<5).map({ UInt64($0) }) {
                for b in (0..<5).map({ UInt64($0) }) {
                    // isSubtype is reflexive: a type is always a subtype of itself.
                    relation[a, default: [:]][b] = a == b ? true : next() % 2 == 0
                }
            }
            let valueIsSubtypeOf = bounds.map { relation[value]?[$0] ?? false }
            let isSubtypeOfValue = bounds.map { relation[$0]?[value] ?? false }
            let lean = LeanConstraintBoundPlanner.insert(
                bounds: bounds, value: value,
                valueIsSubtypeOf: valueIsSubtypeOf, isSubtypeOfValue: isSubtypeOfValue
            )
            let legacy = fallback(
                bounds: bounds, value: value,
                valueIsSubtypeOf: valueIsSubtypeOf, isSubtypeOfValue: isSubtypeOfValue
            )
            #expect(lean == legacy, "bounds \(bounds) value \(value)")
        }
    }

    @Test("Covered insertion is a no-op and subsumed bounds are removed")
    func structuralProperties() {
        #expect(LeanConstraintBoundPlanner.insert(
            bounds: [1, 2], value: 3,
            valueIsSubtypeOf: [false, true], isSubtypeOfValue: [false, false]
        ) == [1, 2])
        #expect(LeanConstraintBoundPlanner.insert(
            bounds: [1, 2, 4], value: 3,
            valueIsSubtypeOf: [false, false, false], isSubtypeOfValue: [true, false, true]
        ) == [2, 3])
        #expect(LeanConstraintBoundPlanner.insert(
            bounds: [], value: 7,
            valueIsSubtypeOf: [], isSubtypeOfValue: []
        ) == [7])
    }
}
